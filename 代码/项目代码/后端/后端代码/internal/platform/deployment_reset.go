// Created by Jobs on 2026年11月28日，星期六.
package platform

import (
	"bufio"
	"bytes"
	"context"
	"crypto/sha256"
	"encoding/csv"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"os"
	"path/filepath"
	"runtime"
	"strings"
	"time"
)

var ErrDatabaseResetCanceled = errors.New("已取消数据库数据归零")

// ResetDeployedDatabase operates on the data source selected by the deployment.
func ResetDeployedDatabase(ctx context.Context, root, desktop, pathBase string, in io.Reader, out io.Writer) error {
	allowMissingFileState := os.Getenv("ACADEMIC_RESET_ALLOW_MISSING_DATA") == "1"
	return resetDeployedDatabase(ctx, root, desktop, pathBase, in, out, allowMissingFileState, func(ctx context.Context, root string) (resetMenu, error) {
		return newResetMenu(ctx, root, pathBase)
	})
}

func resetDeployedDatabase(ctx context.Context, root, desktop, pathBase string, in io.Reader, out io.Writer, allowMissingFileState bool, menuForRoot func(context.Context, string) (resetMenu, error)) error {
	fmt.Fprintln(out, "学术服务平台｜数据库数据归零（高危）")
	fmt.Fprintln(out, "归零后恢复项目默认数据。在归零菜单用 ↑/↓、回车，按 Esc 或 Ctrl+C 可取消。")
	root, err := filepath.EvalSymlinks(root)
	if err != nil {
		return err
	}
	configPath := filepath.Join(root, ".runtime", "config.env")
	config, err := readResetFile(root, ".runtime", "config.env")
	if err != nil {
		return fmt.Errorf("无法读取当前部署配置 %s：%w", configPath, err)
	}
	databaseURL, err := resetDatabaseURL(config)
	if err != nil {
		return err
	}
	receiptPath := filepath.Join(root, "data", ".postgres-cutover.json")
	receipt, hasReceipt, err := readDeploymentStorageReceipt(receiptPath)
	if err != nil {
		return err
	}
	if databaseURL != "" && (!hasReceipt || !receipt.Committed) {
		return errors.New("PostgreSQL 归零缺少已提交的本机切换凭据。请先核对目标并完成数据库切换")
	}
	if hasReceipt && databaseURL == "" {
		return errors.New("本地记录了 PostgreSQL 切换，请先核对已提交的目标，保留两侧数据")
	}
	verifyDeployment := func() error {
		current, err := readResetFile(root, ".runtime", "config.env")
		if err != nil || !bytes.Equal(current, config) {
			return errors.New("部署配置有变更，已停止归零。请重新运行并核对目标")
		}
		currentReceipt, currentExists, err := readDeploymentStorageReceipt(receiptPath)
		if err != nil || currentExists != hasReceipt || currentReceipt != receipt {
			return errors.New("数据库切换凭据有变更，已停止归零")
		}
		return ctx.Err()
	}
	if desktop == "" {
		home, _ := os.UserHomeDir()
		if home != "" {
			desktop = filepath.Join(home, "Desktop")
		}
	}

	reset := func(target string, postgres bool, run func(func([]byte) error) error) error {
		fmt.Fprintf(out, "实际目标：%s\n", target)
		menu, err := menuForRoot(ctx, root)
		if err != nil {
			return err
		}
		backupDir, err := chooseResetBackup(ctx, menu, bufio.NewReader(in), out, root, desktop, pathBase)
		if err != nil {
			return err
		}
		beforeReset := func(payload []byte) error {
			if err := verifyDeployment(); err != nil {
				return err
			}
			if backupDir != "" {
				location, err := saveResetBackup(backupDir, target, postgres, payload)
				if err != nil {
					return fmt.Errorf("备份失败，已停止归零：%w", err)
				}
				fmt.Fprintf(out, "备份已校验：%s\n", location)
			}
			return verifyDeployment()
		}
		if err := run(beforeReset); err != nil {
			return err
		}
		writeResetStyled(out, "归零完成。重新启动后端即可使用默认数据。", "1;32")
		fmt.Fprintln(out)
		return nil
	}
	if databaseURL != "" {
		return resetPostgresDeployment(ctx, databaseURL, receipt, out, reset)
	}
	if allowMissingFileState {
		if _, err := os.Lstat(filepath.Join(root, "data", "state.json")); errors.Is(err, os.ErrNotExist) {
			fmt.Fprintln(out, "当前工程尚无文件存储业务快照，继续主流程。")
			return nil
		}
	}
	return resetFileDeployment(ctx, root, reset)
}

