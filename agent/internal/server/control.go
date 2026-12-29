package server

import (
	"bufio"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"net"
	"os"
	"path"
	"strings"
	"time"

	"rk-xferd/internal/fsops"
	"rk-xferd/internal/kmod"
	"rk-xferd/internal/procmon"
	"rk-xferd/internal/protocol"
	"rk-xferd/internal/runner"
)

func (s *Server) acceptControl(ctx context.Context) {
	for {
		conn, err := s.ctrlLn.Accept()
		if err != nil {
			if ctx.Err() != nil {
				return
			}
			continue
		}
		if tc, ok := conn.(*net.TCPConn); ok {
			_ = tc.SetNoDelay(true)
			_ = tc.SetKeepAlive(true)
			_ = tc.SetKeepAlivePeriod(15 * time.Second)
		}
		cc := &clientConn{conn: conn}
		s.addClient(cc)
		go s.serveControl(ctx, cc)
	}
}

func (s *Server) serveControl(ctx context.Context, cc *clientConn) {
	defer s.removeClient(cc)

	br := bufio.NewReaderSize(cc.conn, 64*1024)
	for {
		if ctx.Err() != nil {
			return
		}
		line, err := br.ReadBytes('\n')
		if err != nil {
			return
		}
		line = bytesTrimSpace(line)
		if len(line) == 0 {
			continue
		}
		var req protocol.Request
		if err := json.Unmarshal(line, &req); err != nil {
			_ = cc.sendJSON(protocol.NewErr(0, protocol.CodeInternal, "无效的 JSON 请求: "+err.Error()))
			continue
		}
		res := s.handleCommand(cc, req)
		if err := cc.sendJSON(res); err != nil {
			return
		}
	}
}

func bytesTrimSpace(b []byte) []byte {
	return []byte(strings.TrimSpace(string(b)))
}

func (s *Server) handleCommand(cc *clientConn, req protocol.Request) protocol.Response {
	if req.Cmd != "handshake" && !cc.authed {
		return protocol.NewErr(req.ID, protocol.CodeAuth, "请先完成 handshake 握手验证")
	}

	switch req.Cmd {
	case "handshake":
		return s.cmdHandshake(cc, req)
	case "ping":
		return s.cmdPing(req)
	case "list":
		return s.cmdList(req)
	case "mkdir":
		return s.cmdMkdir(req)
	case "rename":
		return s.cmdRename(req)
	case "delete":
		return s.cmdDelete(req)
	case "chmod_exec":
		return s.cmdChmodExec(req)
	case "elf_inspect":
		return s.cmdELFInspect(req)
	case "upload_init":
		return s.cmdUploadInit(req)
	case "download_init":
		return s.cmdDownloadInit(req)
	case "verify_hash":
		return s.cmdVerifyHash(req)
	case "run_start":
		return s.cmdRunStart(req)
	case "run_stop":
		return s.cmdRunStop(req)
	case "telemetry_get":
		return protocol.NewOK(req.ID, s.collectTelemetry())
	case "proc_list":
		return s.cmdProcList(req)
	case "proc_kill":
		return s.cmdProcKill(req)
	case "kmod_list":
		return s.cmdKmodList(req)
	case "kmod_load":
		return s.cmdKmodLoad(req)
	case "kmod_unload":
		return s.cmdKmodUnload(req)
	case "dmesg_tail":
		return s.cmdDmesgTail(req)
	default:
		return protocol.NewErr(req.ID, protocol.CodeInternal, "未知指令: "+req.Cmd)
	}
}

func (s *Server) cmdHandshake(cc *clientConn, req protocol.Request) protocol.Response {
	var p struct {
		ClientVer string `json:"client_ver"`
		Token     string `json:"token"`
	}
	if len(req.Payload) > 0 {
		_ = json.Unmarshal(req.Payload, &p)
	}
	if s.cfg.Token != "" && p.Token != s.cfg.Token {
		return protocol.NewErr(req.ID, protocol.CodeAuth, "连接口令 Token 校验失败")
	}
	cc.authed = true
	host, _ := os.Hostname()
	if s.cfg.Sim && host == "" {
		host = "elf2-rk3588-sim"
	}
	return protocol.NewOK(req.ID, map[string]any{
		"proto_ver": protocol.ProtoVersion,
		"agent_ver": protocol.AgentVersion,
		"hostname":  host,
		"kernel":    kernelVersion(s.cfg.Sim),
		"arch":      reportedArch(s.cfg.Sim),
		"workdir":   s.sandbox.Workdir(),
		"root":      s.sandbox.Root(),
		"sim":       s.cfg.Sim,
	})
}

