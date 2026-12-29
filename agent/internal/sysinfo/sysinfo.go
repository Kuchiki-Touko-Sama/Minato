package sysinfo

import (
	"net"
	"sort"
	"strings"
)

// NicInfo reports link state for a network interface.
type NicInfo struct {
	Name      string `json:"name"`
	OperState string `json:"operstate"`            // "up" | "down" | "unknown"
	Carrier   int    `json:"carrier"`              // 1=connected, 0=disconnected, -1=unknown
	SpeedMbps int    `json:"speed_mbps,omitempty"` // 0 if unknown/unavailable
	IPs       []string `json:"ips,omitempty"`
}

// DiskInfo reports partition capacity and usage percentage.
type DiskInfo struct {
	Label string  `json:"label"` // "WORKDIR" | "ROOT"
	Mount string  `json:"mount"`
	Path  string  `json:"path"`
	Total uint64  `json:"total"`
	Used  uint64  `json:"used"`
	Avail uint64  `json:"avail"`
	Pct   float64 `json:"pct"`
}

// Snapshot is the payload for telemetry / telemetry_get.
type Snapshot struct {
	IPs   []string   `json:"ips"`
	Nics  []NicInfo  `json:"nics"`
	Disks []DiskInfo `json:"disks"`
	Sim   bool       `json:"sim"`
}

// Collect gathers IPs, NIC link states, and disk space for workdir and root.
func Collect(workdirOS, rootOS string, sim bool) Snapshot {
	ips, nicMap := collectIPs()
	nics := collectNics(nicMap, sim)
	disks := collectDisks(workdirOS, rootOS, sim)

	if sim && len(ips) == 0 {
		ips = []string{"eth0: 192.168.10.10 [SIM]"}
	}
	return Snapshot{
		IPs:   ips,
		Nics:  nics,
		Disks: disks,
		Sim:   sim,
	}
}

func collectIPs() (formatted []string, byNic map[string][]string) {
	byNic = make(map[string][]string)
	ifaces, err := net.Interfaces()
	if err != nil {
		return formatted, byNic
	}
	for _, iface := range ifaces {
		if iface.Flags&net.FlagLoopback != 0 {
			continue
		}
		addrs, err := iface.Addrs()
		if err != nil {
			continue
		}
		for _, addr := range addrs {
			var ip net.IP
			switch v := addr.(type) {
			case *net.IPNet:
				ip = v.IP
			case *net.IPAddr:
				ip = v.IP
			}
			if ip == nil || ip.IsLoopback() {
				continue
			}
			ip4 := ip.To4()
			if ip4 == nil {
				continue
			}
			s := ip4.String()
			byNic[iface.Name] = append(byNic[iface.Name], s)
			formatted = append(formatted, iface.Name+": "+s)
		}
	}
	sort.Strings(formatted)
	return formatted, byNic
}

func calcPct(used, total uint64) float64 {
	if total == 0 {
		return 0
	}
	pct := float64(used) * 100.0 / float64(total)
	if pct < 0 {
		return 0
	}
	if pct > 100 {
		return 100
	}
	return pct
}

func filterFriendlyNicName(name string) bool {
	low := strings.ToLower(name)
	return low != "lo" && !strings.HasPrefix(low, "lo")
}
