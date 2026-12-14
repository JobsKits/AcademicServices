// Created by Jobs on 2026年11月28日，星期六.
package platform

import (
	"bytes"
	"context"
	"encoding/csv"
	"encoding/json"
	"errors"
	"net/url"
	"os"
	"path/filepath"
	"runtime"
	"slices"
	"strings"
	"testing"

	"github.com/jackc/pgx/v5"
)

func TestDeployedDatabaseResetFile(t *testing.T) {
	t.Setenv("ACADEMIC_RESET_COLOR", "1")
	for _, test := range []struct {
		name    string
		choices []string
		input   string
		backup  bool
		cancel  bool
	}{
		{name: "default desktop backup", choices: []string{resetWithBackup, resetUseDesktop}, backup: true},
		{name: "dragged backup directory", choices: []string{resetWithBackup, resetUseCustomPath}, input: "DRAGGED\n", backup: true},
		{name: "invalid folder retry", choices: []string{resetWithBackup, resetUseCustomPath, resetUseDesktop}, input: "/fixture-path-that-does-not-exist\n", backup: true},
		{name: "strict confirmation retries", choices: []string{resetWithoutBackup, resetRetryConfirm, resetRetryConfirm, resetRetryConfirm}, input: "yes\n YES \nNO\nYES\n"},
		{name: "incorrect confirmation then EOF", choices: []string{resetWithoutBackup, resetRetryConfirm}, input: "yes\nYES", cancel: true},
		{name: "incorrect confirmation then cancel", choices: []string{resetWithoutBackup, resetMenuCancel}, input: "Yes\n", cancel: true},
		{name: "menu cancel", choices: []string{resetMenuCancel}, cancel: true},
		{name: "return to main menu then cancel", choices: []string{resetWithBackup, resetMenuBack, resetMenuCancel}, cancel: true},
		{name: "path EOF", choices: []string{resetWithBackup, resetUseCustomPath}, cancel: true},
	} {
		t.Run(test.name, func(t *testing.T) {
			root, snapshot := resetFileFixture(t)
			desktop := filepath.Join(t.TempDir(), "Desktop space")
			if err := os.Mkdir(desktop, 0700); err != nil {
				t.Fatal(err)
			}
			dragged := "\"" + desktop + "\""
			if runtime.GOOS != "windows" {
				dragged = strings.ReplaceAll(desktop, " ", "\\ ")
			}
			input := strings.ReplaceAll(test.input, "DRAGGED", dragged)
			var out bytes.Buffer
			err := runResetFixture(t, context.Background(), root, desktop, input, &out, test.choices...)
			if strings.Contains(out.String(), "\x1b[") {
				t.Fatal("a captured reset transcript contains terminal escape sequences")
			}
			if test.name == "strict confirmation retries" {
				const dangerPrompt = "不备份将永久清除业务数据。请输入全大写 YES 确认（区分大小写，Ctrl+C 取消）："
				if attempts := strings.Count(out.String(), dangerPrompt); attempts != 4 {
					t.Fatalf("danger prompt appeared %d times instead of prompting again for each invalid answer", attempts)
				}
			}
			path := filepath.Join(root, "data", "state.json")
			state, readErr := os.ReadFile(path)
			if readErr != nil {
				t.Fatal(readErr)
			}
			if test.cancel {
				if !errors.Is(err, ErrDatabaseResetCanceled) || !bytes.Equal(state, snapshot) {
					t.Fatalf("cancellation changed data or returned unexpected error: %v", err)
				}
			} else {
				if err != nil {
					t.Fatalf("%v\n%s", err, &out)
				}
				initial, _ := json.Marshal(initialState())
				if !bytes.Equal(state, initial) {
					t.Fatal("state did not return to the application baseline")
				}
			}
			backups, err := filepath.Glob(filepath.Join(desktop, "AcademicServices-backup-*", "state.json"))
			if err != nil {
				t.Fatal(err)
			}
			if !test.backup {
				if len(backups) != 0 {
					t.Fatal("backup was unexpectedly created")
				}
				return
			}
			if len(backups) != 1 {
				t.Fatalf("backup count = %d", len(backups))
			}
			backup, err := os.ReadFile(backups[0])
			if err != nil || !bytes.Equal(backup, snapshot) {
				t.Fatalf("backup differs from original: %v", err)
			}
		})
	}
}

