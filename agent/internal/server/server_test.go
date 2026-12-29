package server

import (
	"bufio"
	"context"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"io"
	"net"
	"os"
	"path/filepath"
	"testing"
	"time"

	"rk-xferd/internal/protocol"
)

type testClient struct {
	conn net.Conn
	br   *bufio.Reader
	id   uint64
}

func dialTestServer(t *testing.T, sim bool, token string) (*Server, *testClient, string, func()) {
	t.Helper()
	root := t.TempDir()
	_ = os.MkdirAll(filepath.Join(root, "userdata"), 0o755)
	_ = os.MkdirAll(filepath.Join(root, "tmp"), 0o755)

	srv, err := New(Config{
		CtrlAddr:    "127.0.0.1:0",
		DataAddr:    "127.0.0.1:0",
		Root:        root,
		Workdir:     "/userdata",
		Sim:         sim,
		Token:       token,
		TelemetryMs: 500,
	})
	if err != nil {
		t.Fatal(err)
	}

	ctx, cancel := context.WithCancel(context.Background())
	done := make(chan struct{})
	go func() {
		defer close(done)
		_ = srv.Start(ctx)
	}()

	// Wait briefly until listeners bind.
	for i := 0; i < 50 && srv.CtrlAddr() == ""; i++ {
		time.Sleep(10 * time.Millisecond)
	}
	conn, err := net.Dial("tcp", srv.CtrlAddr())
	if err != nil {
		cancel()
		t.Fatal(err)
	}
	tc := &testClient{conn: conn, br: bufio.NewReader(conn)}
	cleanup := func() {
		_ = conn.Close()
		cancel()
		<-done
	}
	return srv, tc, root, cleanup
}

func (c *testClient) call(t *testing.T, cmd string, payload any) map[string]any {
	t.Helper()
	c.id++
	var raw json.RawMessage
	if payload != nil {
		b, _ := json.Marshal(payload)
		raw = b
	}
	req := protocol.Request{ID: c.id, Type: "req", Cmd: cmd, Payload: raw}
	b, _ := json.Marshal(req)
	b = append(b, '\n')
	if _, err := c.conn.Write(b); err != nil {
		t.Fatal(err)
	}
	for {
		_ = c.conn.SetReadDeadline(time.Now().Add(5 * time.Second))
		line, err := c.br.ReadBytes('\n')
		if err != nil {
			t.Fatal(err)
		}
		var env map[string]any
		if err := json.Unmarshal(line, &env); err != nil {
			t.Fatal(err)
		}
		if env["type"] == "evt" {
			continue
		}
		return env
	}
}

