package kmod

import (
	"errors"
	"fmt"
	"os"
	"path"
	"strings"
	"sync"
	"time"
)

var (
	ErrInvalidModule = errors.New("加载目标不是有效的 .ko 内核模块文件")
	ErrNotFound      = errors.New("指定的 .ko 文件或模块不存在")
	ErrBusy          = errors.New("模块正在使用中或被其他模块依赖，无法卸载")
	ErrPermission    = errors.New("权限不足，真机加载/卸载内核模块需要 root 权限")
)

// ModuleInfo mirrors PRD FR-09 /proc/modules fields.
type ModuleInfo struct {
	Name     string `json:"name"`
	Size     int64  `json:"size"`
	RefCount int    `json:"ref_count"`
	UsedBy   string `json:"used_by"`
	State    string `json:"state"`
	Sim      bool   `json:"sim,omitempty"`
}

// OpResult is returned by kmod_load and kmod_unload with trailing dmesg output.
type OpResult struct {
	OK        bool     `json:"ok"`
	Output    string   `json:"output"`
	DmesgTail []string `json:"dmesg_tail"`
	NewCount  int      `json:"new_count"`
}

// Manager handles loaded modules, insmod/rmmod, and dmesg tail collection.
type Manager struct {
	sim      bool
	mu       sync.Mutex
	simMods  []ModuleInfo
	simDmesg []string
}

// NewManager initializes the module manager (with stateful mock in --sim mode).
func NewManager(sim bool) *Manager {
	m := &Manager{sim: sim}
	if sim {
		m.simMods = []ModuleInfo{
			{Name: "rk_demo_gpio", Size: 16384, RefCount: 0, UsedBy: "-", State: "Live", Sim: true},
			{Name: "rk_sim_core", Size: 32768, RefCount: 1, UsedBy: "rk_sim_pwm", State: "Live", Sim: true},
			{Name: "rk_sim_pwm", Size: 12288, RefCount: 0, UsedBy: "-", State: "Live", Sim: true},
		}
		m.simDmesg = []string{
			"[    0.000000] [SIM] Booting Linux on ElfBoard ELF 2 (RK3588 aarch64)",
			"[    1.204112] [SIM] rk_demo_gpio: registered demo GPIO char device",
			"[    1.488920] [SIM] rk_sim_core: core framework ready",
			"[    1.512004] [SIM] rk_sim_pwm: bound to rk_sim_core",
		}
	}
	return m
}

// ClampDmesgLines constrains requested tail lines to [20, 100] with default 30.
func ClampDmesgLines(n int) int {
	if n <= 0 {
		return 30
	}
	if n < 20 {
		return 20
	}
	if n > 100 {
		return 100
	}
	return n
}

// List returns currently loaded kernel modules.
func (m *Manager) List() ([]ModuleInfo, error) {
	if m.sim {
		m.mu.Lock()
		defer m.mu.Unlock()
		out := make([]ModuleInfo, len(m.simMods))
		copy(out, m.simMods)
		return out, nil
	}
	return listModulesOS()
}

// Load runs insmod with explicit argv (never via shell) and captures trailing dmesg.
func (m *Manager) Load(virtualPath, realPath string, params []string, dmesgLines int) (OpResult, error) {
	n := ClampDmesgLines(dmesgLines)
	if !strings.HasSuffix(strings.ToLower(virtualPath), ".ko") {
		return OpResult{}, ErrInvalidModule
	}
	info, err := os.Stat(realPath)
	if err != nil {
		if os.IsNotExist(err) {
			return OpResult{}, ErrNotFound
		}
		return OpResult{}, err
	}
	if info.IsDir() {
		return OpResult{}, ErrInvalidModule
	}

	if m.sim {
		return m.loadSim(virtualPath, info.Size(), params, n)
	}
	return loadModuleOS(realPath, params, n)
}

// Unload runs rmmod for name and captures trailing dmesg.
func (m *Manager) Unload(name string, dmesgLines int) (OpResult, error) {
	name = strings.TrimSpace(name)
	if name == "" || strings.ContainsAny(name, `/\ ;&|`) {
		return OpResult{}, ErrInvalidModule
	}
	n := ClampDmesgLines(dmesgLines)
	if m.sim {
		return m.unloadSim(name, n)
	}
	return unloadModuleOS(name, n)
}