func (s *Server) cmdPing(req protocol.Request) protocol.Response {
	var p struct {
		TS int64 `json:"ts"`
	}
	_ = json.Unmarshal(req.Payload, &p)
	return protocol.NewOK(req.ID, map[string]any{
		"ts":       p.TS,
		"agent_ts": time.Now().UnixMilli(),
	})
}

func (s *Server) cmdList(req protocol.Request) protocol.Response {
	var p struct {
		Path string `json:"path"`
	}
	_ = json.Unmarshal(req.Payload, &p)
	if p.Path == "" {
		p.Path = s.sandbox.Workdir()
	}
	clean, items, err := s.sandbox.ListDir(p.Path)
	if err != nil {
		code, msg := mapFSError(err)
		return protocol.NewErr(req.ID, code, msg)
	}
	return protocol.NewOK(req.ID, map[string]any{
		"path":  clean,
		"items": items,
	})
}

func (s *Server) cmdMkdir(req protocol.Request) protocol.Response {
	var p struct {
		Path string `json:"path"`
	}
	if err := json.Unmarshal(req.Payload, &p); err != nil || p.Path == "" {
		return protocol.NewErr(req.ID, protocol.CodeInternal, "缺少目录路径参数")
	}
	if err := s.sandbox.Mkdir(p.Path); err != nil {
		code, msg := mapFSError(err)
		return protocol.NewErr(req.ID, code, msg)
	}
	return protocol.NewOK(req.ID, map[string]any{"ok": true})
}

func (s *Server) cmdRename(req protocol.Request) protocol.Response {
	var p struct {
		Path    string `json:"path"`
		NewPath string `json:"new_path"`
	}
	if err := json.Unmarshal(req.Payload, &p); err != nil || p.Path == "" || p.NewPath == "" {
		return protocol.NewErr(req.ID, protocol.CodeInternal, "缺少重命名路径参数")
	}
	if err := s.sandbox.Rename(p.Path, p.NewPath); err != nil {
		code, msg := mapFSError(err)
		return protocol.NewErr(req.ID, code, msg)
	}
	return protocol.NewOK(req.ID, map[string]any{"ok": true})
}

func (s *Server) cmdDelete(req protocol.Request) protocol.Response {
	var p struct {
		Path      string `json:"path"`
		Recursive bool   `json:"recursive"`
	}
	if err := json.Unmarshal(req.Payload, &p); err != nil || p.Path == "" {
		return protocol.NewErr(req.ID, protocol.CodeInternal, "缺少删除路径参数")
	}
	if err := s.sandbox.Delete(p.Path, p.Recursive); err != nil {
		code, msg := mapFSError(err)
		return protocol.NewErr(req.ID, code, msg)
	}
	return protocol.NewOK(req.ID, map[string]any{"ok": true})
}

func (s *Server) cmdChmodExec(req protocol.Request) protocol.Response {
	var p struct {
		Path string `json:"path"`
	}
	if err := json.Unmarshal(req.Payload, &p); err != nil || p.Path == "" {
		return protocol.NewErr(req.ID, protocol.CodeInternal, "缺少文件路径参数")
	}
	if err := s.sandbox.ChmodExec(p.Path); err != nil {
		code, msg := mapFSError(err)
		return protocol.NewErr(req.ID, code, msg)
	}
	return protocol.NewOK(req.ID, map[string]any{"ok": true})
}

func (s *Server) cmdELFInspect(req protocol.Request) protocol.Response {
	var p struct {
		Path string `json:"path"`
	}
	if err := json.Unmarshal(req.Payload, &p); err != nil || p.Path == "" {
		return protocol.NewErr(req.ID, protocol.CodeInternal, "缺少文件路径参数")
	}
	res, err := s.sandbox.InspectELF(p.Path)
	if err != nil {
		code, msg := mapFSError(err)
		return protocol.NewErr(req.ID, code, msg)
	}
	return protocol.NewOK(req.ID, res)
}

