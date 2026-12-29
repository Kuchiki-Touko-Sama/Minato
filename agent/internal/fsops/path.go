package fsops

import (
	"errors"
	"os"
	"path"
	"path/filepath"
	"strings"
)

var ErrPathForbidden = errors.New("路径越界，已阻止访问根目录边界之外的位置")

// Sandbox enforces POSIX virtual path normalization and --root boundary checks.
type Sandbox struct {
	rootOS     string // cleaned absolute OS path
	rootEval   string // symlink-resolved absolute OS path (for escape checks)
	isFullRoot bool   // true only when --root is literal "/" on POSIX
	workdir    string // virtual POSIX workdir (e.g. "/userdata" or "/")
}

// NewSandbox initializes a path sandbox anchored at root.
func NewSandbox(root, workdir string) (*Sandbox, error) {
	if root == "" {
		root = "/"
	}
	isFullRoot := root == "/" && filepath.Separator == '/'
	if !isFullRoot {
		abs, err := filepath.Abs(root)
		if err != nil {
			return nil, err
		}
		if err := os.MkdirAll(abs, 0o755); err != nil {
			return nil, err
		}
		eval, err := filepath.EvalSymlinks(abs)
		if err != nil {
			eval = abs
		}
		root = abs
		s := &Sandbox{
			rootOS:     filepath.Clean(root),
			rootEval:   filepath.Clean(eval),
			isFullRoot: false,
		}
		s.workdir = s.resolveInitialWorkdir(workdir)
		return s, nil
	}

	s := &Sandbox{
		rootOS:     "/",
		rootEval:   "/",
		isFullRoot: true,
	}
	s.workdir = s.resolveInitialWorkdir(workdir)
	return s, nil
}

func (s *Sandbox) resolveInitialWorkdir(preferred string) string {
	if preferred == "" {
		preferred = "/userdata"
	}
	clean := CleanVirtualPath(preferred)
	osPath, err := s.Resolve(clean)
	if err == nil {
		if info, statErr := os.Stat(osPath); statErr == nil && info.IsDir() {
			return clean
		}
	}
	return "/"
}

// Root returns the configured OS root path.
func (s *Sandbox) Root() string {
	return s.rootOS
}

// Workdir returns the initial virtual POSIX workdir.
func (s *Sandbox) Workdir() string {
	return s.workdir
}

// CleanVirtualPath normalizes a remote path strictly with POSIX "/" rules.
// Rejects Windows backslashes by normalizing or flagging them cleanly?
// PRD FR-02: 远端路径拼接统一使用 POSIX 规则（/），禁止误用 Windows 反斜杠 \
func CleanVirtualPath(p string) string {
	if strings.TrimSpace(p) == "" {
		return "/"
	}
	if !strings.HasPrefix(p, "/") {
		p = "/" + p
	}
	cleaned := path.Clean(p)
	if cleaned == "." || cleaned == "" {
		return "/"
	}
	return cleaned
}

// HasBackslash checks for accidental Windows backslash usage in remote paths.
func HasBackslash(p string) bool {
	return strings.Contains(p, `\`)
}

// ContainsTraversal detects explicit ".." path segments before cleaning so callers
// trying to escape root are visibly rejected with ERR_PATH_FORBIDDEN.
func ContainsTraversal(raw string) bool {
	parts := strings.Split(raw, "/")
	depth := 0
	for _, seg := range parts {
		switch seg {
		case "", ".":
		case "..":
			depth--
			if depth < 0 {
				return true
			}
		default:
			depth++
		}
	}
	return false
}

// Resolve converts a virtual POSIX remote path to a safe OS path inside --root.
// Performs lexical boundary checks and symlink escape detection when --root != "/".
func (s *Sandbox) Resolve(raw string) (string, error) {
	if HasBackslash(raw) {
		return "", ErrPathForbidden
	}
	if !s.isFullRoot && ContainsTraversal(raw) {
		return "", ErrPathForbidden
	}
	clean := CleanVirtualPath(raw)

	if s.isFullRoot {
		return clean, nil
	}

	rel := strings.TrimPrefix(clean, "/")
	target := filepath.Join(s.rootOS, filepath.FromSlash(rel))
	target = filepath.Clean(target)

	if !isWithin(s.rootOS, target) {
		return "", ErrPathForbidden
	}

	// Symlink escape detection: walk up until an existing path component is found.
	cur := target
	for {
		eval, err := filepath.EvalSymlinks(cur)
		if err == nil {
			if !isWithin(s.rootEval, eval) {
				return "", ErrPathForbidden
			}
			break
		}
		if os.IsNotExist(err) {
			parent := filepath.Dir(cur)
			if parent == cur {
				break
			}
			cur = parent
			continue
		}
		// Other errors (e.g. permission denied on intermediate dir) still obey lexical check.
		break
	}
	return target, nil
}

// VirtualFromOS converts an OS path inside the sandbox back to virtual POSIX form.
func (s *Sandbox) VirtualFromOS(osPath string) (string, error) {
	clean := filepath.Clean(osPath)
	if s.isFullRoot {
		return CleanVirtualPath(clean), nil
	}
	rel, err := filepath.Rel(s.rootEval, clean)
	if err != nil || strings.HasPrefix(rel, "..") {
		rel2, err2 := filepath.Rel(s.rootOS, clean)
		if err2 != nil || strings.HasPrefix(rel2, "..") {
			return "", ErrPathForbidden
		}
		rel = rel2
	}
	if rel == "." {
		return "/", nil
	}
	return CleanVirtualPath("/" + filepath.ToSlash(rel)), nil
}

func isWithin(base, target string) bool {
	base = filepath.Clean(base)
	target = filepath.Clean(target)
	rel, err := filepath.Rel(base, target)
	if err != nil {
		return false
	}
	if rel == "." {
		return true
	}
	if rel == ".." || strings.HasPrefix(rel, ".."+string(filepath.Separator)) {
		return false
	}
	return true
}
