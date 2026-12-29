//go:build !linux

package sysinfo

import (
	"net"
	"path/filepath"
	"runtime"
	"sort"
	"syscall"
	"unsafe"
)

func collectNics(ipsByNic map[string][]string, sim bool) []NicInfo {
	ifaces, err := net.Interfaces()
	var nics []NicInfo
	if err == nil {
		for _, iface := range ifaces {
			if iface.Flags&net.FlagLoopback != 0 {
				continue
			}
			ips := ipsByNic[iface.Name]
			if len(ips) == 0 && iface.Flags&net.FlagUp == 0 {
				continue
			}
			oper := "down"
			carrier := 0
			speed := 0
			if iface.Flags&net.FlagUp != 0 {
				oper = "up"
				carrier = 1
				if sim {
					speed = 1000
				}
			}
			nics = append(nics, NicInfo{
				Name:      iface.Name,
				OperState: oper,
				Carrier:   carrier,
				SpeedMbps: speed,
				IPs:       ips,
			})
		}
	}
	sort.Slice(nics, func(i, j int) bool {
		ii := len(nics[i].IPs) > 0
		ij := len(nics[j].IPs) > 0
		if ii != ij {
			return ii
		}
		return nics[i].Name < nics[j].Name
	})
	if len(nics) == 0 && sim {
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
	if wd, ok := statDiskGeneric("WORKDIR", workdirOS, sim); ok {
		disks = append(disks, wd)
	}
	if rootOS != "" && filepath.VolumeName(rootOS) != filepath.VolumeName(workdirOS) {
		if rd, ok := statDiskGeneric("ROOT", rootOS, sim); ok {
			disks = append(disks, rd)
		}
	} else if sim && len(disks) == 1 {
		// Provide a secondary synthetic ROOT bar in --sim on single-volume hosts so UI can display both.
		total := uint64(32 * 1024 * 1024 * 1024)
		used := uint64(14 * 1024 * 1024 * 1024)
		disks = append(disks, DiskInfo{
			Label: "ROOT",
			Mount: "/ [SIM]",
			Path:  "/",
			Total: total,
			Used:  used,
			Avail: total - used,
			Pct:   calcPct(used, total),
		})
	}
	return disks
}

func statDiskGeneric(label, path string, sim bool) (DiskInfo, bool) {
	if runtime.GOOS == "windows" {
		total, avail, ok := getDiskFreeSpaceWindows(path)
		if ok {
			used := uint64(0)
			if total >= avail {
				used = total - avail
			}
			mount := filepath.VolumeName(path)
			if mount == "" {
				mount = path
			}
			if sim {
				mount += " [SIM]"
			}
			return DiskInfo{
				Label: label,
				Mount: mount,
				Path:  path,
				Total: total,
				Used:  used,
				Avail: avail,
				Pct:   calcPct(used, total),
			}, true
		}
	}
	if sim {
		total := uint64(64 * 1024 * 1024 * 1024)
		used := uint64(22 * 1024 * 1024 * 1024)
		return DiskInfo{
			Label: label,
			Mount: path + " [SIM]",
			Path:  path,
			Total: total,
			Used:  used,
			Avail: total - used,
			Pct:   calcPct(used, total),
		}, true
	}
	return DiskInfo{}, false
}

func getDiskFreeSpaceWindows(path string) (total, avail uint64, ok bool) {
	kernel32 := syscall.NewLazyDLL("kernel32.dll")
	proc := kernel32.NewProc("GetDiskFreeSpaceExW")
	ptr, err := syscall.UTF16PtrFromString(path)
	if err != nil {
		return 0, 0, false
	}
	var freeBytesAvail, totalBytes, totalFreeBytes uint64
	r1, _, _ := proc.Call(
		uintptr(unsafe.Pointer(ptr)),
		uintptr(unsafe.Pointer(&freeBytesAvail)),
		uintptr(unsafe.Pointer(&totalBytes)),
		uintptr(unsafe.Pointer(&totalFreeBytes)),
	)
	if r1 == 0 {
		return 0, 0, false
	}
	return totalBytes, freeBytesAvail, true
}