func (s *Server) cmdUploadInit(req protocol.Request) protocol.Response {
	var p struct {
		RemotePath string `json:"remote_path"`
		Size       int64  `json:"size"`
		Mtime      int64  `json:"mtime"`
		Algo       string `json:"algo"`
		Overwrite  bool   `json:"overwrite"`
		EnsureExec bool   `json:"ensure_exec"`
	}
	if err := json.Unmarshal(req.Payload, &p); err != nil || p.RemotePath == "" {
		return protocol.NewErr(req.ID, protocol.CodeInternal, "上传初始化参数无效")
	}
	if p.Size < 0 {
		return protocol.NewErr(req.ID, protocol.CodeInternal, "文件大小无效")
	}
	algo, err := fsops.NormalizeAlgo(p.Algo)
	if err != nil {
		return protocol.NewErr(req.ID, protocol.CodeInternal, err.Error())
	}
	targetOS, err := s.sandbox.Resolve(p.RemotePath)
	if err != nil {
		code, msg := mapFSError(err)
		return protocol.NewErr(req.ID, code, msg)
	}
	partPath, metaPath, offset, err := fsops.PrepareUpload(targetOS, p.Size, p.Mtime, algo, p.Overwrite)
	if err != nil {
		code, msg := mapFSError(err)
		return protocol.NewErr(req.ID, code, msg)
	}
	taskID := s.registerTask(&transferTask{
		kind:       transferUpload,
		remotePath: fsops.CleanVirtualPath(p.RemotePath),
		targetOS:   targetOS,
		partPath:   partPath,
		metaPath:   metaPath,
		size:       p.Size,
		mtime:      p.Mtime,
		offset:     offset,
		algo:       algo,
		chunkSize:  protocol.DefaultChunkSize,
		ensureExec: p.EnsureExec,
	})
	return protocol.NewOK(req.ID, map[string]any{
		"task_id":    taskID,
		"offset":     offset,
		"chunk_size": protocol.DefaultChunkSize,
		"algo":       algo,
	})
}

func (s *Server) cmdDownloadInit(req protocol.Request) protocol.Response {
	var p struct {
		RemotePath string `json:"remote_path"`
		Offset     int64  `json:"offset"`
		Algo       string `json:"algo"`
	}
	if err := json.Unmarshal(req.Payload, &p); err != nil || p.RemotePath == "" {
		return protocol.NewErr(req.ID, protocol.CodeInternal, "下载初始化参数无效")
	}
	algo, err := fsops.NormalizeAlgo(p.Algo)
	if err != nil {
		return protocol.NewErr(req.ID, protocol.CodeInternal, err.Error())
	}
	targetOS, err := s.sandbox.Resolve(p.RemotePath)
	if err != nil {
		code, msg := mapFSError(err)
		return protocol.NewErr(req.ID, code, msg)
	}
	info, err := os.Stat(targetOS)
	if err != nil {
		code, msg := mapFSError(err)
		return protocol.NewErr(req.ID, code, msg)
	}
	if info.IsDir() {
		return protocol.NewErr(req.ID, protocol.CodeInternal, "暂不支持直接下载目录")
	}
	offset := p.Offset
	if offset < 0 || offset > info.Size() {
		offset = 0
	}
	taskID := s.registerTask(&transferTask{
		kind:       transferDownload,
		remotePath: fsops.CleanVirtualPath(p.RemotePath),
		targetOS:   targetOS,
		size:       info.Size(),
		mtime:      info.ModTime().Unix(),
		offset:     offset,
		algo:       algo,
		chunkSize:  protocol.DefaultChunkSize,
	})
	return protocol.NewOK(req.ID, map[string]any{
		"task_id":    taskID,
		"size":       info.Size(),
		"mtime":      info.ModTime().Unix(),
		"offset":     offset,
		"chunk_size": protocol.DefaultChunkSize,
		"algo":       algo,
	})
}

func (s *Server) cmdVerifyHash(req protocol.Request) protocol.Response {
	var p struct {
		Path string `json:"path"`
		Algo string `json:"algo"`
	}
	if err := json.Unmarshal(req.Payload, &p); err != nil || p.Path == "" {
		return protocol.NewErr(req.ID, protocol.CodeInternal, "缺少待校验文件路径")
	}
	res, err := s.sandbox.VerifyFileHash(p.Path, p.Algo)
	if err != nil {
		code, msg := mapFSError(err)
		return protocol.NewErr(req.ID, code, msg)
	}
	return protocol.NewOK(req.ID, res)
}

