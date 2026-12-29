//go:build linux

package server

import (
	"bytes"
	"syscall"
)

func kernelVersion(sim bool) string {
	var uts syscall.Utsname
	if err := syscall.Uname(&uts); err != nil {
		if sim {
			return "5.10.209 [SIM]"
		}
		return "unknown"
	}
	var b bytes.Buffer
	for _, c := range uts.Release {
		if c == 0 {
			break
		}
		b.WriteByte(byte(c))
	}
	if b.Len() == 0 {
		return "unknown"
	}
	return b.String()
}
