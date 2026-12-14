// Created by Jobs on 2026年12月12日，星期六.
package platform

import (
	"bytes"
	"context"
	"fmt"
	"io"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"
)

func localDeploymentPostgresFixture(t *testing.T) (*pgconn.Config, deploymentStorageReceipt, string, string) {
	t.Helper()
	home, err := filepath.EvalSymlinks(t.TempDir())
	if err != nil {
		t.Fatal(err)
	}
	t.Setenv("HOME", home)
	configDir := filepath.Join(home, "Library", "Application Support")
	root := filepath.Join(configDir, "JobsSoftwareProjects", "PG19")
	data := filepath.Join(root, "data")
	socket := filepath.Join(root, "socket")
	bin := filepath.Join(configDir, "JobsIM", "Toolchains", "PostgreSQL", "19", "bin")
	for _, dir := range []string{bin, socket, filepath.Join(data, "global"), filepath.Join(data, "pg_wal")} {
		if err := os.MkdirAll(dir, 0700); err != nil {
			t.Fatal(err)
		}
	}
	const port = "25432"
	config, err := pgx.ParseConfig("postgres://fixture@127.0.0.1:" + port + "/academic_fixture?sslmode=disable")
	if err != nil {
		t.Fatal(err)
	}
	receipt := deploymentStorageReceipt{
		OriginID:     "3db01443-fd42-4392-ba2d-9c8adef47dad",
		SourceSHA256: strings.Repeat("a", 64),
		Target:       strings.Join([]string{"127.0.0.1", port, config.Database, "public"}, "\x1f"),
		Committed:    true,
	}
	marker := filepath.Join(root, "started")
	postgres := filepath.Join(bin, "postgres")
	for path, contents := range map[string]string{
		filepath.Join(data, "PG_VERSION"):           "19\n",
		filepath.Join(data, "postmaster.opts"):      fmt.Sprintf(`%s "-D" "%s"`+"\n", postgres, data),
		filepath.Join(data, "global", "pg_control"): "fixture control data",
		filepath.Join(data, "postgresql.conf"):      "fixture config is read by the fake postgres -C command",
		filepath.Join(data, "postgresql.auto.conf"): "# no overrides",
		filepath.Join(data, "pg_hba.conf"):          "fixture auth settings",
		filepath.Join(root, "postgres.log"):         "fixture boot log",
	} {
		if err := os.WriteFile(path, []byte(contents), 0600); err != nil {
			t.Fatal(err)
		}
	}
	writeTool := func(name, body string) {
		t.Helper()
		if err := os.WriteFile(filepath.Join(bin, name), []byte("#!/bin/sh\nset -eu\n"+body+"\n"), 0700); err != nil {
			t.Fatal(err)
		}
	}
	writeTool("postgres", fmt.Sprintf(`
if [ "$1" = --version ]; then
    printf 'postgres (PostgreSQL) 19.0\n'
    exit 0
fi
while [ "$#" -gt 0 ]; do
    if [ "$1" = -C ]; then
        case "$2" in
            listen_addresses) printf '127.0.0.1\n' ;;
            port) printf '%%s\n' %q ;;
            data_directory) printf '%%s\n' %q ;;
            unix_socket_directories) printf '%%s\n' %q ;;
            config_file) printf '%%s\n' %q ;;
            hba_file) printf '%%s\n' %q ;;
            shared_preload_libraries) printf '\n' ;;
            *) exit 90 ;;
        esac
        exit 0
    fi
    shift
done
exit 90`, port, data, socket, filepath.Join(data, "postgresql.conf"), filepath.Join(data, "pg_hba.conf")))
	writeTool("pg_ctl", fmt.Sprintf(`
if [ "$1" = --version ]; then
    printf 'pg_ctl (PostgreSQL) 19.0\n'
    exit 0
fi
for arg do
    case "$arg" in
        status) [ -f %q ] && exit 0; exit 3 ;;
        start) printf 'started\n' > %q; exit 0 ;;
    esac
done
exit 90`, marker, marker))
	return &config.Config, receipt, data, marker
}

func TestLocalDeploymentPostgresStartsVerifiedStoppedCluster(t *testing.T) {
	config, receipt, data, marker := localDeploymentPostgresFixture(t)
	options := filepath.Join(data, "postmaster.opts")
	original, err := os.ReadFile(options)
	if err != nil {
		t.Fatal(err)
	}
	ctx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
	defer cancel()
	var output bytes.Buffer
	started, err := startLocalDeploymentPostgres(ctx, config, receipt, &output)
	if err != nil || !started {
		t.Fatalf("verified stopped PostgreSQL start: %t, %v", started, err)
	}
	if got, err := os.ReadFile(marker); err != nil || string(got) != "started\n" {
		t.Fatalf("expected one local start call: %q, %v", got, err)
	}
	if got, err := os.ReadFile(options); err != nil || string(got) != string(original) {
		t.Fatal("start flow changed the prior PostgreSQL launch options")
	}
	if !strings.Contains(output.String(), "已核验本机 PostgreSQL 19，正在启动原实例。") {
		t.Fatalf("missing startup progress: %q", output.String())
	}
	output.Reset()
	if err := os.WriteFile(marker, []byte("already running\n"), 0600); err != nil {
		t.Fatal(err)
	}
	if available, err := startLocalDeploymentPostgres(ctx, config, receipt, &output); err != nil || !available {
		t.Fatalf("could not reuse the running PostgreSQL: %t, %v", available, err)
	}
	if got, err := os.ReadFile(marker); err != nil || string(got) != "already running\n" || output.Len() != 0 {
		t.Fatal("recovery attempted to start a running PostgreSQL instance")
	}
}

func TestLocalDeploymentPostgresSkipsUnboundOrUnsafeTargets(t *testing.T) {
	for _, name := range []string{"uncommitted", "remote", "different port", "wrong database", "foreign startup options", "linked data directory"} {
		t.Run(name, func(t *testing.T) {
			config, receipt, data, marker := localDeploymentPostgresFixture(t)
			switch name {
			case "uncommitted":
				receipt.Committed = false
			case "remote":
				config.Host = "db.example.invalid"
				receipt.Target = strings.Replace(receipt.Target, "127.0.0.1", config.Host, 1)
			case "different port":
				config.Port ^= 1
			case "wrong database":
				config.Database += "_other"
			case "foreign startup options":
				if err := os.WriteFile(filepath.Join(data, "postmaster.opts"), []byte("/usr/bin/false \"-D\" \"/var/unknown\"\n"), 0600); err != nil {
					t.Fatal(err)
				}
			case "linked data directory":
				moved := data + "-moved"
				if err := os.Rename(data, moved); err != nil {
					t.Fatal(err)
				}
				if err := os.Symlink(moved, data); err != nil {
					t.Fatal(err)
				}
			}
			ctx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
			defer cancel()
			if started, err := startLocalDeploymentPostgres(ctx, config, receipt, io.Discard); started {
				t.Fatalf("unexpected local PostgreSQL start: %v", err)
			}
			if _, err := os.Stat(marker); !os.IsNotExist(err) {
				t.Fatalf("unsafe target reached PostgreSQL startup: %v", err)
			}
		})
	}
}