func (s *Server) cmdRunStart(req protocol.Request) protocol.Response {
	var p struct {
		Path       string   `json:"path"`
		Args       []string `json:"args"`
		Cwd        string   `json:"cwd"`
		EnsureExec bool     `json:"ensure_exec"`
		KeepAlive  bool     `json:"keep_alive"`
	}
	if err := json.Unmarshal(req.Payload, &p); err != nil || p.Path == "" {
		return protocol.NewErr(req.ID, protocol.CodeInternal, "缺少运行程序路径")
	}
	realPath, err := s.sandbox.Resolve(p.Path)
	if err != nil {
		code, msg := mapFSError(err)
		return protocol.NewErr(req.ID, code, msg)
	}
	info, err := os.Stat(realPath)
	if err != nil {
		code, msg := mapFSError(err)
		return protocol.NewErr(req.ID, code, msg)
	}
	if info.IsDir() {
		return protocol.NewErr(req.ID, protocol.CodeInternal, "无法运行目录")
	}
	if p.EnsureExec {
		if err := s.sandbox.ChmodExec(p.Path); err != nil {
			code, msg := mapFSError(err)
			return protocol.NewErr(req.ID, code, msg)
		}
	}
	// Check ELF architecture mismatch as safety belt on board side too.
	if elf, eErr := s.sandbox.InspectELF(p.Path); eErr == nil && elf.IsELF && elf.Compat == "mismatch" {
		return protocol.NewErr(req.ID, protocol.CodeElfMismatch,
			fmt.Sprintf("架构不匹配：%s (%s) 无法在 RK3588 (aarch64) 上运行", elf.MachineName, elf.MachineHex))
	}

	cwdVirt := p.Cwd
	if cwdVirt == "" {
		cwdVirt = path.Dir(fsops.CleanVirtualPath(p.Path))
	}
	cwdOS, err := s.sandbox.Resolve(cwdVirt)
	if err != nil {
		code, msg := mapFSError(err)
		return protocol.NewErr(req.ID, code, msg)
	}

	runID, pid, err := s.runner.Start(realPath, p.Args, cwdOS, p.KeepAlive)
	if err != nil {
		if errors.Is(err, runner.ErrBusy) {
			return protocol.NewErr(req.ID, protocol.CodeBusy, err.Error())
		}
		if errors.Is(err, os.ErrPermission) {
			return protocol.NewErr(req.ID, protocol.CodePermission, "程序无执行权限，请先勾选赋予可执行权限 (chmod +x)")
		}
		return protocol.NewErr(req.ID, protocol.CodeInternal, "启动程序失败: "+err.Error())
	}
	return protocol.NewOK(req.ID, map[string]any{
		"run_id": runID,
		"pid":    pid,
	})
}

func (s *Server) cmdRunStop(req protocol.Request) protocol.Response {
	var p struct {
		RunID string `json:"run_id"`
		Force bool   `json:"force"`
	}
	_ = json.Unmarshal(req.Payload, &p)
	stopped, err := s.runner.Stop(p.RunID, p.Force)
	if err != nil {
		if errors.Is(err, runner.ErrNotRunning) {
			return protocol.NewOK(req.ID, map[string]any{"stopped": true, "already_exited": true})
		}
		return protocol.NewErr(req.ID, protocol.CodeInternal, "终止程序失败: "+err.Error())
	}
	return protocol.NewOK(req.ID, map[string]any{
		"stopped": stopped,
	})
}

func (s *Server) cmdProcList(req protocol.Request) protocol.Response {
	var p struct {
		OnlyPorts bool `json:"only_ports"`
	}
	_ = json.Unmarshal(req.Payload, &p)
	procs, err := s.procmon.List(p.OnlyPorts)
	if err != nil {
		return protocol.NewErr(req.ID, protocol.CodeInternal, "读取进程列表失败: "+err.Error())
	}
	return protocol.NewOK(req.ID, map[string]any{
		"procs": procs,
	})
}

