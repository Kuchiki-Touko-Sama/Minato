package server

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"log"
	"net"
	"os"
	"runtime"
	"strings"
	"sync"
	"sync/atomic"
	"syscall"
	"time"

	"rk-xferd/internal/fsops"
	"rk-xferd/internal/kmod"
	"rk-xferd/internal/procmon"
	"rk-xferd/internal/protocol"
	"rk-xferd/internal/runner"
	"rk-xferd/internal/sysinfo"
)

// Config holds CLI configuration for rk-xferd.
type Config struct {
	CtrlAddr     string
	DataAddr     string
	DiscoverAddr string
	Root         string
	Workdir      string
	Sim          bool
	Token        string
	TelemetryMs  int
}

type transferKind int

const (
	transferUpload transferKind = iota
	transferDownload
)

type transferTask struct {
	id         string
	kind       transferKind
	remotePath string
	targetOS   string
	partPath   string
	metaPath   string
	size       int64
	mtime      int64
	offset     int64
	algo       string
	chunkSize  int
	ensureExec bool
	createdAt  time.Time
	bound      atomic.Bool
}

type clientConn struct {
	mu      sync.Mutex
	conn    net.Conn
	authed  bool
	closed  atomic.Bool
	encErr  error
}

func (c *clientConn) sendJSON(v any) error {
	if c.closed.Load() {
		return errors.New("connection closed")
	}
	b, err := json.Marshal(v)
	if err != nil {
		return err
	}
	b = append(b, '\n')
	c.mu.Lock()
	defer c.mu.Unlock()
	_ = c.conn.SetWriteDeadline(time.Now().Add(10 * time.Second))
	_, err = c.conn.Write(b)
	if err != nil {
		c.encErr = err
	}
	return err
}

func (c *clientConn) close() {
	if c.closed.CompareAndSwap(false, true) {
		_ = c.conn.Close()
	}
}

// Server coordinates the dual-channel TCP control (:9000) and data (:9001) listeners.
type Server struct {
	cfg     Config
	sandbox *fsops.Sandbox
	runner  *runner.Manager
	procmon *procmon.Manager
	kmod    *kmod.Manager

	ctrlLn net.Listener
	dataLn net.Listener

	taskSeq atomic.Uint64
	tasksMu sync.Mutex
	tasks   map[string]*transferTask

	clientsMu sync.RWMutex
	clients   map[*clientConn]struct{}
}

// New constructs a Server from Config.
func New(cfg Config) (*Server, error) {
	if cfg.CtrlAddr == "" {
		cfg.CtrlAddr = ":9000"
	}
	if cfg.DataAddr == "" {
		cfg.DataAddr = ":9001"
	}
	if cfg.TelemetryMs < 500 {
		cfg.TelemetryMs = 1500
	}
	sb, err := fsops.NewSandbox(cfg.Root, cfg.Workdir)
	if err != nil {
		return nil, fmt.Errorf("初始化根目录沙箱失败: %w", err)
	}

	s := &Server{
		cfg:     cfg,
		sandbox: sb,
		tasks:   make(map[string]*transferTask),
		clients: make(map[*clientConn]struct{}),
		kmod:    kmod.NewManager(cfg.Sim),
	}

	s.runner = runner.NewManager(
		func(out runner.OutputPayload) {
			s.broadcastEvent("run_output", out)
		},
		func(exit runner.ExitPayload) {
			s.broadcastEvent("run_exit", exit)
		},
	)
	s.procmon = procmon.NewManager(cfg.Sim, sb.Workdir(), s.runner.CurrentPID)
	return s, nil
}

// Start binds listeners and runs serve loops until ctx is canceled.
func (s *Server) Start(ctx context.Context) error {
	ctrlLn, err := net.Listen("tcp", s.cfg.CtrlAddr)
	if err != nil {
		return fmt.Errorf("监听控制通道 %s 失败: %w", s.cfg.CtrlAddr, err)
	}
	dataLn, err := net.Listen("tcp", s.cfg.DataAddr)
	if err != nil {
		_ = ctrlLn.Close()
		return fmt.Errorf("监听数据通道 %s 失败: %w", s.cfg.DataAddr, err)
	}
	s.ctrlLn = ctrlLn
	s.dataLn = dataLn

	log.Printf("rk-xferd %s started (proto=%s sim=%v root=%s workdir=%s ctrl=%s data=%s)",
		protocol.AgentVersion, protocol.ProtoVersion, s.cfg.Sim,
		s.sandbox.Root(), s.sandbox.Workdir(), ctrlLn.Addr(), dataLn.Addr())

	var wg sync.WaitGroup
	wg.Add(5)

	go func() {
		defer wg.Done()
		s.acceptControl(ctx)
	}()
	go func() {
		defer wg.Done()
		s.acceptData(ctx)
	}()
	go func() {
		defer wg.Done()
		s.serveDiscovery(ctx)
	}()
	go func() {
		defer wg.Done()
		s.telemetryLoop(ctx)
	}()
	go func() {
		defer wg.Done()
		s.taskExpiryLoop(ctx)
	}()

	<-ctx.Done()
	_ = ctrlLn.Close()
	_ = dataLn.Close()
	s.runner.ForceShutdown()

	s.clientsMu.Lock()
	for c := range s.clients {
		c.close()
	}
	s.clients = make(map[*clientConn]struct{})
	s.clientsMu.Unlock()

	wg.Wait()
	return nil
}

