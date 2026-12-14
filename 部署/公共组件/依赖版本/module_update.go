package main

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"os"
	"os/exec"
	"os/signal"
	"path/filepath"
	"regexp"
	"strings"
	"syscall"
	"time"
)

const moduleUpdateGuard = ".academic-module-update"

var moduleVersion = regexp.MustCompile(`^v[0-9][A-Za-z0-9.+-]*$`)

func readModuleUpdateReport(path string) ([]string, map[string]string, error) {
	file, err := os.Open(path)
	if err != nil {
		return nil, nil, errors.New("无法读取业务依赖更新报告")
	}
	defer file.Close()
	raw, err := io.ReadAll(io.LimitReader(file, reportOutputLimit+1))
	if err != nil || len(raw) == 0 || len(raw) > reportOutputLimit {
		return nil, nil, errors.New("业务依赖更新报告为空或超过大小上限")
	}
	var pins []string
	versions := make(map[string]string)
	for _, line := range strings.Split(strings.TrimRight(string(raw), "\r\n"), "\n") {
		row := strings.Split(strings.TrimSuffix(line, "\r"), "\t")
		if len(row) != 3 || !reportField.MatchString(row[0]) || !moduleVersion.MatchString(row[1]) ||
			!moduleVersion.MatchString(row[2]) || row[1] == row[2] || versions[row[0]] != "" {
			return nil, nil, errors.New("业务依赖更新报告行无效")
		}
		pins = append(pins, row[0]+"@"+row[2])
		versions[row[0]] = row[2]
	}
	return pins, versions, nil
}

// Tests in a full checkout are mapped into the module without touching source.
func moduleUpdateTestOverlay(source, testDir, temporary string) (string, error) {
	if testDir == "" {
		return "", nil
	}
	tests, err := filepath.Abs(testDir)
	if err != nil {
		return "", err
	}
	entries, err := os.ReadDir(tests)
	if os.IsNotExist(err) {
		return "", nil
	}
	if err != nil {
		return "", err
	}
	replacements := make(map[string]string)
	for _, entry := range entries {
		if !strings.HasSuffix(entry.Name(), "_test.go") {
			continue
		}
		original := filepath.Join(tests, entry.Name())
		if _, err := snapshotFile(original, true); err != nil {
			return "", err
		}
		replacements[filepath.Join(source, "internal", "platform", entry.Name())] = original
	}
	if len(replacements) == 0 {
		return "", nil
	}
	payload, err := json.Marshal(struct{ Replace map[string]string }{replacements})
	if err != nil {
		return "", err
	}
	overlay := filepath.Join(temporary, "overlay.json")
	return overlay, os.WriteFile(overlay, payload, 0600)
}

func moduleUpdateEnvironment() []string {
	var result []string
	// The resolver runs after deployment configuration. Give Go only the environment
	// it needs to fetch, build and test; the running service's settings belong to a different process.
	for _, entry := range os.Environ() {
		key, _, _ := strings.Cut(entry, "=")
		switch strings.ToUpper(key) {
		case "PATH", "HOME", "USERPROFILE", "SYSTEMROOT", "TMPDIR", "TEMP", "TMP",
			"GOCACHE", "GOMODCACHE", "GOPATH", "GOPROXY", "CGO_ENABLED",
			"HTTP_PROXY", "HTTPS_PROXY", "NO_PROXY", "SSL_CERT_FILE", "SSL_CERT_DIR":
			result = append(result, entry)
		}
	}
	return append(result, "GOFLAGS=-buildvcs=false", "GOENV=off", "GOTELEMETRY=off", "GOSUMDB=sum.golang.org", "GOWORK=off", "GOTOOLCHAIN=local")
}