func TestDeployedDatabaseResetRefusesLockedStore(t *testing.T) {
	root, snapshot := resetFileFixture(t)
	store, err := OpenFileStore(filepath.Join(root, "data"))
	if err != nil {
		t.Fatal(err)
	}
	defer store.Close()
	err = runResetFixture(t, context.Background(), root, "", "YES\n", &bytes.Buffer{}, resetWithoutBackup)
	if err == nil || !strings.Contains(err.Error(), "不能独占") {
		t.Fatalf("should refuse held file lock: %v", err)
	}
	saved, err := os.ReadFile(filepath.Join(root, "data", "state.json"))
	if err != nil || !bytes.Equal(saved, snapshot) {
		t.Fatal("locked state was modified")
	}
}

func TestDeployedDatabaseResetEmbeddedWithoutFileState(t *testing.T) {
	root, _ := resetFileFixture(t)
	if err := os.Remove(filepath.Join(root, "data", "state.json")); err != nil {
		t.Fatal(err)
	}
	menu := func(context.Context, string) (resetMenu, error) {
		t.Fatal("missing file state must never open a menu")
		return nil, nil
	}
	for _, embedded := range []bool{false, true} {
		var out bytes.Buffer
		err := resetDeployedDatabase(context.Background(), root, "", "", strings.NewReader(""), &out, embedded, menu)
		if embedded && (err != nil || !strings.Contains(out.String(), "尚无文件存储业务快照")) {
			t.Fatalf("embedded flow did not continue safely: %v", err)
		}
		if !embedded && err == nil {
			t.Fatal("standalone entry must report the missing target")
		}
	}
}

func TestDeployedDatabaseResetRefusesFailedBackup(t *testing.T) {
	if runtime.GOOS == "windows" || os.Geteuid() == 0 {
		t.Skip("fixture requires POSIX non-root filesystem permissions")
	}
	root, snapshot := resetFileFixture(t)
	desktop := filepath.Join(t.TempDir(), "Desktop")
	if err := os.Mkdir(desktop, 0500); err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { _ = os.Chmod(desktop, 0700) })
	err := runResetFixture(t, context.Background(), root, desktop, "", &bytes.Buffer{}, resetWithBackup, resetUseDesktop)
	if err == nil || !strings.Contains(err.Error(), "备份失败") {
		t.Fatalf("should refuse failed backup: %v", err)
	}
	saved, err := os.ReadFile(filepath.Join(root, "data", "state.json"))
	if err != nil || !bytes.Equal(saved, snapshot) {
		t.Fatal("state changed after failed backup")
	}
}

