//go:build linux

package kmod

import (
	"bufio"
	"bytes"
	"os"
	"os/exec"
	"strconv"
	"strings"
)

func listModulesOS() ([]ModuleInfo, error) {
	f, err := os.Open("/proc/modules")
	if err != nil {
		return nil, err
	}
	defer f.Close()

	var mods []ModuleInfo
	sc := bufio.NewScanner(f)
	for sc.Scan() {
		fields := strings.Fields(sc.Text())
		if len(fields) < 5 {
			continue
		}
		size, _ := strconv.ParseInt(fields[1], 10, 64)
		ref, _ := strconv.Atoi(fields[2])
		usedBy := strings.TrimSuffix(fields[3], ",")
		if usedBy == "" {
			usedBy = "-"
		}
		state := fields[4]
		mods = append(mods, ModuleInfo{
			Name:     fields[0],
			Size:     size,
			RefCount: ref,
			UsedBy:   usedBy,
			State:    state,
		})
	}
	return mods, sc.Err()
}

func loadModuleOS(realPath string, params []string, dmesgLines int) (OpResult, error) {
	argv := make([]string, 0, 1+len(params))
	argv = append(argv, realPath)
	argv = append(argv, params...)
	cmd := exec.Command("insmod", argv...)
	var out bytes.Buffer
	cmd.Stdout = &out
	cmd.Stderr = &out
	err := cmd.Run()

	tail, _ := dmesgTailOS(dmesgLines)
	output := strings.TrimSpace(out.String())
	if err != nil {
		msg := output
		if msg == "" {
			msg = err.Error()
		}
		res := OpResult{
			OK:        false,
			Output:    msg,
			DmesgTail: tail,
			NewCount:  3,
		}
		low := strings.ToLower(msg)
		if strings.Contains(low, "permission") || strings.Contains(low, "operation not permitted") || os.Geteuid() != 0 {
			return res, ErrPermission
		}
		if strings.Contains(low, "exists") {
			return res, ErrBusy
		}
		return res, err
	}
	return OpResult{
		OK:        true,
		Output:    output,
		DmesgTail: tail,
		NewCount:  3,
	}, nil
}

func unloadModuleOS(name string, dmesgLines int) (OpResult, error) {
	cmd := exec.Command("rmmod", name)
	var out bytes.Buffer
	cmd.Stdout = &out
	cmd.Stderr = &out
	err := cmd.Run()

	tail, _ := dmesgTailOS(dmesgLines)
	output := strings.TrimSpace(out.String())
	if err != nil {
		msg := output
		if msg == "" {
			msg = err.Error()
		}
		res := OpResult{
			OK:        false,
			Output:    msg,
			DmesgTail: tail,
			NewCount:  3,
		}
		low := strings.ToLower(msg)
		if strings.Contains(low, "permission") || strings.Contains(low, "operation not permitted") || os.Geteuid() != 0 {
			return res, ErrPermission
		}
		if strings.Contains(low, "in use") || strings.Contains(low, "resource temporarily unavailable") {
			return res, ErrBusy
		}
		return res, err
	}
	return OpResult{
		OK:        true,
		Output:    output,
		DmesgTail: tail,
		NewCount:  3,
	}, nil
}

func dmesgTailOS(n int) ([]string, error) {
	// Strictly no GNU-specific flags (e.g. avoid dmesg -T) for BusyBox compatibility.
	cmd := exec.Command("dmesg")
	var out bytes.Buffer
	cmd.Stdout = &out
	cmd.Stderr = &out
	err := cmd.Run()
	raw := out.String()
	if err != nil && strings.TrimSpace(raw) == "" {
		return []string{"dmesg 执行失败: " + err.Error()}, err
	}
	lines := strings.Split(strings.ReplaceAll(raw, "\r\n", "\n"), "\n")
	// Drop trailing empty line(s)
	for len(lines) > 0 && strings.TrimSpace(lines[len(lines)-1]) == "" {
		lines = lines[:len(lines)-1]
	}
	return tailSlice(lines, n), nil
}
