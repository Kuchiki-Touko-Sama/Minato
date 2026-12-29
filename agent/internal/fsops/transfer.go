package fsops

import (
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"
	"time"
)

// PartMeta is persisted alongside {filename}.rkpart as {filename}.rkmeta.
type PartMeta struct {
	TotalSize int64  `json:"total_size"`
	Mtime     int64  `json:"mtime"`
	Algo      string `json:"algo"`
	Offset    int64  `json:"offset"`
	UpdatedAt int64  `json:"updated_at"`
}

// PartPaths returns the .rkpart and .rkmeta paths for a target OS file path.
func PartPaths(targetOS string) (partPath, metaPath string) {
	return targetOS + ".rkpart", targetOS + ".rkmeta"
}

// ReadPartMeta loads metadata from .rkmeta if present.
func ReadPartMeta(metaPath string) (PartMeta, error) {
	var meta PartMeta
	data, err := os.ReadFile(metaPath)
	if err != nil {
		return meta, err
	}
	if err := json.Unmarshal(data, &meta); err != nil {
		return meta, err
	}
	return meta, nil
}

// WritePartMeta atomically writes .rkmeta next to .rkpart.
func WritePartMeta(metaPath string, meta PartMeta) error {
	meta.UpdatedAt = time.Now().Unix()
	data, err := json.Marshal(meta)
	if err != nil {
		return err
	}
	tmp := metaPath + ".tmp"
	if err := os.WriteFile(tmp, data, 0o644); err != nil {
		return err
	}
	return os.Rename(tmp, metaPath)
}

// PrepareUpload decides the resume offset and prepares the .rkpart / .rkmeta files.
// Never modifies the existing final file.
func PrepareUpload(targetOS string, totalSize, mtime int64, algo string, overwrite bool) (partPath, metaPath string, offset int64, err error) {
	if err = os.MkdirAll(filepath.Dir(targetOS), 0o755); err != nil {
		return "", "", 0, err
	}
	partPath, metaPath = PartPaths(targetOS)

	if overwrite {
		_ = os.Remove(partPath)
		_ = os.Remove(metaPath)
	} else {
		partInfo, pErr := os.Stat(partPath)
		meta, mErr := ReadPartMeta(metaPath)
		if pErr == nil && mErr == nil && !partInfo.IsDir() {
			if meta.TotalSize == totalSize && meta.Mtime == mtime && meta.Algo == algo {
				curSize := partInfo.Size()
				if curSize >= 0 && curSize <= totalSize {
					offset = curSize
					return partPath, metaPath, offset, nil
				}
			}
		}
		// Metadata mismatch or orphaned .rkpart: start fresh from 0.
		if pErr == nil {
			_ = os.Remove(partPath)
		}
		if mErr == nil {
			_ = os.Remove(metaPath)
		}
	}

	// Create empty .rkpart and initial .rkmeta.
	f, err := os.OpenFile(partPath, os.O_CREATE|os.O_RDWR|os.O_TRUNC, 0o644)
	if err != nil {
		return "", "", 0, err
	}
	_ = f.Close()
	if err := WritePartMeta(metaPath, PartMeta{
		TotalSize: totalSize,
		Mtime:     mtime,
		Algo:      algo,
		Offset:    0,
	}); err != nil {
		return "", "", 0, fmt.Errorf("写入断点元数据失败: %w", err)
	}
	return partPath, metaPath, 0, nil
}

// FinalizeUpload atomically promotes .rkpart -> targetOS and cleans up .rkmeta.
func FinalizeUpload(partPath, metaPath, targetOS string, ensureExec bool) error {
	if err := os.Rename(partPath, targetOS); err != nil {
		return err
	}
	_ = os.Remove(metaPath)
	if ensureExec {
		if info, err := os.Stat(targetOS); err == nil {
			_ = os.Chmod(targetOS, info.Mode().Perm()|0o755)
		}
	}
	return nil
}