func runCandidateCommand(ctx context.Context, sdk, source string, stdout, stderr io.Writer, args ...string) error {
	if err := ctx.Err(); err != nil {
		return err
	}
	cmd := exec.Command(sdk, args...)
	cmd.Dir, cmd.Stdout, cmd.Stderr = source, stdout, stderr
	// Go resolves overlay keys against its startup directory spelling.
	cmd.Env = append(moduleUpdateEnvironment(), "PWD="+source)
	cmd.WaitDelay = time.Second
	scope, err := newProcessScope(cmd)
	if err != nil {
		return err
	}
	defer scope.close()
	if err = cmd.Start(); err != nil {
		return err
	}
	if err = scope.attach(cmd); err != nil {
		_ = cmd.Process.Kill()
		_ = cmd.Wait()
		return err
	}
	done := make(chan error, 1)
	go func() { done <- cmd.Wait() }()
	select {
	case err = <-done:
		return errors.Join(err, scope.kill(cmd))
	case <-ctx.Done():
		killErr := scope.kill(cmd)
		if killErr != nil {
			_ = cmd.Process.Kill()
		}
		select {
		case <-done:
		case <-time.After(2 * time.Second):
			return errors.Join(ctx.Err(), killErr, errors.New("候选进程未及时退出"))
		}
		return errors.Join(ctx.Err(), killErr)
	}
}

func runModuleUpdate(goBin, moduleDir, baseline, report, testsDir string, out, stderr io.Writer) int {
	fail := func(err error, code int) int { fmt.Fprintln(stderr, err); return code }
	sdk, source, temporary, original, err := validateReportPaths(goBin, moduleDir, baseline)
	if err != nil {
		return fail(err, 2)
	}
	pins, wanted, err := readModuleUpdateReport(report)
	if err != nil {
		return fail(err, 2)
	}
	dir, err := os.MkdirTemp(filepath.Dir(temporary), "module-update-")
	if err != nil {
		return fail(err, 3)
	}
	defer os.RemoveAll(dir)
	candidate := filepath.Join(dir, "candidate.mod")
	candidateFiles := []string{candidate, filepath.Join(dir, "candidate.sum")}
	for i, from := range []string{temporary, strings.TrimSuffix(temporary, ".mod") + ".sum"} {
		if !original[i].exists {
			continue
		}
		if err := copyUpdateFile(from, candidateFiles[i], 0600, original[i].hash); err != nil {
			return fail(err, 2)
		}
	}
	overlay, err := moduleUpdateTestOverlay(source, testsDir, dir)
	if err != nil {
		return fail(errors.New("无法准备隔离业务回归"), 3)
	}
	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	defer stop()
	check := func(output io.Writer, args ...string) error {
		return runCandidateCommand(ctx, sdk, source, output, stderr, args...)
	}
	fmt.Fprintln(out, "按报告解析并校验候选 Go 依赖。")
	updateErr := check(out, append([]string{"get", "-modfile=" + candidate}, pins...)...)
	if updateErr == nil {
		var selected limitedReportBuffer
		updateErr = check(&selected, "list", "-m", "-mod=readonly", "-modfile="+candidate, "-f", "{{.Path}} {{.Version}}{{if .Replace}} replaced{{end}}", "all")
		for _, line := range strings.Split(selected.String(), "\n") {
			row := strings.Fields(line)
			if len(row) == 2 && wanted[row[0]] == row[1] {
				delete(wanted, row[0])
			}
		}
		if updateErr == nil && len(wanted) != 0 {
			updateErr = errors.New("候选未解析到报告指定版本")
		}
	}
	if updateErr == nil {
		moduleArgs := []string{"-mod=readonly", "-modfile=" + candidate}
		if overlay != "" {
			moduleArgs = append(moduleArgs, "-overlay="+overlay)
			var discovered limitedReportBuffer
			args := append([]string{"list"}, moduleArgs...)
			updateErr = check(&discovered, append(args, "-f", "{{if or .TestGoFiles .XTestGoFiles}}yes{{end}}", "./internal/platform")...)
			if updateErr == nil && strings.TrimSpace(discovered.String()) != "yes" {
				updateErr = errors.New("候选回归未发现已准备的后端测试，未发布依赖锁")
			}
		}
		if updateErr == nil {
			args := append([]string{"test", "-count=1"}, moduleArgs...)
			fmt.Fprintln(out, "候选版本已核对，正在以独立环境回归后端。")
			updateErr = check(out, append(args, "./...")...)
		}
	}
	for _, before := range original {
		if !unchanged(before) {
			return fail(errors.New("源码依赖锁在检查或回归期间变化，已保留现有文件"), 2)
		}
	}
	if ctx.Err() != nil {
		return fail(errors.New("已取消本轮依赖更新"), 130)
	}
	if updateErr != nil {
		return fail(fmt.Errorf("候选依赖更新或回归失败: %w", updateErr), 3)
	}
	if err = publishModulePair(ctx, source, original, candidate); err != nil {
		if errors.Is(err, context.Canceled) {
			return fail(err, 130)
		}
		return fail(err, 2)
	}
	return 0
}

