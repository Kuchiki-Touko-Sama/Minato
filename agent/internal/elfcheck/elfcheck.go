package elfcheck

import (
	"encoding/binary"
	"fmt"
	"io"
	"os"
)

const (
	CompatNone     = "none"
	CompatOK       = "ok"
	CompatWarn     = "warn"
	CompatMismatch = "mismatch"
)

// Result holds the ELF architecture check result derived from the first 20 bytes.
type Result struct {
	IsELF       bool   `json:"is_elf"`
	Class       string `json:"class"`        // "32-bit" | "64-bit" | ""
	Endian      string `json:"endian"`       // "little" | "big" | ""
	MachineHex  string `json:"machine_hex"`  // e.g. "0x00B7"
	MachineName string `json:"machine_name"` // e.g. "aarch64"
	Compat      string `json:"compat"`       // "none" | "ok" | "warn" | "mismatch"
	Message     string `json:"message,omitempty"`
}

// InspectBytes parses the first 20 bytes of a file.
// Strictly limited to ELF architecture detection (no CRLF/ldd checks per PRD FR-05).
func InspectBytes(header []byte) Result {
	if len(header) < 20 || header[0] != 0x7F || header[1] != 'E' || header[2] != 'L' || header[3] != 'F' {
		return Result{
			IsELF:  false,
			Compat: CompatNone,
		}
	}

	res := Result{IsELF: true}
	switch header[4] {
	case 1:
		res.Class = "32-bit"
	case 2:
		res.Class = "64-bit"
	default:
		res.Class = fmt.Sprintf("unknown(%d)", header[4])
	}

	var order binary.ByteOrder
	switch header[5] {
	case 1:
		res.Endian = "little"
		order = binary.LittleEndian
	case 2:
		res.Endian = "big"
		order = binary.BigEndian
	default:
		res.Endian = fmt.Sprintf("unknown(%d)", header[5])
		res.Compat = CompatWarn
		res.MachineName = "unknown"
		res.Message = "未知的 ELF 字节序"
		return res
	}

	machine := order.Uint16(header[18:20])
	res.MachineHex = fmt.Sprintf("0x%04X", machine)

	switch machine {
	case 0x00B7: // EM_AARCH64 (183)
		res.MachineName = "aarch64"
		res.Compat = CompatOK
		res.Message = "匹配 RK3588 (ARM64)"
	case 0x003E: // EM_X86_64 (62)
		res.MachineName = "x86_64"
		res.Compat = CompatMismatch
		res.Message = "该文件为 x86_64 程序，无法在 RK3588（ARM64）上直接运行"
	case 0x0003: // EM_386 (3)
		res.MachineName = "x86 (i386)"
		res.Compat = CompatMismatch
		res.Message = "该文件为 x86 程序，无法在 RK3588（ARM64）上直接运行"
	case 0x0028: // EM_ARM (40)
		res.MachineName = "ARM32"
		res.Compat = CompatWarn
		res.Message = "32 位 ARM 程序，取决于板端 Buildroot 是否包含 32 位运行库"
	default:
		res.MachineName = fmt.Sprintf("EM_%s", res.MachineHex)
		res.Compat = CompatWarn
		res.Message = fmt.Sprintf("未知架构 %s，可能无法在 RK3588（ARM64）上运行", res.MachineHex)
	}
	return res
}

// InspectFile opens path and reads up to 20 bytes to inspect its ELF header.
func InspectFile(path string) (Result, error) {
	f, err := os.Open(path)
	if err != nil {
		return Result{}, err
	}
	defer f.Close()

	var buf [20]byte
	n, err := io.ReadFull(f, buf[:])
	if err != nil && err != io.ErrUnexpectedEOF && err != io.EOF {
		return Result{}, err
	}
	return InspectBytes(buf[:n]), nil
}