// CtrlAddr returns bound control listener address (useful for ephemeral port tests).
func (s *Server) CtrlAddr() string {
	if s.ctrlLn == nil {
		return ""
	}
	return s.ctrlLn.Addr().String()
}

// DataAddr returns bound data listener address.
func (s *Server) DataAddr() string {
	if s.dataLn == nil {
		return ""
	}
	return s.dataLn.Addr().String()
}

func (s *Server) addClient(c *clientConn) {
	s.clientsMu.Lock()
	s.clients[c] = struct{}{}
	s.clientsMu.Unlock()
}

func (s *Server) removeClient(c *clientConn) {
	s.clientsMu.Lock()
	delete(s.clients, c)
	remaining := len(s.clients)
	s.clientsMu.Unlock()
	c.close()
	if remaining == 0 {
		s.runner.CleanupOnDisconnect()
	}
}

func (s *Server) broadcastEvent(name string, payload any) {
	evt := protocol.NewEvent(name, payload)
	s.clientsMu.RLock()
	targets := make([]*clientConn, 0, len(s.clients))
	for c := range s.clients {
		if c.authed {
			targets = append(targets, c)
		}
	}
	s.clientsMu.RUnlock()

	for _, c := range targets {
		_ = c.sendJSON(evt)
	}
}

func (s *Server) telemetryLoop(ctx context.Context) {
	ticker := time.NewTicker(time.Duration(s.cfg.TelemetryMs) * time.Millisecond)
	defer ticker.Stop()
	for {
		select {
		case <-ctx.Done():
			return
		case <-ticker.C:
			s.clientsMu.RLock()
			hasClient := false
			for c := range s.clients {
				if c.authed {
					hasClient = true
					break
				}
			}
			s.clientsMu.RUnlock()
			if !hasClient {
				continue
			}
			snap := s.collectTelemetry()
			s.broadcastEvent("telemetry", snap)
		}
	}
}

func (s *Server) collectTelemetry() sysinfo.Snapshot {
	workdirOS, err := s.sandbox.Resolve(s.sandbox.Workdir())
	if err != nil {
		workdirOS = s.sandbox.Root()
	}
	return sysinfo.Collect(workdirOS, s.sandbox.Root(), s.cfg.Sim)
}

func (s *Server) taskExpiryLoop(ctx context.Context) {
	ticker := time.NewTicker(30 * time.Second)
	defer ticker.Stop()
	for {
		select {
		case <-ctx.Done():
			return
		case <-ticker.C:
			now := time.Now()
			s.tasksMu.Lock()
			for id, t := range s.tasks {
				if !t.bound.Load() && now.Sub(t.createdAt) > 2*time.Minute {
					delete(s.tasks, id)
				}
			}
			s.tasksMu.Unlock()
		}
	}
}

func (s *Server) registerTask(t *transferTask) string {
	id := fmt.Sprintf("tx-%d-%d", time.Now().UnixNano(), s.taskSeq.Add(1))
	t.id = id
	t.createdAt = time.Now()
	s.tasksMu.Lock()
	s.tasks[id] = t
	s.tasksMu.Unlock()
	return id
}

func (s *Server) takeTask(id string) (*transferTask, bool) {
	s.tasksMu.Lock()
	defer s.tasksMu.Unlock()
	t, ok := s.tasks[id]
	if !ok {
		return nil, false
	}
	if !t.bound.CompareAndSwap(false, true) {
		return nil, false
	}
	delete(s.tasks, id)
	return t, true
}

func mapFSError(err error) (code, msg string) {
	if err == nil {
		return protocol.CodeOK, ""
	}
	switch {
	case errors.Is(err, fsops.ErrPathForbidden):
		return protocol.CodePathForbidden, err.Error()
	case errors.Is(err, os.ErrNotExist):
		return protocol.CodeNotFound, "文件或目录不存在"
	case errors.Is(err, os.ErrPermission):
		return protocol.CodePermission, "权限不足，无法访问目标路径"
	case errors.Is(err, syscall.ENOSPC):
		return protocol.CodeDiskFull, "目标分区磁盘空间已满"
	default:
		low := strings.ToLower(err.Error())
		if strings.Contains(low, "no space") || strings.Contains(low, "disk full") {
			return protocol.CodeDiskFull, "目标分区磁盘空间已满"
		}
		if strings.Contains(low, "permission") || strings.Contains(low, "access is denied") {
			return protocol.CodePermission, "权限不足: " + err.Error()
		}
		return protocol.CodeInternal, err.Error()
	}
}

func reportedArch(sim bool) string {
	if sim {
		return "aarch64"
	}
	switch runtime.GOARCH {
	case "arm64":
		return "aarch64"
	case "amd64":
		return "x86_64"
	case "386":
		return "i386"
	case "arm":
		return "arm"
	default:
		return runtime.GOARCH
	}
}
