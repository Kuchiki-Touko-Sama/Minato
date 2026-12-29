package elfcheck

import (
	"encoding/binary"
	"testing"
)

func makeELFHeader(class, endian byte, machine uint16) []byte {
	hdr := make([]byte, 20)
	hdr[0] = 0x7F
	hdr[1] = 'E'
	hdr[2] = 'L'
	hdr[3] = 'F'
	hdr[4] = class
	hdr[5] = endian
	if endian == 2 {
		binary.BigEndian.PutUint16(hdr[18:20], machine)
	} else {
		binary.LittleEndian.PutUint16(hdr[18:20], machine)
	}
	return hdr
}

func TestInspectBytes(t *testing.T) {
	tests := []struct {
		name       string
		input      []byte
		wantELF    bool
		wantCompat string
		wantMach   string
	}{
		{"plain text", []byte("#!/bin/sh\necho hi\n"), false, CompatNone, ""},
		{"short file", []byte{0x7F, 'E', 'L', 'F'}, false, CompatNone, ""},
		{"aarch64 le", makeELFHeader(2, 1, 0x00B7), true, CompatOK, "aarch64"},
		{"x86_64 le", makeELFHeader(2, 1, 0x003E), true, CompatMismatch, "x86_64"},
		{"i386 le", makeELFHeader(1, 1, 0x0003), true, CompatMismatch, "x86 (i386)"},
		{"arm32 le", makeELFHeader(1, 1, 0x0028), true, CompatWarn, "ARM32"},
		{"mips be", makeELFHeader(1, 2, 0x0008), true, CompatWarn, "EM_0x0008"},
	}

	for _, tc := range tests {
		t.Run(tc.name, func(t *testing.T) {
			got := InspectBytes(tc.input)
			if got.IsELF != tc.wantELF {
				t.Fatalf("IsELF=%v want %v", got.IsELF, tc.wantELF)
			}
			if got.Compat != tc.wantCompat {
				t.Fatalf("Compat=%q want %q", got.Compat, tc.wantCompat)
			}
			if got.MachineName != tc.wantMach {
				t.Fatalf("MachineName=%q want %q", got.MachineName, tc.wantMach)
			}
		})
	}
}
