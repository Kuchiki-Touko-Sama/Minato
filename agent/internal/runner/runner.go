package runner

import (
	"bufio"
	"errors"
	"fmt"
	"io"
	"os/exec"
	"strings"
	"sync"
	"sync/atomic"
	"time"
)

const (
	maxLineBytes      = 4096
	flushInterval     = 75 * time.Millisecond
	maxBatchLines     = 64
	maxBatchBytes     = 24 * 1024
	maxLinesPerWindow = 128
)

var (
	ErrBusy       = errors.New("已有托管实验程序正在运行，请先停止旧任务")
	ErrNotRunning = errors.New("当前没有匹配且正在运行的托管程序")
)

// OutputPayload matches PRD run_output event.
type OutputPayload struct {
	RunID  string   `json:"run_id"`
	Stream string   `json:"stream"` // "stdout" | "stderr"
	Lines  []string `json:"lines"`
}

// ExitPayload matches PRD run_exit event.
type ExitPayload struct {
	RunID     string `json:"run_id"`
	PID       int    `json:"pid"`
	ExitCode  int    `json:"exit_code"`
	Signal    string `json:"signal,omitempty"`
	ElapsedMs int64  `json:"elapsed_ms"`
}

// Status reports current managed process state.
type Status struct {
	Running bool   `json:"running"`
	RunID   string `json:"run_id,omitempty"`
	PID     int    `json:"pid,omitempty"`
	Path    string `json:"path,omitempty"`
}

type activeRun struct {
	id        string
	pid       int
	path      string
	keepAlive bool
	startedAt time.Time
	done      chan struct{}
}

// Manager manages at most one focused experiment process at a time (PRD FR-06).
type Manager struct {
	mu      sync.Mutex
	current *activeRun
	seq     atomic.Uint64
	onOut   func(OutputPayload)
	onExit  func(ExitPayload)
}

// NewManager creates a process manager with callbacks for event emission.
func NewManager(onOut func(OutputPayload), onExit func(ExitPayload)) *Manager {
	return &Manager{
		onOut:  onOut,
		onExit: onExit,
	}
}

// CurrentPID returns the running managed process PID or 0 if idle.
func (m *Manager) CurrentPID() int {
	m.mu.Lock()
	defer m.mu.Unlock()
	if m.current == nil {
		return 0
	}
	return m.current.pid
}

// Status returns a snapshot of the managed process state.
func (m *Manager) Status() Status {
	m.mu.Lock()
	defer m.mu.Unlock()
	if m.current == nil {
		return Status{Running: false}
	}
	return Status{
		Running: true,
		RunID:   m.current.id,
		PID:     m.current.pid,
		Path:    m.current.path,
	}
}

// Start launches executable realPath with explicit argument slice (never shell-interpolated).
func (m *Manager) Start(realPath string, args []string, cwd string, keepAlive bool) (runID string, pid int, err error) {
	m.mu.Lock()
	if m.current != nil {
		m.mu.Unlock()
		return "", 0, ErrBusy
	}

	cmd := exec.Command(realPath, args...)
	if cwd != "" {
		cmd.Dir = cwd
	}
	prepareCmd(cmd)

	stdout, err := cmd.StdoutPipe()
	if err != nil {
		m.mu.Unlock()
		return "", 0, err
	}
	stderr, err := cmd.StderrPipe()
	if err != nil {
		_ = stdout.Close()
		m.mu.Unlock()
		return "", 0, err
	}

	if err := cmd.Start(); err != nil {
		_ = stdout.Close()
		_ = stderr.Close()
		m.mu.Unlock()
		return "", 0, err
	}

	runID = fmt.Sprintf("run-%d-%d", time.Now().Unix(), m.seq.Add(1))
	ar := &activeRun{
		id:        runID,
		pid:       cmd.Process.Pid,
		path:      realPath,
		keepAlive: keepAlive,
		startedAt: time.Now(),
		done:      make(chan struct{}),
	}
	m.current = ar
	m.mu.Unlock()

	var wg sync.WaitGroup
	wg.Add(2)
	go func() {
		defer wg.Done()
		m.pumpStream(runID, "stdout", stdout)
	}()
	go func() {
		defer wg.Done()
		m.pumpStream(runID, "stderr", stderr)
	}()

	go func() {
		// Wait for pipe readers before Wait() so final lines are never lost.
		wg.Wait()
		_ = cmd.Wait()
		exitCode, sigName := extractExitStatus(cmd.ProcessState)
		elapsedMs := time.Since(ar.startedAt).Milliseconds()

		m.mu.Lock()
		if m.current == ar {
			m.current = nil
		}
		m.mu.Unlock()
		close(ar.done)

		if m.onExit != nil {
			m.onExit(ExitPayload{
				RunID:     ar.id,
				PID:       ar.pid,
				ExitCode:  exitCode,
				Signal:    sigName,
				ElapsedMs: elapsedMs,
			})
		}
	}()

	return runID, ar.pid, nil
}

