package server

import (
	"context"
	"encoding/json"
	"fmt"
	"io"
	"net"
	"os"
	"strings"
	"time"

	"rk-xferd/internal/elfcheck"
	"rk-xferd/internal/fsops"
	"rk-xferd/internal/protocol"
)

type endMeta struct {
	Hash string `json:"hash,omitempty"`
	Algo string `json:"algo,omitempty"`
}

func (s *Server) acceptData(ctx context.Context) {
	for {
		conn, err := s.dataLn.Accept()
		if err != nil {
			if ctx.Err() != nil {
				return
			}
			continue
		}
		if tc, ok := conn.(*net.TCPConn); ok {
			_ = tc.SetNoDelay(true)
			_ = tc.SetReadBuffer(1024 * 1024)
			_ = tc.SetWriteBuffer(1024 * 1024)
		}
		go s.serveData(conn)
	}
}

func (s *Server) serveData(conn net.Conn) {
	defer conn.Close()

	_ = conn.SetDeadline(time.Now().Add(15 * time.Second))
	bindFrame, err := protocol.ReadFrame(conn)
	if err != nil {
		sendDataCancel(conn, protocol.CodeInternal, "读取绑定帧失败: "+err.Error())
		return
	}
	if bindFrame.Type != protocol.FrameBind {
		sendDataCancel(conn, protocol.CodeAuth, "首帧必须是 BIND(0x01) 绑定任务帧")
		return
	}
	taskID := strings.TrimSpace(string(bindFrame.Payload))
	task, ok := s.takeTask(taskID)
	if !ok {
		sendDataCancel(conn, protocol.CodeNotFound, "无效或已过期的传输任务 ID: "+taskID)
		return
	}

	// Clear short handshake deadline; individual operations refresh deadlines.
	_ = conn.SetDeadline(time.Time{})

	switch task.kind {
	case transferUpload:
		s.handleUpload(conn, task)
	case transferDownload:
		s.handleDownload(conn, task)
	}
}

func (s *Server) handleUpload(conn net.Conn, task *transferTask) {
	f, err := os.OpenFile(task.partPath, os.O_CREATE|os.O_RDWR, 0o644)
	if err != nil {
		code, msg := mapFSError(err)
		sendDataCancel(conn, code, msg)
		return
	}
	defer f.Close()

	if _, err := f.Seek(task.offset, io.SeekStart); err != nil {
		sendDataCancel(conn, protocol.CodeInternal, "定位断点偏移失败: "+err.Error())
		return
	}

	resumed := task.offset > 0
	var streamHasher io.Writer
	var hResHash func() string
	if !resumed {
		h, _, err := fsops.NewHasher(task.algo)
		if err != nil {
			sendDataCancel(conn, protocol.CodeInternal, err.Error())
			return
		}
		streamHasher = h
		hResHash = func() string { return fsops.SumHex(h) }
	}

	written := task.offset
	start := time.Now()
	lastMetaFlush := time.Now()
	metaDirty := false
	flushMeta := func(force bool) {
		if !metaDirty && !force {
			return
		}
		if force || time.Since(lastMetaFlush) >= 250*time.Millisecond {
			_ = fsops.WritePartMeta(task.metaPath, fsops.PartMeta{
				TotalSize: task.size,
				Mtime:     task.mtime,
				Algo:      task.algo,
				Offset:    written,
			})
			lastMetaFlush = time.Now()
			metaDirty = false
		}
	}

	var seq uint32
	for {
		_ = conn.SetReadDeadline(time.Now().Add(60 * time.Second))
		frame, err := protocol.ReadFrame(conn)
		if err != nil {
			// Preserve .rkpart and .rkmeta for resume!
			_ = f.Sync()
			flushMeta(true)
			return
		}
		switch frame.Type {
		case protocol.FrameCancel:
			_ = f.Sync()
			flushMeta(true)
			return

		case protocol.FrameData:
			if len(frame.Payload) == 0 {
				continue
			}
			if written+int64(len(frame.Payload)) > task.size {
				_ = f.Sync()
				flushMeta(true)
				sendDataCancel(conn, protocol.CodeInternal, "接收数据超出声明的文件大小")
				return
			}
			n, wErr := f.Write(frame.Payload)
			if wErr != nil {
				_ = f.Sync()
				flushMeta(true)
				code, msg := mapFSError(wErr)
				sendDataCancel(conn, code, msg)
				return
			}
			if streamHasher != nil {
				_, _ = streamHasher.Write(frame.Payload[:n])
			}
			written += int64(n)
			metaDirty = true
			flushMeta(false)

		case protocol.FrameEnd:
			if err := f.Sync(); err != nil {
				code, msg := mapFSError(err)
				sendDataCancel(conn, code, msg)
				return
			}
			flushMeta(true)
			if err := f.Close(); err != nil {
				code, msg := mapFSError(err)
				sendDataCancel(conn, code, msg)
				return
			}

			if written != task.size {
				sendDataCancel(conn, protocol.CodeHashMismatch,
					fmt.Sprintf("文件接收不完整：已收 %d 字节 / 预期 %d 字节", written, task.size))
				return
			}

			var em endMeta
			if len(frame.Payload) > 0 {
				_ = json.Unmarshal(frame.Payload, &em)
			}

			var finalHash string
			var elapsedMs int64
			if resumed {
				// PRD FR-04: resumed transfers re-read the entire file to compute final hash.
				hr, hErr := fsops.ComputeFileHash(task.partPath, task.algo)
				if hErr != nil {
					sendDataCancel(conn, protocol.CodeInternal, "续传后重算校验哈希失败: "+hErr.Error())
					return
				}
				finalHash = hr.Hash
				elapsedMs = time.Since(start).Milliseconds()
			} else {
				finalHash = hResHash()
				elapsedMs = time.Since(start).Milliseconds()
			}

			if em.Hash != "" && !strings.EqualFold(strings.TrimSpace(em.Hash), finalHash) {
				// Preserve .rkpart/.rkmeta and NEVER overwrite existing final file!
				sendDataCancel(conn, protocol.CodeHashMismatch,
					fmt.Sprintf("校验哈希不一致（期望 %s，实际 %s），已保留 .rkpart 且未覆盖原文件",
						strings.ToLower(strings.TrimSpace(em.Hash)), finalHash))
				return
			}

			// Inspect ELF header before/after promotion.
			elfRes, _ := elfcheck.InspectFile(task.partPath)

			// Atomic promotion .rkpart -> final file.
			if err := fsops.FinalizeUpload(task.partPath, task.metaPath, task.targetOS, task.ensureExec); err != nil {
				code, msg := mapFSError(err)
				sendDataCancel(conn, code, "原子落盘失败: "+msg)
				return
			}

			secs := float64(elapsedMs) / 1000.0
			if secs <= 0 {
				secs = 0.0001
			}
			transferred := task.size - task.offset
			rate := (float64(transferred) / (1024 * 1024)) / secs

			seq++
			ackPayload, _ := json.Marshal(map[string]any{
				"ok":         true,
				"hash":       finalHash,
				"algo":       task.algo,
				"size":       task.size,
				"offset":     task.offset,
				"resumed":    resumed,
				"elapsed_ms": elapsedMs,
				"rate_mb_s":  rate,
				"elf":        elfRes,
			})
			_ = conn.SetWriteDeadline(time.Now().Add(15 * time.Second))
			_ = protocol.WriteFrame(conn, protocol.FrameAck, 0, seq, ackPayload)
			return

		default:
			sendDataCancel(conn, protocol.CodeInternal, fmt.Sprintf("未知数据帧类型: 0x%02X", frame.Type))
			return
		}
	}
}

