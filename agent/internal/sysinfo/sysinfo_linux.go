//go:build linux

package sysinfo

import (
	"os"
	"path/filepath"
	"sort"
	"strconv"
	"strings"
	"syscall"
)

func collectNics(ipsByNic map[string][]string, sim bool) []NicInfo {
	const netDir = "/sys/class/net"
	entries, err := os.ReadDir(netDir)
	if err != nil {
		return nil
	}
	var nics []NicInfo
	for _, entry := range entries {
		name := entry.Name()
		if !filterFriendlyNicName(name) {
			continue
		}
		base := filepath.Join(netDir, name)
		oper := readTrim(filepath.Join(base, "operstate"))
		if oper == "" {
			oper = "unknown"
		}
		carrier := -1
		if cStr := readTrim(filepath.Join(base, "carrier")); cStr != "" {
			if c, err := strconv.Atoi(cStr); err == nil {
				carrier = c
			}
		}
		speed := 0
		if sStr := readTrim(filepath.Join(base, "speed")); sStr != "" {
			if s, err := strconv.Atoi(sStr); err == nil && s > 0 {
				speed = s
			}
		}
		nics = append(nics, NicInfo{
			Name:      name,
			OperState: oper,
			Carrier:   carrier,
			SpeedMbps: speed,
			IPs:       ipsByNic[name],
		})
	}
	sort.Slice(nics, func(i, j int) bool {
		// Prioritize interfaces with UP state and IPv4 addresses.
		ui := nics[i].OperState == "up"
		uj := nics[j].OperState == "up"
		if ui != uj {
			return ui
		}
		ii := len(nics[i].IPs) > 0
		ij := len(nics[j].IPs) > 0
		if ii != ij {
			return ii
		}
		return nics[i].Name < nics[j].Name
	})
	if sim && len(nics) == 0 {
		nics = []NicInfo{{
			Name:      "eth0",
			OperState: "up",
			Carrier:   1,
			SpeedMbps: 1000,
			IPs:       []string{"192.168.10.10"},
		}}
	}
	return nics
}

func collectDisks(workdirOS, rootOS string, sim bool) []DiskInfo {
	var disks []DiskInfo
	workDisk, workDev, okW := statFS("WORKDIR", workdirOS, sim)
	if okW {
		disks = append(disks, workDisk)
	}
	rootMount := "/"
	if !sim && rootOS != "" && rootOS != "/" {
		rootMount = rootOS
	}
	if rootOS != "" && rootOS != workdirOS {
		rootDisk, rootDev, okR := statFS("ROOT", rootMount, sim)
		if okR && (!okW || rootDev != workDev) {
			disks = append(disks, rootDisk)
		}
	}
	return disks
}

func statFS(label, path string, sim bool) (DiskInfo, uint64, bool) {
	if path == "" {
		path = "/"
	}
	var st syscall.Statfs_t
	if err := syscall.Statfs(path, &st); err != nil {
		return DiskInfo{}, 0, false
	}
	var dev uint64
	var sysSt syscall.Stat_t
	if err := syscall.Stat(path, &sysSt); err == nil {
		dev = uint64(sysSt.Dev)
	}
	bsize := uint64(st.Bsize)
	total := st.Blocks * bsize
	avail := st.Bavail * bsize
	free := st.Bfree * bsize
	used := uint64(0)
	if total >= free {
		used = total - free
	}
	mount := path
	if sim {
		mount = path + " [SIM]"
	}
	return DiskInfo{
		Label: label,
		Mount: mount,
		Path:  path,
		Total: total,
		Used:  used,
		Avail: avail,
		Pct:   calcPct(used, total),
	}, dev, true
}

func readTrim(p string) string {
	b, err := os.ReadFile(p)
	if err != nil {
		return ""
	}
	return strings.TrimSpace(string(b))
}
