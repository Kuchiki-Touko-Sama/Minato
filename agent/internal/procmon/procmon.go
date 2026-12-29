package procmon

import (
	"errors"
	"os"
	"strings"
	"sync"
)

var (
	ErrProtected = errors.New("受保护的系统关键进程或 rk-xferd 自身进程，禁止终止")
	ErrNotFound  = errors.New("指定 PID 进程不存在或已退出")
)

// PortBinding describes a local listening port held by a process.
type PortBinding struct {
	Proto string `json:"proto"` // "TCP" | "TCP6" | "UDP" | "UDP6"
	Addr  string `json:"addr"`
	Port  int    `json:"port"`
}

// ProcInfo matches PRD FR-08 proc_list item.
type ProcInfo struct {
	PID              int           `json:"pid"`
	Name             string        `json:"name"`
	Cmd              string        `json:"cmd"`
	Ports            []PortBinding `json:"ports,omitempty"`
	IsManaged        bool          `json:"is_managed"`
	Protected        bool          `json:"protected"`
	CriticalWarning  bool          `json:"critical_warning"`
	WorkdirRelated   bool          `json:"workdir_related"`
	Sim              bool          `json:"sim,omitempty"`
}

// Manager lists processes/ports and handles protected PID termination.
type Manager struct {
	sim            bool
	workdir        string
	managedPIDFunc func() int
	mu             sync.Mutex
	simProcs       []ProcInfo
}

// NewManager creates a process monitor.
func NewManager(sim bool, workdir string, managedPIDFunc func() int) *Manager {
	m := &Manager{
		sim:            sim,
		workdir:        workdir,
		managedPIDFunc: managedPIDFunc,
	}
	if sim {
		m.simProcs = []ProcInfo{
			{
				PID:             1,
				Name:            "init",
				Cmd:             "/sbin/init [SIM]",
				Protected:       true,
				CriticalWarning: true,
				Sim:             true,
			},
			{
				PID:             214,
				Name:            "dropbear",
				Cmd:             "/usr/sbin/dropbear -R -p 22 [SIM]",
				Ports:           []PortBinding{{Proto: "TCP", Addr: "0.0.0.0", Port: 22}},
				CriticalWarning: true,
				Sim:             true,
			},
			{
				PID:            1302,
				Name:           "rk_tcp_lab",
				Cmd:            "/userdata/rk_tcp_lab --port 8080 [SIM]",
				Ports:          []PortBinding{{Proto: "TCP", Addr: "0.0.0.0", Port: 8080}},
				WorkdirRelated: true,
				Sim:            true,
			},
			{
				PID:   1488,
				Name:  "udp_beacon",
				Cmd:   "/tmp/udp_beacon --interval 1000 [SIM]",
				Ports: []PortBinding{{Proto: "UDP", Addr: "0.0.0.0", Port: 9123}},
				Sim:   true,
			},
		}
	}
	return m
}

func isCriticalService(name string) bool {
	switch strings.ToLower(strings.TrimSpace(name)) {
	case "sshd", "dropbear", "weston", "systemd", "init":
		return true
	default:
		return false
	}
}

// IsProtected returns true for PID 1 and rk-xferd's own PID.
func IsProtected(pid int) bool {
	return pid <= 1 || pid == os.Getpid()
}

// List returns active processes (filtered to port holders when onlyPorts=true).
func (m *Manager) List(onlyPorts bool) ([]ProcInfo, error) {
	managedPID := 0
	if m.managedPIDFunc != nil {
		managedPID = m.managedPIDFunc()
	}
	if m.sim {
		return m.listSim(onlyPorts, managedPID), nil
	}
	return listOS(onlyPorts, managedPID, m.workdir)
}

// Kill terminates pid (SIGTERM when force=false, SIGKILL when force=true).
func (m *Manager) Kill(pid int, force bool) error {
	if IsProtected(pid) {
		return ErrProtected
	}
	if m.sim {
		return m.killSim(pid)
	}
	return killOS(pid, force)
}

func (m *Manager) listSim(onlyPorts bool, managedPID int) []ProcInfo {
	m.mu.Lock()
	defer m.mu.Unlock()
	out := make([]ProcInfo, 0, len(m.simProcs)+2)

	self := ProcInfo{
		PID:       os.Getpid(),
		Name:      "rk-xferd",
		Cmd:       "rk-xferd --sim [当前 Agent]",
		Ports:     []PortBinding{{Proto: "TCP", Addr: "0.0.0.0", Port: 9000}, {Proto: "TCP", Addr: "0.0.0.0", Port: 9001}},
		Protected: true,
		Sim:       true,
	}
	if !onlyPorts || len(self.Ports) > 0 {
		out = append(out, self)
	}
	if managedPID > 0 && managedPID != os.Getpid() {
		mp := ProcInfo{
			PID:            managedPID,
			Name:           "managed_lab",
			Cmd:            "[当前托管实验程序]",
			IsManaged:      true,
			WorkdirRelated: true,
		}
		if !onlyPorts {
			out = append(out, mp)
		}
	}
	for _, p := range m.simProcs {
		if onlyPorts && len(p.Ports) == 0 {
			continue
		}
		out = append(out, p)
	}
	return out
}

func (m *Manager) killSim(pid int) error {
	if managed := m.managedPIDFunc(); managed > 0 && pid == managed {
		return killOS(pid, true)
	}
	m.mu.Lock()
	defer m.mu.Unlock()
	for i, p := range m.simProcs {
		if p.PID == pid {
			if p.Protected {
				return ErrProtected
			}
			m.simProcs = append(m.simProcs[:i], m.simProcs[i+1:]...)
			return nil
		}
	}
	// Fallback to checking if it's a real host pid? In sim mode stay safe and return not found.
	return ErrNotFound
}
