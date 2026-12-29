//go:build linux

package procmon

import (
	"bufio"
	"encoding/hex"
	"errors"
	"fmt"
	"net"
	"os"
	"path/filepath"
	"sort"
	"strconv"
	"strings"
	"syscall"
)

func listOS(onlyPorts bool, managedPID int, workdir string) ([]ProcInfo, error) {
	inodePorts := parseProcNetPorts()
	entries, err := os.ReadDir("/proc")
	if err != nil {
		return nil, err
	}

	selfPID := os.Getpid()
	procs := make([]ProcInfo, 0, 128)
	for _, entry := range entries {
		if !entry.IsDir() {
			continue
		}
		pid, err := strconv.Atoi(entry.Name())
		if err != nil || pid <= 0 {
			continue
		}
		procDir := filepath.Join("/proc", entry.Name())
		name := readFirstLine(filepath.Join(procDir, "comm"))
		if name == "" {
			// Process exited mid-scan.
			continue
		}
		cmd := readCmdline(filepath.Join(procDir, "cmdline"))
		if cmd == "" {
			cmd = name
		}
		ports := collectProcessPorts(procDir, inodePorts)
		if onlyPorts && len(ports) == 0 {
			continue
		}
		cwdTarget, _ := os.Readlink(filepath.Join(procDir, "cwd"))
		workdirRel := false
		if workdir != "" && workdir != "/" {
			if strings.HasPrefix(cwdTarget, workdir) || strings.Contains(cmd, workdir) {
				workdirRel = true
			}
		}

		procs = append(procs, ProcInfo{
			PID:             pid,
			Name:            name,
			Cmd:             cmd,
			Ports:           ports,
			IsManaged:       managedPID > 0 && pid == managedPID,
			Protected:       pid == 1 || pid == selfPID,
			CriticalWarning: isCriticalService(name),
			WorkdirRelated:  workdirRel,
		})
	}

	sort.Slice(procs, func(i, j int) bool {
		if procs[i].IsManaged != procs[j].IsManaged {
			return procs[i].IsManaged
		}
		hi := len(procs[i].Ports) > 0
		hj := len(procs[j].Ports) > 0
		if hi != hj {
			return hi
		}
		return procs[i].PID < procs[j].PID
	})
	return procs, nil
}

func killOS(pid int, force bool) error {
	sig := syscall.SIGTERM
	if force {
		sig = syscall.SIGKILL
	}
	err := syscall.Kill(pid, sig)
	if errors.Is(err, syscall.ESRCH) {
		return ErrNotFound
	}
	return err
}

func parseProcNetPorts() map[string][]PortBinding {
	out := make(map[string][]PortBinding)
	sources := []struct {
		file       string
		proto      string
		wantState  string
		isIPv6     bool
	}{
		{"/proc/net/tcp", "TCP", "0A", false},
		{"/proc/net/tcp6", "TCP6", "0A", true},
		{"/proc/net/udp", "UDP", "07", false},
		{"/proc/net/udp6", "UDP6", "07", true},
	}
	for _, src := range sources {
		f, err := os.Open(src.file)
		if err != nil {
			continue
		}
		sc := bufio.NewScanner(f)
		lineNo := 0
		for sc.Scan() {
			lineNo++
			if lineNo == 1 {
				continue // skip header
			}
			fields := strings.Fields(sc.Text())
			if len(fields) < 10 {
				continue
			}
			state := fields[3]
			if src.wantState != "" && state != src.wantState {
				continue
			}
			addr, port, ok := parseHexAddrPort(fields[1], src.isIPv6)
			if !ok || port == 0 {
				continue
			}
			inode := fields[9]
			if inode == "" || inode == "0" {
				continue
			}
			out[inode] = append(out[inode], PortBinding{
				Proto: src.proto,
				Addr:  addr,
				Port:  port,
			})
		}
		_ = f.Close()
	}
	return out
}

func parseHexAddrPort(token string, isIPv6 bool) (addr string, port int, ok bool) {
	parts := strings.Split(token, ":")
	if len(parts) != 2 {
		return "", 0, false
	}
	pVal, err := strconv.ParseInt(parts[1], 16, 32)
	if err != nil {
		return "", 0, false
	}
	port = int(pVal)
	raw, err := hex.DecodeString(parts[0])
	if err != nil {
		return parts[0], port, true
	}
	if !isIPv6 && len(raw) == 4 {
		// /proc/net/tcp stores IPv4 in little-endian byte order on x86/arm64.
		addr = fmt.Sprintf("%d.%d.%d.%d", raw[3], raw[2], raw[1], raw[0])
		return addr, port, true
	}
	if isIPv6 && len(raw) == 16 {
		// Four 32-bit little-endian words.
		ip := make(net.IP, 16)
		for i := 0; i < 16; i += 4 {
			ip[i] = raw[i+3]
			ip[i+1] = raw[i+2]
			ip[i+2] = raw[i+1]
			ip[i+3] = raw[i]
		}
		return ip.String(), port, true
	}
	return parts[0], port, true
}

func collectProcessPorts(procDir string, inodePorts map[string][]PortBinding) []PortBinding {
	fdDir := filepath.Join(procDir, "fd")
	entries, err := os.ReadDir(fdDir)
	if err != nil {
		return nil
	}
	seen := make(map[string]struct{})
	var ports []PortBinding
	for _, entry := range entries {
		link, err := os.Readlink(filepath.Join(fdDir, entry.Name()))
		if err != nil || !strings.HasPrefix(link, "socket:[") || !strings.HasSuffix(link, "]") {
			continue
		}
		inode := link[len("socket:[") : len(link)-1]
		bindings, ok := inodePorts[inode]
		if !ok {
			continue
		}
		for _, b := range bindings {
			key := fmt.Sprintf("%s:%d:%s", b.Proto, b.Port, b.Addr)
			if _, dup := seen[key]; dup {
				continue
			}
			seen[key] = struct{}{}
			ports = append(ports, b)
		}
	}
	sort.Slice(ports, func(i, j int) bool {
		if ports[i].Port != ports[j].Port {
			return ports[i].Port < ports[j].Port
		}
		return ports[i].Proto < ports[j].Proto
	})
	return ports
}

func readFirstLine(p string) string {
	b, err := os.ReadFile(p)
	if err != nil {
		return ""
	}
	return strings.TrimSpace(string(b))
}

func readCmdline(p string) string {
	b, err := os.ReadFile(p)
	if err != nil || len(b) == 0 {
		return ""
	}
	for i := range b {
		if b[i] == 0 {
			b[i] = ' '
		}
	}
	s := strings.TrimSpace(string(b))
	if len(s) > 220 {
		return s[:220] + "..."
	}
	return s
}
