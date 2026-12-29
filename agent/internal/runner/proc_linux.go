//go:build linux

package runner

import (
	"errors"
	"os"
	"os/exec"
	"syscall"
)

func prepareCmd(cmd *exec.Cmd) {
	cmd.SysProcAttr = &syscall.SysProcAttr{Setpgid: true}
}

func signalProcessGroup(pid int, force bool) error {
	if pid <= 1 {
		return errors.New("拒绝向受保护进程发送信号")
	}
	sig := syscall.SIGTERM
	if force {
		sig = syscall.SIGKILL
	}
	// Negative PID targets the entire process group created with Setpgid: true.
	return syscall.Kill(-pid, sig)
}

func extractExitStatus(ps *os.ProcessState) (exitCode int, sigName string) {
	if ps == nil {
		return -1, ""
	}
	exitCode = ps.ExitCode()
	if ws, ok := ps.Sys().(syscall.WaitStatus); ok && ws.Signaled() {
		sigName = ws.Signal().String()
	}
	return exitCode, sigName
}
