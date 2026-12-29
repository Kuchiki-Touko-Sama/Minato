//go:build !linux

package procmon

import (
	"errors"
	"os"
)

func listOS(onlyPorts bool, managedPID int, workdir string) ([]ProcInfo, error) {
	// Real /proc inspection is Linux-only; return self + managed process gracefully on non-Linux.
	self := ProcInfo{
		PID:       os.Getpid(),
		Name:      "rk-xferd",
		Cmd:       "rk-xferd (non-Linux host)",
		Ports:     []PortBinding{{Proto: "TCP", Addr: "0.0.0.0", Port: 9000}, {Proto: "TCP", Addr: "0.0.0.0", Port: 9001}},
		Protected: true,
	}
	out := []ProcInfo{self}
	if managedPID > 0 && !onlyPorts {
		out = append(out, ProcInfo{
			PID:            managedPID,
			Name:           "managed_lab",
			Cmd:            "[当前托管实验程序]",
			IsManaged:      true,
			WorkdirRelated: true,
		})
	}
	return out, nil
}

func killOS(pid int, force bool) error {
	proc, err := os.FindProcess(pid)
	if err != nil {
		return ErrNotFound
	}
	if force {
		err = proc.Kill()
	} else {
		err = proc.Signal(os.Interrupt)
		if err != nil {
			err = proc.Kill()
		}
	}
	if errors.Is(err, os.ErrProcessDone) {
		return ErrNotFound
	}
	return err
}
