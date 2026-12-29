//go:build !linux

package server

import "runtime"

func kernelVersion(sim bool) string {
	if sim {
		return "5.10.209-rk3588 [SIM]"
	}
	return runtime.GOOS + "/" + runtime.GOARCH
}