func resetDatabaseURL(config []byte) (string, error) {
	var databaseURL string
	found := false
	config = bytes.TrimPrefix(config, []byte("\xef\xbb\xbf"))
	for _, line := range strings.Split(string(config), "\n") {
		key, value, _ := strings.Cut(strings.TrimSuffix(line, "\r"), "=")
		if key == "DATABASE_URL" {
			if found {
				return "", errors.New("部署配置包含多个 DATABASE_URL，无法确认实际目标")
			}
			databaseURL = value
			found = true
		}
	}
	if !found {
		return "", errors.New("部署配置缺少 DATABASE_URL，无法确认实际目标")
	}
	return databaseURL, nil
}

const (
	resetWithBackup    = "备份后归零（默认）"
	resetWithoutBackup = "不备份直接归零"
	resetUseDesktop    = "使用系统桌面（默认）"
	resetUseCustomPath = "选择其他已有目录"
	resetRetryConfirm  = "重新输入确认词"
	resetMenuBack      = "返回上一层"
	resetMenuCancel    = "取消本轮"
	resetDangerPrompt  = "不备份将永久清除业务数据。请输入全大写 YES 确认（区分大小写，Ctrl+C 取消）："
)

func writeResetStyled(out io.Writer, text, style string) {
	_, noColor := os.LookupEnv("NO_COLOR")
	term := os.Getenv("TERM")
	if out == os.Stdout && os.Getenv("ACADEMIC_RESET_COLOR") == "1" && !noColor &&
		os.Getenv("PLAIN_OUTPUT") != "1" && os.Getenv("IS_SOURCETREE_RUNTIME") != "1" &&
		term != "dumb" && (term != "" || runtime.GOOS == "windows") {
		if info, err := os.Stdout.Stat(); err == nil && info.Mode()&os.ModeCharDevice != 0 {
			fmt.Fprintf(out, "\x1b[%sm%s\x1b[0m", style, text)
			return
		}
	}
	fmt.Fprint(out, text)
}

func chooseResetBackup(ctx context.Context, menu resetMenu, in *bufio.Reader, out io.Writer, root, desktop, pathBase string) (string, error) {
	for {
		choice, err := menu(ctx, "请选择归零方式", resetWithBackup, resetWithoutBackup, resetMenuCancel)
		if err != nil {
			return "", err
		}
		switch choice {
		case resetWithBackup:
			directory, err := chooseResetBackupDirectory(ctx, menu, in, out, root, desktop, pathBase)
			if errors.Is(err, errResetMenuBack) {
				continue
			}
			return directory, err
		case resetWithoutBackup:
			err := confirmResetWithoutBackup(ctx, menu, in, out)
			if errors.Is(err, errResetMenuBack) {
				continue
			}
			return "", err
		default:
			return "", ErrDatabaseResetCanceled
		}
	}
}

func confirmResetWithoutBackup(ctx context.Context, menu resetMenu, in *bufio.Reader, out io.Writer) error {
	for {
		writeResetStyled(out, resetDangerPrompt, "1;31")
		answer, err := readResetLine(ctx, in)
		if err != nil {
			return err
		}
		if answer == "YES" {
			return nil
		}
		choice, err := menu(ctx, "确认词不匹配", resetMenuCancel, resetRetryConfirm, resetMenuBack)
		if err != nil {
			return err
		}
		switch choice {
		case resetRetryConfirm:
			continue
		case resetMenuBack:
			return errResetMenuBack
		default:
			return ErrDatabaseResetCanceled
		}
	}
}