// Stop sends SIGTERM (or SIGKILL when force=true) to the managed process group.
// When force=false, waits up to 3 seconds to confirm exit and reports stopped=false on timeout.
func (m *Manager) Stop(runID string, force bool) (stopped bool, err error) {
	m.mu.Lock()
	ar := m.current
	if ar == nil || (runID != "" && ar.id != runID) {
		m.mu.Unlock()
		return false, ErrNotRunning
	}
	pid := ar.pid
	done := ar.done
	m.mu.Unlock()

	if err := signalProcessGroup(pid, force); err != nil {
		// Process might have just exited.
		select {
		case <-done:
			return true, nil
		default:
			return false, err
		}
	}

	waitDur := 3 * time.Second
	if force {
		waitDur = 1500 * time.Millisecond
	}
	select {
	case <-done:
		return true, nil
	case <-time.After(waitDur):
		return false, nil
	}
}

// CleanupOnDisconnect stops the running process unless keepAlive was requested.
func (m *Manager) CleanupOnDisconnect() {
	m.mu.Lock()
	ar := m.current
	if ar == nil || ar.keepAlive {
		m.mu.Unlock()
		return
	}
	pid := ar.pid
	done := ar.done
	m.mu.Unlock()

	_ = signalProcessGroup(pid, false)
	select {
	case <-done:
	case <-time.After(1500 * time.Millisecond):
		_ = signalProcessGroup(pid, true)
	}
}

// ForceShutdown terminates any running managed process on agent exit.
func (m *Manager) ForceShutdown() {
	m.mu.Lock()
	ar := m.current
	m.mu.Unlock()
	if ar == nil {
		return
	}
	_ = signalProcessGroup(ar.pid, true)
	select {
	case <-ar.done:
	case <-time.After(1 * time.Second):
	}
}

func (m *Manager) pumpStream(runID, stream string, r io.Reader) {
	linesCh := make(chan string, 512)
	doneRead := make(chan struct{})
	var dropped atomic.Int64

	go func() {
		defer close(doneRead)
		br := bufio.NewReaderSize(r, 32*1024)
		for {
			line, truncated, err := readBoundedLine(br, maxLineBytes)
			if len(line) > 0 || truncated {
				if truncated {
					line += " ... [已截断]"
				}
				select {
				case linesCh <- line:
				default:
					dropped.Add(1)
				}
			}
			if err != nil {
				return
			}
		}
	}()

	ticker := time.NewTicker(flushInterval)
	defer ticker.Stop()

	batch := make([]string, 0, 32)
	batchBytes := 0
	flush := func() {
		d := dropped.Swap(0)
		if d > 0 {
			batch = append(batch, fmt.Sprintf("[... 高频输出已折叠 %d 行 ...]", d))
		}
		if len(batch) == 0 {
			return
		}
		out := make([]string, len(batch))
		copy(out, batch)
		batch = batch[:0]
		batchBytes = 0
		if m.onOut != nil {
			m.onOut(OutputPayload{
				RunID:  runID,
				Stream: stream,
				Lines:  out,
			})
		}
	}

	windowLines := 0
	for {
		select {
		case line := <-linesCh:
			if windowLines < maxLinesPerWindow {
				batch = append(batch, line)
				batchBytes += len(line)
				windowLines++
				if len(batch) >= maxBatchLines || batchBytes >= maxBatchBytes {
					flush()
				}
			} else {
				dropped.Add(1)
			}
		case <-ticker.C:
			flush()
			windowLines = 0
		case <-doneRead:
			for {
				select {
				case line := <-linesCh:
					if len(batch) < maxBatchLines {
						batch = append(batch, line)
						batchBytes += len(line)
					} else {
						flush()
						batch = append(batch, line)
						batchBytes = len(line)
					}
				default:
					flush()
					return
				}
			}
		}
	}
}

func readBoundedLine(br *bufio.Reader, limit int) (line string, truncated bool, err error) {
	var b strings.Builder
	for {
		frag, isPrefix, rErr := br.ReadLine()
		if len(frag) > 0 {
			remain := limit - b.Len()
			if remain > 0 {
				if len(frag) > remain {
					b.Write(frag[:remain])
					truncated = true
				} else {
					b.Write(frag)
				}
			} else {
				truncated = true
			}
		}
		if rErr != nil {
			return b.String(), truncated, rErr
		}
		if !isPrefix {
			return b.String(), truncated, nil
		}
	}
}