func TestDeployedDatabaseResetPostgres(t *testing.T) {
	dsn := os.Getenv("TEST_DATABASE_RESET_URL")
	if dsn == "" {
		t.Skip("requires a dedicated loopback PostgreSQL database academic_reset_fixture")
	}
	endpoint, err := url.Parse(dsn)
	if err != nil || endpoint.Hostname() != "127.0.0.1" || endpoint.Path != "/academic_reset_fixture" {
		t.Fatal("refuse to test outside the dedicated loopback database")
	}
	for name := range endpoint.Query() {
		if name != "sslmode" {
			t.Fatal("unsupported PostgreSQL fixture parameter")
		}
	}
	ctx := context.Background()
	admin, err := pgx.Connect(ctx, dsn)
	if err != nil {
		t.Fatal(err)
	}
	defer admin.Close(ctx)
	schema := pgx.Identifier{"reset_" + strings.ReplaceAll(uuid(), "-", "")}
	if _, err := admin.Exec(ctx, "CREATE SCHEMA "+schema.Sanitize()); err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() {
		cleanup, err := pgx.Connect(ctx, dsn)
		if err != nil {
			t.Error(err)
			return
		}
		defer cleanup.Close(ctx)
		if _, err := cleanup.Exec(ctx, "DROP SCHEMA "+schema.Sanitize()+" CASCADE"); err != nil {
			t.Error(err)
		}
	})
	table := pgx.Identifier{schema[0], "academic_runtime_state"}.Sanitize()
	neighbor := pgx.Identifier{schema[0], "other_table"}.Sanitize()
	if _, err := admin.Exec(ctx, "SET search_path TO "+schema.Sanitize()); err != nil {
		t.Fatal(err)
	}
	if _, err := admin.Exec(ctx, AggregateDDL); err != nil {
		t.Fatal(err)
	}
	if _, err := admin.Exec(ctx, "CREATE TABLE "+neighbor+" (marker text); INSERT INTO "+neighbor+" VALUES ('preserved')"); err != nil {
		t.Fatal(err)
	}
	state := initialState()
	state.Receipts["fixture"] = Receipt{}
	payload, err := json.Marshal(state)
	if err != nil {
		t.Fatal(err)
	}
	var original string
	if err := admin.QueryRow(ctx, "INSERT INTO "+table+" (id,schema_version,payload) VALUES (1,2,$1::jsonb) RETURNING payload::text", string(payload)).Scan(&original); err != nil {
		t.Fatal(err)
	}

	root, _ := resetFileFixture(t)
	query := endpoint.Query()
	query.Set("search_path", schema[0])
	endpoint.RawQuery = query.Encode()
	if err := os.WriteFile(filepath.Join(root, ".runtime", "config.env"), []byte("DATABASE_URL="+endpoint.String()+"\n"), 0600); err != nil {
		t.Fatal(err)
	}
	desktop := t.TempDir()
	if err := runResetFixture(t, ctx, root, desktop, "", &bytes.Buffer{}); err == nil || !strings.Contains(err.Error(), "缺少已提交") {
		t.Fatalf("a PostgreSQL target without a receipt was allowed: %v", err)
	}
	dataDir := filepath.Join(root, "data")
	if err := os.WriteFile(filepath.Join(dataDir, "state.json"), payload, 0600); err != nil {
		t.Fatal(err)
	}
	boundStore, err := OpenDeploymentPostgres(ctx, endpoint.String(), dataDir, "persistent")
	if err != nil {
		t.Fatal(err)
	}
	boundStore.Close()
	receiptPath := filepath.Join(dataDir, ".postgres-cutover.json")
	bound, exists, err := readDeploymentStorageReceipt(receiptPath)
	if err != nil || !exists || !bound.Committed {
		t.Fatal("failed to register dedicated reset fixture", err)
	}
	pending := bound
	pending.Committed = false
	if err := writeDeploymentStorageReceipt(receiptPath, pending); err != nil {
		t.Fatal(err)
	}
	if err := runResetFixture(t, ctx, root, desktop, "", &bytes.Buffer{}); err == nil || !strings.Contains(err.Error(), "缺少已提交") {
		t.Fatalf("a pending cutover was allowed: %v", err)
	}
	wrong := bound
	wrong.OriginID = uuid()
	if err := writeDeploymentStorageReceipt(receiptPath, wrong); err != nil {
		t.Fatal(err)
	}
	if err := runResetFixture(t, ctx, root, desktop, "", &bytes.Buffer{}); err == nil || !strings.Contains(err.Error(), "不匹配") {
		t.Fatalf("a receipt for another database was allowed: %v", err)
	}
	if err := writeDeploymentStorageReceipt(receiptPath, bound); err != nil {
		t.Fatal(err)
	}
	if err := runResetFixture(t, ctx, root, desktop, "YES\n", &bytes.Buffer{}, resetWithoutBackup); err == nil || !strings.Contains(err.Error(), "其它客户端") {
		t.Fatalf("should refuse an existing client connection: %v", err)
	}
	if err := admin.Close(ctx); err != nil {
		t.Fatal(err)
	}
	err = resetDeployedDatabase(ctx, root, desktop, "", strings.NewReader(""), &bytes.Buffer{}, false,
		func(context.Context, string) (resetMenu, error) {
			return func(_ context.Context, _ string, rows ...string) (string, error) {
				if slices.Contains(rows, resetWithBackup) {
					if err := writeDeploymentStorageReceipt(receiptPath, wrong); err != nil {
						t.Fatal(err)
					}
					return resetWithBackup, nil
				}
				return resetUseDesktop, nil
			}, nil
		})
	if err == nil || !strings.Contains(err.Error(), "切换凭据有变更") {
		t.Fatalf("a changed receipt was allowed during confirmation: %v", err)
	}
	if backups, err := os.ReadDir(desktop); err != nil || len(backups) != 0 {
		t.Fatalf("refused operations wrote a backup: %d, %v", len(backups), err)
	}
	if err := writeDeploymentStorageReceipt(receiptPath, bound); err != nil {
		t.Fatal(err)
	}
	if err := runResetFixture(t, ctx, root, desktop, "", &bytes.Buffer{}, resetWithBackup, resetUseDesktop); err != nil {
		t.Fatal(err)
	}
	admin, err = pgx.Connect(ctx, dsn)
	if err != nil {
		t.Fatal(err)
	}
	defer admin.Close(ctx)
	var reset, marker string
	var schemaVersion int
	if err := admin.QueryRow(ctx, "SELECT payload::text, schema_version FROM "+table+" WHERE id=1").Scan(&reset, &schemaVersion); err != nil {
		t.Fatal(err)
	}
	resetData, err := decodeResetState([]byte(reset))
	if err != nil || schemaVersion != 2 || len(resetData.Receipts) != 0 || len(resetData.Products) == 0 {
		t.Fatalf("unexpected reset baseline: schema %d, error %v", schemaVersion, err)
	}
	if err := admin.QueryRow(ctx, "SELECT marker FROM "+neighbor).Scan(&marker); err != nil || marker != "preserved" {
		t.Fatalf("unrelated table changed: %v", err)
	}
	backups, err := filepath.Glob(filepath.Join(desktop, "AcademicServices-backup-*", "postgres-state.csv"))
	if err != nil || len(backups) != 1 {
		t.Fatalf("backup count = %d, error %v", len(backups), err)
	}
	backup, err := os.ReadFile(backups[0])
	if err != nil {
		t.Fatal(err)
	}
	fields, err := csv.NewReader(bytes.NewReader(backup)).Read()
	if err != nil || len(fields) != 1 || fields[0] != original {
		t.Fatalf("invalid PostgreSQL backup: %v", err)
	}
	tx, err := admin.Begin(ctx)
	if err != nil {
		t.Fatal(err)
	}
	defer tx.Rollback(ctx)
	if _, err := tx.Exec(ctx, "CREATE TEMP TABLE restore_academic_state (payload jsonb NOT NULL)"); err != nil {
		t.Fatal(err)
	}
	if _, err := tx.Conn().PgConn().CopyFrom(ctx, bytes.NewReader(backup), "COPY restore_academic_state FROM STDIN WITH (FORMAT csv)"); err != nil {
		t.Fatal(err)
	}
	var restored string
	err = tx.QueryRow(ctx, "UPDATE "+table+" SET payload=restore_academic_state.payload FROM restore_academic_state WHERE id=1 AND schema_version=2 RETURNING "+table+".payload::text").Scan(&restored)
	if err != nil || restored != original {
		t.Fatalf("PostgreSQL restore did not reproduce the original business payload: %v", err)
	}
	if err := tx.Commit(ctx); err != nil {
		t.Fatal(err)
	}
}

