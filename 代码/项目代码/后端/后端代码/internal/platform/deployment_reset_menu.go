// Created by Jobs on 2026年11月29日，星期日.
package platform

import (
	"context"
	"crypto/sha256"
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"runtime"
	"slices"
	"strings"
	"time"
)

type resetMenu func(ctx context.Context, title string, rows ...string) (string, error)

var errResetMenuBack = errors.New("返回上一层")

func newResetMenu(ctx context.Context, root, pathBase string) (resetMenu, error) {
	binary, err := findResetFzf(ctx, root, pathBase)
	if err != nil {
		return nil, err
	}
	return func(ctx context.Context, title string, rows ...string) (string, error) {
		args := []string{"--height=45%", "--layout=reverse", "--border", "--disabled", "--no-multi", "--no-sort", "--prompt=" + title + " > "}
		header := "↑/↓ 选择 · 回车确认 · Esc 取消"
		child := slices.Contains(rows, resetMenuBack)
		bindings := "up:up,down:down,tab:down,btab:up"
		if child {
			header += " · ← 返回上一层"
			args = append(args, "--expect=left")
		} else {
			bindings += ",left:abort"
		}
		cmd := resetFzfCommand(ctx, binary, append(args, "--bind="+bindings, "--header="+header)...)
		cmd.Stdin = strings.NewReader(strings.Join(rows, "\n") + "\n")
		cmd.Stderr = os.Stderr
		output, err := cmd.Output()
		if err != nil {
			var exited *exec.ExitError
			if ctx.Err() != nil || (errors.As(err, &exited) && (exited.ExitCode() == 1 || exited.ExitCode() == 130)) {
				return "", ErrDatabaseResetCanceled
			}
			return "", fmt.Errorf("fzf 选择失败，已停止归零：%w", err)
		}
		if ctx.Err() != nil {
			return "", ErrDatabaseResetCanceled
		}
		row := strings.TrimSuffix(strings.ReplaceAll(string(output), "\r\n", "\n"), "\n")
		if child {
			key, selected, _ := strings.Cut(row, "\n")
			switch key {
			case "left":
				return resetMenuBack, nil
			case "":
				row = selected
			default:
				return "", errors.New("fzf 返回无效按键，已停止归零")
			}
		}
		if row == "" {
			return "", ErrDatabaseResetCanceled
		}
		if !slices.Contains(rows, row) {
			return "", errors.New("fzf 返回无效选择，已停止归零")
		}
		return row, nil
	}, nil
}

func resetFzfCommand(ctx context.Context, binary string, args ...string) *exec.Cmd {
	cmd := exec.CommandContext(ctx, binary, args...)
	cmd.Env = append(cmd.Environ(), "FZF_DEFAULT_COMMAND=", "FZF_DEFAULT_OPTS=", "FZF_DEFAULT_OPTS_FILE=")
	return cmd
}

func findResetFzf(ctx context.Context, root, pathBase string) (string, error) {
	healthy := func(path string) bool {
		probeCtx, cancel := context.WithTimeout(ctx, 4*time.Second)
		defer cancel()
		if err := resetFzfCommand(probeCtx, path, "--version").Run(); err != nil {
			return false
		}
		probe := resetFzfCommand(probeCtx, path, "--disabled", "--expect=left", "--bind=up:up,down:down", "--filter=reset-probe")
		probe.Stdin = strings.NewReader("reset-probe\n")
		output, err := probe.Output()
		return err == nil && strings.TrimSpace(string(output)) == "reset-probe"
	}
	if explicit := os.Getenv("FZF_BIN"); explicit != "" {
		if !filepath.IsAbs(explicit) && (strings.ContainsRune(explicit, '/') || runtime.GOOS == "windows" && strings.ContainsRune(explicit, '\\')) {
			explicit = filepath.Join(pathBase, explicit)
		}
		if candidate, err := exec.LookPath(explicit); err == nil && healthy(candidate) {
			return candidate, nil
		}
		return "", errors.New("FZF_BIN 指定的 fzf 不可用，请检查路径与版本后重试")
	}
	if candidate, err := exec.LookPath("fzf"); err == nil && healthy(candidate) {
		return candidate, nil
	}
	if candidate := verifiedResetFzfCache(root, healthy); candidate != "" {
		return candidate, nil
	}
	if ctx.Err() != nil {
		return "", ErrDatabaseResetCanceled
	}
	return "", errors.New("未找到可用的 fzf，请在当前系统安装后加入 PATH，或用 FZF_BIN 指定可执行文件")
}

// 校验本项目部署封存的原点摘要后，复用项目外的选择器。
func verifiedResetFzfCache(root string, healthy func(string) bool) string {
	cacheBase, err := os.UserCacheDir()
	if err != nil || !filepath.IsAbs(cacheBase) {
		return ""
	}
	cache := filepath.Join(cacheBase, "AcademicServices", "deployment", fmt.Sprintf("project-%x", sha256.Sum256([]byte(root))))
	cachePath, err := filepath.EvalSymlinks(cache)
	if err != nil || !sameResetToolPath(cachePath, cache) {
		return ""
	}

	var entries []struct{ Path, Hash string }
	program := "fzf"
	if runtime.GOOS == "windows" {
		program += ".exe"
		pointer, err := readResetFile(root, ".deployment-state", "windows", "dependency-cache-root.txt")
		if err != nil || !sameResetToolPath(strings.TrimSpace(string(pointer)), cache) {
			return ""
		}
		document, err := readResetFile(cache, ".deployment-state", "windows", "receipt.json")
		var receipt struct {
			Schema int
			Root   string
			After  []struct{ Path, Hash string }
		}
		if err != nil || json.Unmarshal(document, &receipt) != nil || receipt.Schema != 1 || !sameResetToolPath(receipt.Root, cache) {
			return ""
		}
		entries = receipt.After
	} else {
		pointer, err := readResetFile(root, ".deployment-state", "posix", "cache-origin", "root")
		if err != nil || strings.TrimSuffix(string(pointer), "\n") != cache {
			return ""
		}
		manifest, err := readResetFile(root, ".deployment-state", "posix", "cache-origin", "after.tsv")
		if err != nil {
			return ""
		}
		for _, line := range strings.Split(string(manifest), "\n") {
			fields := strings.Split(line, "\t")
			if len(fields) == 4 && fields[0] == "F" {
				entries = append(entries, struct{ Path, Hash string }{Path: fields[3], Hash: fields[1]})
			}
		}
	}
	native := runtime.GOOS + "-" + runtime.GOARCH
	for _, entry := range entries {
		parts := strings.Split(entry.Path, "/")
		if len(parts) != 5 || parts[0] != ".tools" || parts[1] != "fzf" || parts[2] != native ||
			parts[3] == "." || parts[3] == ".." || parts[3] == "" || strings.ContainsAny(parts[3], "\\:") || parts[4] != program {
			continue
		}
		content, err := readResetFile(cache, parts...)
		if err != nil || !strings.EqualFold(fmt.Sprintf("%x", sha256.Sum256(content)), entry.Hash) {
			continue
		}
		candidate := filepath.Join(cache, filepath.FromSlash(entry.Path))
		if healthy(candidate) {
			return candidate
		}
	}
	return ""
}

func sameResetToolPath(left, right string) bool {
	if runtime.GOOS == "windows" {
		return strings.EqualFold(left, right)
	}
	return left == right
}