func chooseResetBackupDirectory(ctx context.Context, menu resetMenu, in *bufio.Reader, out io.Writer, root, desktop, pathBase string) (string, error) {
	choices := []string{resetUseCustomPath, resetMenuBack, resetMenuCancel}
	desktopDir, err := resetBackupDirectory(root, "", desktop, pathBase)
	if err == nil {
		choices = append([]string{resetUseDesktop}, choices...)
		fmt.Fprintf(out, "系统桌面：%s\n", desktopDir)
	} else {
		fmt.Fprintln(out, "系统桌面不可用，请选择其他已有目录。")
	}

	for {
		choice, err := menu(ctx, "请选择备份位置", choices...)
		if err != nil {
			return "", err
		}
		switch choice {
		case resetMenuBack:
			return "", errResetMenuBack
		case resetUseDesktop:
			return desktopDir, nil
		case resetUseCustomPath:
			fmt.Fprint(out, "输入或拖入已有备份目录（回车提交，空白返回备份位置菜单，Ctrl+C 取消）：")
			value, err := readResetLine(ctx, in)
			if err != nil {
				return "", err
			}
			value = strings.TrimSpace(value)
			if value == "" {
				continue
			}
			directory, err := resetBackupDirectory(root, value, desktop, pathBase)
			if err == nil {
				return directory, nil
			}
			fmt.Fprintln(out, err)
		default:
			return "", ErrDatabaseResetCanceled
		}
	}
}

func readResetLine(ctx context.Context, reader *bufio.Reader) (string, error) {
	// Selecting on the context lets Ctrl+C cancel even if console input is blocked.
	result := make(chan string, 1)
	go func() {
		line, err := reader.ReadString('\n')
		if err == nil {
			result <- strings.TrimSuffix(strings.TrimSuffix(line, "\n"), "\r")
		}
		close(result)
	}()
	select {
	case <-ctx.Done():
		return "", ErrDatabaseResetCanceled
	case line, ok := <-result:
		if !ok || ctx.Err() != nil {
			return "", ErrDatabaseResetCanceled
		}
		return line, nil
	}
}

func resetBackupDirectory(root, value, desktop, pathBase string) (string, error) {
	if value == "" {
		value = desktop
	}
	if value == "" {
		return "", errors.New("未找到系统桌面，请输入已有目录")
	}
	if value == "~" || strings.HasPrefix(value, "~/") {
		if home, err := os.UserHomeDir(); err == nil {
			value = filepath.Join(home, strings.TrimPrefix(value[1:], "/"))
		}
	}
	path := value
	if !filepath.IsAbs(path) {
		path = filepath.Join(pathBase, path)
	}
	existing, err := filepath.EvalSymlinks(path)
	if err != nil {
		// Finder and file managers may quote dragged paths for the terminal.
		path = unquoteResetPath(value)
		if path == "" {
			return "", errors.New("请输入已有的备份目录")
		}
		if !filepath.IsAbs(path) {
			path = filepath.Join(pathBase, path)
		}
		existing, err = filepath.EvalSymlinks(path)
	}
	if err != nil {
		return "", errors.New("备份目录不可访问，请检查路径后重试")
	}
	info, err := os.Stat(existing)
	if err != nil || !info.IsDir() {
		return "", errors.New("请输入已有的备份目录")
	}
	existing, err = filepath.Abs(existing)
	if err != nil {
		return "", err
	}
	for _, dir := range []string{"data", ".runtime"} {
		relative, err := filepath.Rel(filepath.Join(root, dir), existing)
		if err == nil && relative != ".." && !strings.HasPrefix(relative, ".."+string(os.PathSeparator)) {
			return "", errors.New("备份请保存在部署的数据和运行目录之外")
		}
	}
	return existing, nil
}