func copyUpdateFile(from, to string, mode os.FileMode, expected [32]byte) error {
	raw, err := os.ReadFile(from)
	if err != nil {
		return err
	}
	if err = os.WriteFile(to, raw, mode); err != nil {
		return err
	}
	if err = os.Chmod(to, mode); err != nil {
		return err
	}
	copied, err := snapshotFile(to, true)
	if err != nil || copied.hash != expected {
		return errors.New("复制依赖锁时原件或候选发生变化")
	}
	return nil
}

func publishModulePair(ctx context.Context, source string, original []sourceSnapshot, candidate string) error {
	guard := filepath.Join(source, moduleUpdateGuard)
	if err := os.Mkdir(guard, 0700); err != nil {
		return fmt.Errorf("无法取得源码依赖锁更新目录 %s: %w", guard, err)
	}
	keep := false
	defer func() {
		if !keep {
			_ = os.RemoveAll(guard)
		}
	}()
	staged := make([]sourceSnapshot, len(original))
	candidateFiles := []string{candidate, strings.TrimSuffix(candidate, ".mod") + ".sum"}
	for i, file := range original {
		path := candidateFiles[i]
		next, err := snapshotFile(path, file.exists)
		if err != nil {
			return err
		}
		if !next.exists {
			continue
		}
		mode, name := os.FileMode(0644), filepath.Base(file.path)
		if file.exists {
			mode = file.info.Mode().Perm()
			if err := copyUpdateFile(file.path, filepath.Join(guard, name+".old"), mode, file.hash); err != nil {
				return err
			}
		}
		stagedPath := filepath.Join(guard, name+".new")
		if err = copyUpdateFile(path, stagedPath, mode, next.hash); err != nil {
			return err
		}
		staged[i], err = snapshotFile(stagedPath, true)
		if err != nil {
			return err
		}
	}
	publishedUnchanged := func(i int) bool {
		published := staged[i]
		published.path = original[i].path
		return unchanged(published)
	}
	var committed []int
	for i, file := range original {
		if !staged[i].exists {
			continue
		}
		err := ctx.Err()
		if err == nil && !unchanged(file) {
			err = errors.New("发布期间源码依赖锁发生变化")
		}
		for _, prior := range committed {
			if err == nil && !publishedUnchanged(prior) {
				err = errors.New("发布期间已写入的依赖锁被另一个操作修改")
			}
		}
		if err == nil {
			err = os.Rename(staged[i].path, file.path)
		}
		if err == nil {
			committed = append(committed, i)
			continue
		}
		for j := len(committed) - 1; j >= 0; j-- {
			index := committed[j]
			prior := original[index]
			if !publishedUnchanged(index) {
				keep = true
				continue
			}
			if prior.exists {
				keep = os.Rename(filepath.Join(guard, filepath.Base(prior.path)+".old"), prior.path) != nil || keep
			} else {
				keep = os.Remove(prior.path) != nil || keep
			}
		}
		if keep {
			return fmt.Errorf("发布未完成，恢复材料保留于 %s: %v", guard, err)
		}
		return err
	}
	if err := os.RemoveAll(guard); err != nil {
		keep = true
		return fmt.Errorf("新锁已写入，无法清理更新事务目录 %s: %w", guard, err)
	}
	keep = true
	return nil
}