func (s *Server) handleDownload(conn net.Conn, task *transferTask) {
	f, err := os.Open(task.targetOS)
	if err != nil {
		code, msg := mapFSError(err)
		sendDataCancel(conn, code, msg)
		return
	}
	defer f.Close()

	if task.offset > 0 {
		if _, err := f.Seek(task.offset, io.SeekStart); err != nil {
			sendDataCancel(conn, protocol.CodeInternal, "定位下载偏移失败: "+err.Error())
			return
		}
	}

	h, _, err := fsops.NewHasher(task.algo)
	if err != nil {
		sendDataCancel(conn, protocol.CodeInternal, err.Error())
		return
	}

	buf := make([]byte, task.chunkSize)
	var seq uint32
	for {
		n, rErr := f.Read(buf)
		if n > 0 {
			seq++
			_, _ = h.Write(buf[:n])
			_ = conn.SetWriteDeadline(time.Now().Add(60 * time.Second))
			if wErr := protocol.WriteFrame(conn, protocol.FrameData, 0, seq, buf[:n]); wErr != nil {
				return
			}
		}
		if rErr == io.EOF {
			break
		}
		if rErr != nil {
			sendDataCancel(conn, protocol.CodeInternal, "读取文件失败: "+rErr.Error())
			return
		}
	}

	seq++
	endPayload, _ := json.Marshal(endMeta{
		Hash: fsops.SumHex(h),
		Algo: task.algo,
	})
	_ = conn.SetWriteDeadline(time.Now().Add(15 * time.Second))
	_ = protocol.WriteFrame(conn, protocol.FrameEnd, 0, seq, endPayload)
}

func sendDataCancel(conn net.Conn, code, msg string) {
	payload, _ := json.Marshal(map[string]any{
		"ok":   false,
		"code": code,
		"msg":  msg,
	})
	_ = conn.SetWriteDeadline(time.Now().Add(5 * time.Second))
	_ = protocol.WriteFrame(conn, protocol.FrameCancel, 0, 0, payload)
}