// DmesgTail returns the last N lines of kernel dmesg output.
func (m *Manager) DmesgTail(lines int) ([]string, error) {
	n := ClampDmesgLines(lines)
	if m.sim {
		m.mu.Lock()
		defer m.mu.Unlock()
		return tailSlice(m.simDmesg, n), nil
	}
	return dmesgTailOS(n)
}

func (m *Manager) loadSim(virtualPath string, fileSize int64, params []string, n int) (OpResult, error) {
	base := path.Base(virtualPath)
	modName := strings.TrimSuffix(base, path.Ext(base))
	modName = strings.ReplaceAll(modName, "-", "_")
	ts := fmt.Sprintf("[%8.3f]", float64(time.Now().Unix()%10000)+0.421)

	m.mu.Lock()
	defer m.mu.Unlock()
	for _, existing := range m.simMods {
		if existing.Name == modName {
			line := fmt.Sprintf("%s [SIM] insmod %s failed: File exists", ts, virtualPath)
			m.appendSimDmesg(line)
			return OpResult{
				OK:        false,
				Output:    "模块已加载: " + modName,
				DmesgTail: tailSlice(m.simDmesg, n),
				NewCount:  1,
			}, ErrBusy
		}
	}
	size := fileSize
	if size < 4096 {
		size = 8192
	}
	m.simMods = append([]ModuleInfo{{
		Name:     modName,
		Size:     size,
		RefCount: 0,
		UsedBy:   "-",
		State:    "Live",
		Sim:      true,
	}}, m.simMods...)

	paramDesc := ""
	if len(params) > 0 {
		paramDesc = " params=" + strings.Join(params, " ")
	}
	l1 := fmt.Sprintf("%s [SIM] insmod %s%s", ts, virtualPath, paramDesc)
	l2 := fmt.Sprintf("%s [SIM] %s: init succeeded (simulated)", ts, modName)
	m.appendSimDmesg(l1, l2)

	return OpResult{
		OK:        true,
		Output:    fmt.Sprintf("[SIM] 已模拟加载模块 %s", modName),
		DmesgTail: tailSlice(m.simDmesg, n),
		NewCount:  2,
	}, nil
}

func (m *Manager) unloadSim(name string, n int) (OpResult, error) {
	ts := fmt.Sprintf("[%8.3f]", float64(time.Now().Unix()%10000)+0.889)
	m.mu.Lock()
	defer m.mu.Unlock()
	for i, mod := range m.simMods {
		if mod.Name == name {
			if mod.RefCount > 0 {
				line := fmt.Sprintf("%s [SIM] rmmod %s failed: Module is in use (ref=%d, used_by=%s)", ts, name, mod.RefCount, mod.UsedBy)
				m.appendSimDmesg(line)
				return OpResult{
					OK:        false,
					Output:    fmt.Sprintf("[SIM] 模块 %s 正被使用（引用计数 %d，依赖：%s）", name, mod.RefCount, mod.UsedBy),
					DmesgTail: tailSlice(m.simDmesg, n),
					NewCount:  1,
				}, ErrBusy
			}
			m.simMods = append(m.simMods[:i], m.simMods[i+1:]...)
			line := fmt.Sprintf("%s [SIM] rmmod %s: exit completed (simulated)", ts, name)
			m.appendSimDmesg(line)
			return OpResult{
				OK:        true,
				Output:    fmt.Sprintf("[SIM] 已模拟卸载模块 %s", name),
				DmesgTail: tailSlice(m.simDmesg, n),
				NewCount:  1,
			}, nil
		}
	}
	line := fmt.Sprintf("%s [SIM] rmmod %s failed: Module not loaded", ts, name)
	m.appendSimDmesg(line)
	return OpResult{
		OK:        false,
		Output:    "模块未加载: " + name,
		DmesgTail: tailSlice(m.simDmesg, n),
		NewCount:  1,
	}, ErrNotFound
}

func (m *Manager) appendSimDmesg(lines ...string) {
	m.simDmesg = append(m.simDmesg, lines...)
	if len(m.simDmesg) > 200 {
		m.simDmesg = m.simDmesg[len(m.simDmesg)-200:]
	}
}

func tailSlice(src []string, n int) []string {
	if len(src) <= n {
		out := make([]string, len(src))
		copy(out, src)
		return out
	}
	out := make([]string, n)
	copy(out, src[len(src)-n:])
	return out
}
