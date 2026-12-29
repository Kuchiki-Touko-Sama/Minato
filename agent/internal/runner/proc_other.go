//go:build !linux

package runner

import (
	"errors"
	"os"
	"os/exec"
)

func prepareCmd(cmd *exec.Cmd) {
	// Process groups are handled differently on non-Linux hosts.
}

func signalProcessGroup(pid int, force bool) error {
	if pid <= 1 {
		return errors.New("拒绝向受保护进程发送信号")
	}
	proc, err := os.FindProcess(pid)
	if err != nil {
		return err
	}
	if force {
		return proc.Kill()
	}
	if err := proc.Signal(os.Interrupt); err != nil {
		return proc.Kill()
	}
	return nil
}

func extractExitStatus(ps *os.ProcessState) (exitCode int, sigName string) {
	if ps == nil {
		return -1, ""
	}
	exitCode = ps.ExitCode()
	return exitCode, ""
}