func unquoteResetPath(value string) string {
	var result strings.Builder
	var quote rune
	escaped := false
	if runtime.GOOS == "windows" {
		return strings.Trim(value, "\"")
	}
	for _, r := range value {
		switch {
		case escaped:
			result.WriteRune(r)
			escaped = false
		case r == '\\' && quote != '\'':
			escaped = true
		case r == quote:
			quote = 0
		case quote == 0 && (r == '\'' || r == '"'):
			quote = r
		default:
			result.WriteRune(r)
		}
	}
	if escaped || quote != 0 {
		return value
	}
	return result.String()
}

func saveResetBackup(parent, target string, postgres bool, payload []byte) (string, error) {
	dir, err := os.MkdirTemp(parent, "AcademicServices-backup-"+time.Now().Format("20060102-150405")+"-")
	if err != nil {
		return "", err
	}
	err = writeVerifiedResetBackup(dir, target, postgres, payload)
	if err != nil {
		return "", fmt.Errorf("未完成的备份位置 %s：%w", dir, err)
	}
	return dir, nil
}

func writeVerifiedResetBackup(dir, target string, postgres bool, payload []byte) error {
	if err := writeResetBackupFile(filepath.Join(dir, "state.json"), payload); err != nil {
		return err
	}
	if postgres {
		var csvData bytes.Buffer
		writer := csv.NewWriter(&csvData)
		if err := writer.Write([]string{string(payload)}); err != nil {
			return err
		}
		writer.Flush()
		if err := writer.Error(); err != nil {
			return err
		}
		if err := writeResetBackupFile(filepath.Join(dir, "postgres-state.csv"), csvData.Bytes()); err != nil {
			return err
		}
	}
	checksum := fmt.Sprintf("%x  state.json\n", sha256.Sum256(payload))
	if err := writeResetBackupFile(filepath.Join(dir, "SHA256SUMS"), []byte(checksum)); err != nil {
		return err
	}
	meta := fmt.Sprintf("schema_version=2\ntarget=%s\n", target)
	if err := writeResetBackupFile(filepath.Join(dir, "manifest.txt"), []byte(meta)); err != nil {
		return err
	}
	// POSIX requires directory metadata to be synced as well as the backup files.
	if runtime.GOOS != "windows" {
		for _, path := range []string{dir, filepath.Dir(dir)} {
			handle, err := os.Open(path)
			if err != nil {
				return err
			}
			syncErr := handle.Sync()
			closeErr := handle.Close()
			if err := errors.Join(syncErr, closeErr); err != nil {
				return err
			}
		}
	}
	return nil
}

func writeResetBackupFile(path string, content []byte) error {
	file, err := os.OpenFile(path, os.O_CREATE|os.O_EXCL|os.O_WRONLY, 0600)
	if err != nil {
		return err
	}
	_, writeErr := file.Write(content)
	syncErr := file.Sync()
	closeErr := file.Close()
	if err := errors.Join(writeErr, syncErr, closeErr); err != nil {
		return err
	}
	copy, err := os.ReadFile(path)
	if err != nil {
		return err
	}
	if !bytes.Equal(copy, content) {
		return errors.New("备份内容与原始快照不一致")
	}
	return nil
}

func readResetFile(root string, parts ...string) ([]byte, error) {
	path := root
	for _, part := range parts {
		path = filepath.Join(path, part)
		info, err := os.Lstat(path)
		if err != nil {
			return nil, err
		}
		if info.Mode()&os.ModeSymlink != 0 {
			return nil, fmt.Errorf("拒绝符号链接 %s", path)
		}
	}
	if info, err := os.Stat(path); err != nil || !info.Mode().IsRegular() {
		return nil, fmt.Errorf("不是常规文件 %s", path)
	}
	return os.ReadFile(path)
}

func decodeResetState(data []byte) (*State, error) {
	var state State
	if err := json.Unmarshal(data, &state); err != nil {
		return nil, errors.New("无法读取学术服务业务快照")
	}
	if err := validState(&state); err != nil {
		return nil, err
	}
	return &state, nil
}
