package fsops

import (
	"os"
	"path/filepath"
	"testing"
)

func TestSandboxBoundary(t *testing.T) {
	root := t.TempDir()
	work := filepath.Join(root, "userdata")
	if err := os.MkdirAll(work, 0o755); err != nil {
		t.Fatal(err)
	}

	sb, err := NewSandbox(root, "/userdata")
	if err != nil {
		t.Fatal(err)
	}
	if sb.Workdir() != "/userdata" {
		t.Fatalf("got workdir %q want /userdata", sb.Workdir())
	}

	if _, err := sb.Resolve("/userdata/a/b"); err != nil {
		t.Fatalf("valid path rejected: %v", err)
	}
	if _, err := sb.Resolve("/userdata/../../etc/passwd"); err == nil {
		t.Fatal("expected traversal path to be rejected")
	}
	if _, err := sb.Resolve("/../escape"); err == nil {
		t.Fatal("expected root escape path to be rejected")
	}
	if _, err := sb.Resolve(`/userdata\win`); err == nil {
		t.Fatal("expected backslash path to be rejected")
	}
}

func TestResumeMetadata(t *testing.T) {
	dir := t.TempDir()
	target := filepath.Join(dir, "sample.bin")
	part, meta, offset, err := PrepareUpload(target, 1024, 1700000000, "sha256", false)
	if err != nil {
		t.Fatal(err)
	}
	if offset != 0 {
		t.Fatalf("expected initial offset 0, got %d", offset)
	}
	if err := os.WriteFile(part, make([]byte, 300), 0o644); err != nil {
		t.Fatal(err)
	}
	if err := WritePartMeta(meta, PartMeta{TotalSize: 1024, Mtime: 1700000000, Algo: "sha256", Offset: 300}); err != nil {
		t.Fatal(err)
	}
	_, _, offset2, err := PrepareUpload(target, 1024, 1700000000, "sha256", false)
	if err != nil {
		t.Fatal(err)
	}
	if offset2 != 300 {
		t.Fatalf("expected resume offset 300, got %d", offset2)
	}
	_, _, offset3, err := PrepareUpload(target, 1024, 1700000001, "sha256", false)
	if err != nil {
		t.Fatal(err)
	}
	if offset3 != 0 {
		t.Fatalf("expected mtime mismatch to reset offset to 0, got %d", offset3)
	}
}