func TestEndToEndACChecks(t *testing.T) {
	srv, tc, root, cleanup := dialTestServer(t, true, "secret")
	defer cleanup()

	// Auth failure before handshake
	unauth := tc.call(t, "list", map[string]any{"path": "/"})
	if unauth["code"] != protocol.CodeAuth {
		t.Fatalf("expected ERR_AUTH, got %v", unauth)
	}

	// Wrong token
	bad := tc.call(t, "handshake", map[string]any{"client_ver": "0.1", "token": "wrong"})
	if bad["code"] != protocol.CodeAuth {
		t.Fatalf("expected ERR_AUTH on wrong token, got %v", bad)
	}

	// AC-01 handshake + sim + telemetry
	hs := tc.call(t, "handshake", map[string]any{"client_ver": "0.1", "token": "secret"})
	if hs["ok"] != true {
		t.Fatalf("handshake failed: %v", hs)
	}
	hsPayload := hs["payload"].(map[string]any)
	if hsPayload["sim"] != true || hsPayload["arch"] != "aarch64" {
		t.Fatalf("unexpected handshake payload: %v", hsPayload)
	}

	// AC-09 path traversal
	trav := tc.call(t, "list", map[string]any{"path": "/userdata/../../etc"})
	if trav["code"] != protocol.CodePathForbidden {
		t.Fatalf("expected ERR_PATH_FORBIDDEN, got %v", trav)
	}

	// AC-02 upload + resume + AC-03 corrupt protection
	origContent := []byte("ORIGINAL_CONTENT_DO_NOT_OVERWRITE")
	origPath := filepath.Join(root, "userdata", "demo.bin")
	if err := os.WriteFile(origPath, origContent, 0o644); err != nil {
		t.Fatal(err)
	}

	data := make([]byte, 300*1024)
	for i := range data {
		data[i] = byte((i*31 + 7) % 256)
	}
	sum := sha256.Sum256(data)
	wantHash := hex.EncodeToString(sum[:])

	// First upload: send partial (100 KB) then close abruptly.
	u1 := tc.call(t, "upload_init", map[string]any{
		"remote_path": "/userdata/demo.bin",
		"size":        len(data),
		"mtime":       1700001234,
		"algo":        "sha256",
		"overwrite":   false,
	})
	if u1["ok"] != true {
		t.Fatalf("upload_init failed: %v", u1)
	}
	p1 := u1["payload"].(map[string]any)
	task1 := p1["task_id"].(string)
	dconn1, err := net.Dial("tcp", srv.DataAddr())
	if err != nil {
		t.Fatal(err)
	}
	_ = protocol.WriteFrame(dconn1, protocol.FrameBind, 0, 1, []byte(task1))
	_ = protocol.WriteFrame(dconn1, protocol.FrameData, 0, 2, data[:100*1024])
	_ = dconn1.Close()
	time.Sleep(150 * time.Millisecond)

	// Resume upload with tampered hash -> AC-03 must fail & protect original file.
	u2 := tc.call(t, "upload_init", map[string]any{
		"remote_path": "/userdata/demo.bin",
		"size":        len(data),
		"mtime":       1700001234,
		"algo":        "sha256",
		"overwrite":   false,
	})
	p2 := u2["payload"].(map[string]any)
	off2 := int(p2["offset"].(float64))
	if off2 != 100*1024 {
		t.Fatalf("expected resume offset %d, got %d", 100*1024, off2)
	}
	task2 := p2["task_id"].(string)
	dconn2, err := net.Dial("tcp", srv.DataAddr())
	if err != nil {
		t.Fatal(err)
	}
	_ = protocol.WriteFrame(dconn2, protocol.FrameBind, 0, 1, []byte(task2))
	_ = protocol.WriteFrame(dconn2, protocol.FrameData, 0, 2, data[off2:])
	badEnd, _ := json.Marshal(map[string]any{"hash": "deadbeef", "algo": "sha256"})
	_ = protocol.WriteFrame(dconn2, protocol.FrameEnd, 0, 3, badEnd)
	resp2, err := protocol.ReadFrame(dconn2)
	_ = dconn2.Close()
	if err != nil || resp2.Type != protocol.FrameCancel {
		t.Fatalf("expected FrameCancel on bad hash, got type=%v err=%v", resp2.Type, err)
	}
	// Original file MUST be untouched!
	gotOrig, _ := os.ReadFile(origPath)
	if string(gotOrig) != string(origContent) {
		t.Fatalf("original file was corrupted after hash mismatch!")
	}

	// Upload cleanly with overwrite=true and valid hash.
	u3 := tc.call(t, "upload_init", map[string]any{
		"remote_path": "/userdata/demo.bin",
		"size":        len(data),
		"mtime":       1700001234,
		"algo":        "sha256",
		"overwrite":   true,
	})
	task3 := u3["payload"].(map[string]any)["task_id"].(string)
	dconn3, err := net.Dial("tcp", srv.DataAddr())
	if err != nil {
		t.Fatal(err)
	}
	_ = protocol.WriteFrame(dconn3, protocol.FrameBind, 0, 1, []byte(task3))
	_ = protocol.WriteFrame(dconn3, protocol.FrameData, 0, 2, data)
	goodEnd, _ := json.Marshal(map[string]any{"hash": wantHash, "algo": "sha256"})
	_ = protocol.WriteFrame(dconn3, protocol.FrameEnd, 0, 3, goodEnd)
	resp3, err := protocol.ReadFrame(dconn3)
	_ = dconn3.Close()
	if err != nil || resp3.Type != protocol.FrameAck {
		t.Fatalf("expected FrameAck on valid upload, got %v err=%v", resp3.Type, err)
	}
	if _, err := os.Stat(origPath + ".rkpart"); !os.IsNotExist(err) {
		t.Fatalf("expected .rkpart to be cleaned up")
	}

	// Download + AC-04 verify_hash
	dl := tc.call(t, "download_init", map[string]any{
		"remote_path": "/userdata/demo.bin",
		"offset":      0,
		"algo":        "sha256",
	})
	dlTask := dl["payload"].(map[string]any)["task_id"].(string)
	dconn4, err := net.Dial("tcp", srv.DataAddr())
	if err != nil {
		t.Fatal(err)
	}
	_ = protocol.WriteFrame(dconn4, protocol.FrameBind, 0, 1, []byte(dlTask))
	h := sha256.New()
	gotEnd := false
	for {
		fr, err := protocol.ReadFrame(dconn4)
		if err == io.EOF {
			break
		}
		if err != nil {
			t.Fatal(err)
		}
		if fr.Type == protocol.FrameData {
			h.Write(fr.Payload)
		} else if fr.Type == protocol.FrameEnd {
			gotEnd = true
			break
		}
	}
	_ = dconn4.Close()
	if !gotEnd || hex.EncodeToString(h.Sum(nil)) != wantHash {
		t.Fatalf("download hash mismatch or missing FrameEnd")
	}
	vh := tc.call(t, "verify_hash", map[string]any{"path": "/userdata/demo.bin", "algo": "sha256"})
	if vh["payload"].(map[string]any)["hash"] != wantHash {
		t.Fatalf("verify_hash mismatch: %v", vh)
	}

	// AC-07 protected PID refusal
	selfKill := tc.call(t, "proc_kill", map[string]any{"pid": os.Getpid(), "force": true})
	if selfKill["code"] != protocol.CodeProcProtected {
		t.Fatalf("expected ERR_PROC_PROTECTED for self pid, got %v", selfKill)
	}
	initKill := tc.call(t, "proc_kill", map[string]any{"pid": 1, "force": true})
	if initKill["code"] != protocol.CodeProcProtected {
		t.Fatalf("expected ERR_PROC_PROTECTED for pid 1, got %v", initKill)
	}

	// AC-08 kmod sim load -> list -> unload
	koPath := filepath.Join(root, "userdata", "rk_test_led.ko")
	_ = os.WriteFile(koPath, []byte("FAKE_KO_FOR_SIM"), 0o644)
	kl := tc.call(t, "kmod_load", map[string]any{"path": "/userdata/rk_test_led.ko", "params": []string{"debug=1"}, "dmesg_lines": 20})
	if kl["ok"] != true {
		t.Fatalf("kmod_load failed: %v", kl)
	}
	ku := tc.call(t, "kmod_unload", map[string]any{"name": "rk_test_led", "dmesg_lines": 20})
	if ku["ok"] != true {
		t.Fatalf("kmod_unload failed: %v", ku)
	}
}
