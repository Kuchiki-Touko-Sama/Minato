package fsops

import (
	"crypto/md5"
	"crypto/sha256"
	"encoding/hex"
	"errors"
	"fmt"
	"hash"
	"hash/crc32"
	"io"
	"os"
	"path"
	"path/filepath"
	"sort"
	"strings"
	"time"

	"rk-xferd/internal/elfcheck"
)

// FileItem mirrors the PRD list payload entry.
type FileItem struct {
	Name    string `json:"name"`
	Dir     bool   `json:"dir"`
	Size    int64  `json:"size"`
	Mtime   int64  `json:"mtime"` // Unix seconds
	Mode    string `json:"mode"`  // POSIX e.g. "-rwxr-xr-x"
	ElfArch string `json:"elf_arch,omitempty"`
}

// HashResult holds streaming hash calculation output and throughput metrics.
type HashResult struct {
	Hash      string  `json:"hash"`
	Algo      string  `json:"algo"`
	Size      int64   `json:"size"`
	ElapsedMs int64   `json:"elapsed_ms"`
	RateMBS   float64 `json:"rate_mb_s"`
}

// NormalizeAlgo validates and returns canonical hash algorithm name.
func NormalizeAlgo(algo string) (string, error) {
	switch strings.ToLower(strings.TrimSpace(algo)) {
	case "", "sha256", "sha-256":
		return "sha256", nil
	case "md5":
		return "md5", nil
	case "crc32":
		return "crc32", nil
	default:
		return "", fmt.Errorf("不支持的校验算法: %s", algo)
	}
}

// NewHasher creates a streaming hash.Hash for sha256, md5, or crc32.
func NewHasher(algo string) (hash.Hash, string, error) {
	norm, err := NormalizeAlgo(algo)
	if err != nil {
		return nil, "", err
	}
	switch norm {
	case "sha256":
		return sha256.New(), norm, nil
	case "md5":
		return md5.New(), norm, nil
	case "crc32":
		return crc32.NewIEEE(), norm, nil
	default:
		return sha256.New(), "sha256", nil
	}
}

// SumHex returns lowercase hex digest string from a hash.Hash.
func SumHex(h hash.Hash) string {
	return hex.EncodeToString(h.Sum(nil))
}

// ListDir reads directory entries inside the sandbox.
func (s *Sandbox) ListDir(virtualPath string) (string, []FileItem, error) {
	osPath, err := s.Resolve(virtualPath)
	if err != nil {
		return "", nil, err
	}
	clean := CleanVirtualPath(virtualPath)
	entries, err := os.ReadDir(osPath)
	if err != nil {
		return "", nil, err
	}

	items := make([]FileItem, 0, len(entries))
	sniffBudget := 256
	for _, entry := range entries {
		name := entry.Name()
		full := filepath.Join(osPath, name)
		info, err := entry.Info()
		if err != nil {
			continue
		}
		isDir := entry.IsDir()
		if info.Mode()&os.ModeSymlink != 0 {
			if targetInfo, sErr := os.Stat(full); sErr == nil {
				isDir = targetInfo.IsDir()
				info = targetInfo
			}
		}
		item := FileItem{
			Name:  name,
			Dir:   isDir,
			Size:  info.Size(),
			Mtime: info.ModTime().Unix(),
			Mode:  info.Mode().String(),
		}
		if isDir {
			item.Size = 0
		} else if sniffBudget > 0 && shouldSniffELF(name, info.Mode()) && info.Size() >= 20 {
			sniffBudget--
			if res, rErr := elfcheck.InspectFile(full); rErr == nil && res.IsELF {
				item.ElfArch = res.MachineName
			}
		}
		items = append(items, item)
	}

	sort.Slice(items, func(i, j int) bool {
		if items[i].Dir != items[j].Dir {
			return items[i].Dir
		}
		return strings.ToLower(items[i].Name) < strings.ToLower(items[j].Name)
	})
	return clean, items, nil
}