func (s *Server) cmdProcKill(req protocol.Request) protocol.Response {
	var p struct {
		PID   int  `json:"pid"`
		Force bool `json:"force"`
	}
	if err := json.Unmarshal(req.Payload, &p); err != nil || p.PID <= 0 {
		return protocol.NewErr(req.ID, protocol.CodeInternal, "无效的 PID 参数")
	}
	if err := s.procmon.Kill(p.PID, p.Force); err != nil {
		switch {
		case errors.Is(err, procmon.ErrProtected):
			return protocol.NewErr(req.ID, protocol.CodeProcProtected, err.Error())
		case errors.Is(err, procmon.ErrNotFound):
			return protocol.NewErr(req.ID, protocol.CodeNotFound, err.Error())
		case errors.Is(err, os.ErrPermission):
			return protocol.NewErr(req.ID, protocol.CodePermission, "权限不足，无法终止该进程")
		default:
			return protocol.NewErr(req.ID, protocol.CodeInternal, "终止进程失败: "+err.Error())
		}
	}
	return protocol.NewOK(req.ID, map[string]any{"ok": true})
}

func (s *Server) cmdKmodList(req protocol.Request) protocol.Response {
	mods, err := s.kmod.List()
	if err != nil {
		code := protocol.CodeInternal
		if errors.Is(err, kmod.ErrPermission) {
			code = protocol.CodePermission
		}
		return protocol.NewErr(req.ID, code, err.Error())
	}
	return protocol.NewOK(req.ID, map[string]any{
		"modules": mods,
	})
}

func (s *Server) cmdKmodLoad(req protocol.Request) protocol.Response {
	var p struct {
		Path       string   `json:"path"`
		Params     []string `json:"params"`
		DmesgLines int      `json:"dmesg_lines"`
	}
	if err := json.Unmarshal(req.Payload, &p); err != nil || p.Path == "" {
		return protocol.NewErr(req.ID, protocol.CodeInternal, "缺少 .ko 模块路径")
	}
	realPath, err := s.sandbox.Resolve(p.Path)
	if err != nil {
		code, msg := mapFSError(err)
		return protocol.NewErr(req.ID, code, msg)
	}
	res, err := s.kmod.Load(p.Path, realPath, p.Params, p.DmesgLines)
	if err != nil {
		code := protocol.CodeInternal
		switch {
		case errors.Is(err, kmod.ErrInvalidModule):
			code = protocol.CodeInternal
		case errors.Is(err, kmod.ErrNotFound):
			code = protocol.CodeNotFound
		case errors.Is(err, kmod.ErrPermission):
			code = protocol.CodePermission
		case errors.Is(err, kmod.ErrBusy):
			code = protocol.CodeKmodBusy
		}
		return protocol.Response{
			ID:      req.ID,
			Type:    "res",
			OK:      false,
			Code:    code,
			Msg:     err.Error(),
			Payload: res,
		}
	}
	return protocol.NewOK(req.ID, res)
}

func (s *Server) cmdKmodUnload(req protocol.Request) protocol.Response {
	var p struct {
		Name       string `json:"name"`
		DmesgLines int    `json:"dmesg_lines"`
	}
	if err := json.Unmarshal(req.Payload, &p); err != nil || p.Name == "" {
		return protocol.NewErr(req.ID, protocol.CodeInternal, "缺少模块名称")
	}
	res, err := s.kmod.Unload(p.Name, p.DmesgLines)
	if err != nil {
		code := protocol.CodeInternal
		switch {
		case errors.Is(err, kmod.ErrNotFound):
			code = protocol.CodeNotFound
		case errors.Is(err, kmod.ErrPermission):
			code = protocol.CodePermission
		case errors.Is(err, kmod.ErrBusy):
			code = protocol.CodeKmodBusy
		}
		return protocol.Response{
			ID:      req.ID,
			Type:    "res",
			OK:      false,
			Code:    code,
			Msg:     err.Error(),
			Payload: res,
		}
	}
	return protocol.NewOK(req.ID, res)
}

func (s *Server) cmdDmesgTail(req protocol.Request) protocol.Response {
	var p struct {
		Lines int `json:"lines"`
	}
	_ = json.Unmarshal(req.Payload, &p)
	lines, err := s.kmod.DmesgTail(p.Lines)
	if err != nil {
		return protocol.NewErr(req.ID, protocol.CodeInternal, err.Error())
	}
	return protocol.NewOK(req.ID, map[string]any{
		"lines": lines,
	})
}