func runResetFixture(t *testing.T, ctx context.Context, root, desktop, input string, output *bytes.Buffer, choices ...string) error {
	t.Helper()
	menu := func(_ context.Context, title string, rows ...string) (string, error) {
		if len(choices) == 0 || !slices.Contains(rows, choices[0]) {
			t.Fatalf("unexpected menu %q with choices %v (wanted %v)", title, rows, choices)
		}
		choice := choices[0]
		choices = choices[1:]
		return choice, nil
	}
	err := resetDeployedDatabase(ctx, root, desktop, "", strings.NewReader(input), output, false, func(context.Context, string) (resetMenu, error) {
		return menu, nil
	})
	if len(choices) != 0 {
		t.Fatalf("menu choices were not reached: %v", choices)
	}
	return err
}

func resetFileFixture(t *testing.T) (string, []byte) {
	t.Helper()
	root := t.TempDir()
	for _, dir := range []string{".runtime", "data"} {
		if err := os.Mkdir(filepath.Join(root, dir), 0700); err != nil {
			t.Fatal(err)
		}
	}
	if err := os.WriteFile(filepath.Join(root, ".runtime", "config.env"), []byte("DATABASE_URL=\n"), 0600); err != nil {
		t.Fatal(err)
	}
	state := initialState()
	state.Receipts["fixture"] = Receipt{}
	snapshot, err := json.Marshal(state)
	if err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(root, "data", "state.json"), snapshot, 0600); err != nil {
		t.Fatal(err)
	}
	return root, snapshot
}