func shouldSniffELF(name string, mode os.FileMode) bool {
	if mode&0o111 != 0 {
		return true
	}
	ext := strings.ToLower(path.Ext(name))
	switch ext {
	case ".txt", ".md", ".log", ".json", ".yaml", ".yml", ".xml", ".csv",
		".c", ".h", ".cpp", ".hpp", ".go", ".py", ".sh", ".dart", ".js",
		".png", ".jpg", ".jpeg", ".gif", ".svg", ".pdf", ".zip", ".tar",
		".gz", ".xz", ".rkpart", ".rkmeta", ".ini", ".conf":
		return false
	default:
		return true
	}
}

// Mkdir creates a directory (with parents).
func (s *Sandbox) Mkdir(virtualPath string) error {
	osPath, err := s.Resolve(virtualPath)
	if err != nil {
		return err
	}
	return os.MkdirAll(osPath, 0o755)
}

// Rename renames a file or directory inside the sandbox.
func (s *Sandbox) Rename(oldVirtual, newVirtual string) error {
	oldOS, err := s.Resolve(oldVirtual)
	if err != nil {
		return err
	}
	newOS, err := s.Resolve(newVirtual)
	if err != nil {
		return err
	}
	return os.Rename(oldOS, newOS)
}

// Delete removes a file or directory (optionally recursive). Refuses deleting sandbox root "/".
func (s *Sandbox) Delete(virtualPath string, recursive bool) error {
	osPath, err := s.Resolve(virtualPath)
	if err != nil {
		return err
	}
	clean := CleanVirtualPath(virtualPath)
	if clean == "/" {
		return ErrPathForbidden
	}
	if !recursive {
		return os.Remove(osPath)
	}
	return os.RemoveAll(osPath)
}

// ChmodExec sets executable permission bits on a file when explicitly requested.
func (s *Sandbox) ChmodExec(virtualPath string) error {
	osPath, err := s.Resolve(virtualPath)
	if err != nil {
		return err
	}
	info, err := os.Stat(osPath)
	if err != nil {
		return err
	}
	if info.IsDir() {
		return errors.New("不能对目录设置可执行位")
	}
	newMode := info.Mode().Perm() | 0o755
	return os.Chmod(osPath, newMode)
}

// InspectELF runs ELF header check on a remote file inside the sandbox.
func (s *Sandbox) InspectELF(virtualPath string) (elfcheck.Result, error) {
	osPath, err := s.Resolve(virtualPath)
	if err != nil {
		return elfcheck.Result{}, err
	}
	return elfcheck.InspectFile(osPath)
}

// VerifyFileHash streams a file through the requested hash algorithm.
func (s *Sandbox) VerifyFileHash(virtualPath, algo string) (HashResult, error) {
	osPath, err := s.Resolve(virtualPath)
	if err != nil {
		return HashResult{}, err
	}
	return ComputeFileHash(osPath, algo)
}

// ComputeFileHash computes a streaming hash of an OS path with throughput metrics.
func ComputeFileHash(osPath, algo string) (HashResult, error) {
	h, norm, err := NewHasher(algo)
	if err != nil {
		return HashResult{}, err
	}
	f, err := os.Open(osPath)
	if err != nil {
		return HashResult{}, err
	}
	defer f.Close()

	start := time.Now()
	buf := make([]byte, 256*1024)
	n, err := io.CopyBuffer(h, f, buf)
	if err != nil {
		return HashResult{}, err
	}
	elapsed := time.Since(start)
	elapsedMs := elapsed.Milliseconds()
	secs := elapsed.Seconds()
	if secs <= 0 {
		secs = 0.0001
	}
	rate := (float64(n) / (1024 * 1024)) / secs
	return HashResult{
		Hash:      SumHex(h),
		Algo:      norm,
		Size:      n,
		ElapsedMs: elapsedMs,
		RateMBS:   rate,
	}, nil
}
