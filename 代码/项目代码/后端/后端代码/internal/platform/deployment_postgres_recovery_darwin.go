// Created by Jobs on 2026年12月12日，星期六.
package platform

import (
	"context"
	"errors"
	"fmt"
	"io"
	"os"
	"os/exec"
	"path/filepath"
	"strconv"
	"strings"
	"syscall"
	"time"
	"unicode"

	"github.com/jackc/pgx/v5/pgconn"
)

// Only the existing per-user cluster is eligible. Its previous invocation and
// effective PostgreSQL settings must agree with the committed deployment target.
func startLocalDeploymentPostgres(ctx context.Context, cfg *pgconn.Config, receipt deploymentStorageReceipt, out io.Writer) (bool, error) {
	if _, ok := registeredLocalPostgresSchema(cfg, receipt); !ok {
		return false, nil
	}
	port := strconv.Itoa(int(cfg.Port))
	configHome, err := os.UserConfigDir()
	if err != nil {
		return false, nil
	}
	cluster := filepath.Join(configHome, "JobsSoftwareProjects", "PG19")
	if _, err = os.Lstat(cluster); errors.Is(err, os.ErrNotExist) {
		return false, nil
	}
	data := filepath.Join(cluster, "data")
	socket := filepath.Join(cluster, "socket")
	logFile := filepath.Join(cluster, "postgres.log")
	bin := filepath.Join(configHome, "JobsIM", "Toolchains", "PostgreSQL", "19", "bin")
	postgres := filepath.Join(bin, "postgres")
	pgCtl := filepath.Join(bin, "pg_ctl")
	if !filepath.IsAbs(configHome) || strings.ContainsAny(configHome, "\"$`\\") || strings.ContainsFunc(configHome, unicode.IsControl) {
		return false, errors.New("本机 PostgreSQL 目录无法安全传给 pg_ctl，已保留实例")
	}
	for _, path := range []string{cluster, data, socket, bin} {
		if !ownedPostgresPath(path, true) {
			return false, fmt.Errorf("无法核验本机 PostgreSQL 目录归属：%s", filepath.Base(path))
		}
	}
	versionFile := filepath.Join(data, "PG_VERSION")
	optionsFile := filepath.Join(data, "postmaster.opts")
	for _, path := range []string{postgres, pgCtl, versionFile, optionsFile, filepath.Join(data, "global", "pg_control"),
		filepath.Join(data, "postgresql.conf"), filepath.Join(data, "postgresql.auto.conf")} {
		if !ownedPostgresPath(path, false) {
			return false, fmt.Errorf("无法核验本机 PostgreSQL 工具或集群文件：%s", filepath.Base(path))
		}
	}
	if _, err = os.Lstat(logFile); !errors.Is(err, os.ErrNotExist) && !ownedPostgresPath(logFile, false) {
		return false, errors.New("无法核验原 PostgreSQL 日志路径，已保留实例")
	}
	for _, name := range []string{"standby.signal", "recovery.signal", "backup_label"} {
		if _, err = os.Lstat(filepath.Join(data, name)); !errors.Is(err, os.ErrNotExist) {
			return false, errors.New("本机 PostgreSQL 处于登记的备库、恢复或备份状态，请核对实例")
		}
	}
	version, err := os.ReadFile(versionFile)
	if err != nil || strings.TrimSpace(string(version)) != "19" {
		return false, errors.New("本机 PostgreSQL 数据目录的主版本无法核验为 19")
	}
	options, err := os.ReadFile(optionsFile)
	if err != nil || strings.TrimSpace(string(options)) != postgres+` "-D" "`+data+`"` {
		return false, errors.New("本机 PostgreSQL 上次的启动记录与当前工具或数据目录不一致")
	}

	checkCtx, cancel := context.WithTimeout(ctx, 8*time.Second)
	defer cancel()
	for _, executable := range []string{postgres, pgCtl} {
		output, err := exec.CommandContext(checkCtx, executable, "--version").Output()
		if err != nil || !strings.HasPrefix(string(output), filepath.Base(executable)+" (PostgreSQL) 19.") {
			return false, fmt.Errorf("无法运行已登记的 PostgreSQL 19 工具：%s", filepath.Base(executable))
		}
	}
	for _, setting := range [][2]string{{"data_directory", data}, {"listen_addresses", cfg.Host}, {"port", port}, {"unix_socket_directories", socket}} {
		output, err := exec.CommandContext(checkCtx, postgres, "-D", data, "-C", setting[0]).Output()
		if err != nil || strings.TrimSpace(string(output)) != setting[1] {
			return false, fmt.Errorf("本机 PostgreSQL 生效设置 %s 与已核验实例不一致", setting[0])
		}
	}
	if err = exec.CommandContext(checkCtx, pgCtl, "-D", data, "status").Run(); err == nil {
		return true, nil // Another caller may already have started the same cluster.
	}
	var status *exec.ExitError
	if !errors.As(err, &status) || status.ExitCode() != 3 {
		return false, errors.New("无法确认本机 PostgreSQL 已停止，已保留实例")
	}
	fmt.Fprintln(out, "已核验本机 PostgreSQL 19，正在启动原实例。")
	startCtx, stop := context.WithTimeout(ctx, 35*time.Second)
	defer stop()
	if err = exec.CommandContext(startCtx, pgCtl, "-D", data, "-l", logFile, "-w", "-t", "30", "start").Run(); err != nil {
		if ctx.Err() != nil {
			return false, ctx.Err()
		}
		return false, fmt.Errorf("原 PostgreSQL 实例未在等待时间内就绪，请核对日志：%s", logFile)
	}
	return true, nil
}

func ownedPostgresPath(path string, directory bool) bool {
	physical, err := filepath.EvalSymlinks(path)
	if err != nil || physical != path {
		return false
	}
	info, err := os.Lstat(path)
	if err != nil || info.Mode().Perm()&0022 != 0 {
		return false
	}
	if directory && !info.IsDir() || !directory && !info.Mode().IsRegular() {
		return false
	}
	stat, ok := info.Sys().(*syscall.Stat_t)
	return ok && stat.Uid == uint32(os.Getuid())
}
