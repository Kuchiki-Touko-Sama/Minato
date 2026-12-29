package protocol

import (
	"encoding/binary"
	"errors"
	"fmt"
	"io"
)

const (
	FrameHeaderSize = 16
	MaxFramePayload = 4 * 1024 * 1024 // 4 MiB safety cap
)

// MagicBytes is ASCII "RKXF" (0x52 0x4B 0x58 0x46).
var MagicBytes = [4]byte{0x52, 0x4B, 0x58, 0x46}

// Frame types on TCP data channel (default :9001).
const (
	FrameBind   byte = 0x01 // Payload: UTF-8 task_id
	FrameData   byte = 0x02 // Payload: raw file chunk bytes
	FrameEnd    byte = 0x03 // Payload: optional JSON metadata (e.g. expected hash)
	FrameAck    byte = 0x04 // Payload: JSON ack / verify result
	FrameCancel byte = 0x05 // Payload: JSON error / cancel reason
)

// Frame represents a binary data channel frame.
type Frame struct {
	Type    byte
	Flags   byte
	Seq     uint32
	Payload []byte
}

var (
	ErrBadMagic       = errors.New("无效的数据帧 Magic 标识")
	ErrPayloadTooLong = errors.New("数据帧 Payload 超出上限")
)

// WriteFrame writes a 16-byte big-endian header followed by payload bytes.
func WriteFrame(w io.Writer, frameType, flags byte, seq uint32, payload []byte) error {
	if len(payload) > MaxFramePayload {
		return fmt.Errorf("%w: %d", ErrPayloadTooLong, len(payload))
	}
	var hdr [FrameHeaderSize]byte
	copy(hdr[0:4], MagicBytes[:])
	hdr[4] = frameType
	hdr[5] = flags
	hdr[6] = 0
	hdr[7] = 0
	binary.BigEndian.PutUint32(hdr[8:12], uint32(len(payload)))
	binary.BigEndian.PutUint32(hdr[12:16], seq)

	if _, err := w.Write(hdr[:]); err != nil {
		return err
	}
	if len(payload) > 0 {
		if _, err := w.Write(payload); err != nil {
			return err
		}
	}
	return nil
}

// ReadFrameHeader reads only the 16-byte header and validates magic and length.
func ReadFrameHeader(r io.Reader) (frameType, flags byte, length, seq uint32, err error) {
	var hdr [FrameHeaderSize]byte
	if _, err = io.ReadFull(r, hdr[:]); err != nil {
		return 0, 0, 0, 0, err
	}
	if hdr[0] != MagicBytes[0] || hdr[1] != MagicBytes[1] || hdr[2] != MagicBytes[2] || hdr[3] != MagicBytes[3] {
		return 0, 0, 0, 0, ErrBadMagic
	}
	frameType = hdr[4]
	flags = hdr[5]
	length = binary.BigEndian.Uint32(hdr[8:12])
	seq = binary.BigEndian.Uint32(hdr[12:16])
	if length > MaxFramePayload {
		return 0, 0, 0, 0, fmt.Errorf("%w: %d", ErrPayloadTooLong, length)
	}
	return frameType, flags, length, seq, nil
}

// ReadFrame reads a full binary frame from r.
func ReadFrame(r io.Reader) (Frame, error) {
	ft, flags, length, seq, err := ReadFrameHeader(r)
	if err != nil {
		return Frame{}, err
	}
	var payload []byte
	if length > 0 {
		payload = make([]byte, length)
		if _, err := io.ReadFull(r, payload); err != nil {
			return Frame{}, err
		}
	}
	return Frame{
		Type:    ft,
		Flags:   flags,
		Seq:     seq,
		Payload: payload,
	}, nil
}
