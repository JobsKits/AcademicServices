// Created by Jobs on 2026年12月10日，星期四.
package platform

import (
	"bytes"
	"context"
	"encoding/json"
	"net/url"
	"os"
	"path/filepath"
	"strings"
	"testing"

	"github.com/jackc/pgx/v5"
)

func TestDeploymentPostgresTransportRequiresVerifiedHost(t *testing.T) {
	t.Setenv("PGSSLMODE", "prefer")
	t.Setenv("PGSSLROOTCERT", "")
	for _, test := range []struct {
		name    string
		dsn     string
		allowed bool
	}{
		{"IPv4 loopback", "host=127.0.0.1 dbname=fixture sslmode=disable", true},
		{"IPv6 loopback", "postgres://fixture@[::1]/fixture?sslmode=disable", true},
		{"mapped loopback", "postgres://fixture@[::ffff:127.0.0.1]/fixture?sslmode=disable", true},
		{"Unix socket", "host=/tmp/fixture dbname=fixture sslmode=disable", true},
		{"remote default", "host=pg.example.invalid dbname=fixture", false},
		{"unencrypted private address", "host=192.0.2.25 dbname=fixture sslmode=disable", false},
		{"remote require with no hostname check", "host=pg.example.invalid dbname=fixture sslmode=require", false},
		{"remote CA only", "host=pg.example.invalid dbname=fixture sslmode=verify-ca", false},
		{"verified remote", "host=pg.example.invalid dbname=fixture sslmode=verify-full", true},
		{"verified IPv6", "postgres://fixture@[2001:db8::5]/fixture?sslmode=verify-full", true},
		{"remote fallback without verification", "host=127.0.0.1,pg.example.invalid dbname=fixture sslmode=prefer", false},
		{"verified remote fallback", "host=127.0.0.1,pg.example.invalid dbname=fixture sslmode=verify-full", true},
	} {
		t.Run(test.name, func(t *testing.T) {
			cfg, err := pgx.ParseConfig(test.dsn)
			if err != nil {
				t.Fatal(err)
			}
			err = requireVerifiedPostgresTransport(&cfg.Config)
			if (err == nil) != test.allowed {
				t.Fatalf("transport policy: %v", err)
			}
		})
	}
}

func academicCutoverFixture(t *testing.T) (context.Context, *pgx.Conn, func() string) {
	t.Helper()
	dsn := os.Getenv("TEST_ACADEMIC_CUTOVER_URL")
	if dsn == "" {
		t.Skip("requires an isolated PostgreSQL 19 academic_cutover_fixture database")
	}
	params, err := url.Parse(dsn)
	if err != nil || params.Hostname() != "127.0.0.1" || params.Path != "/academic_cutover_fixture" {
		t.Fatal("refuse to test outside the dedicated loopback database")
	}
	ctx := context.Background()
	config, err := pgx.ParseConfig(dsn)
	if err != nil || config.Host != "127.0.0.1" || config.Database != "academic_cutover_fixture" {
		t.Fatal("refuse an effective connection outside the dedicated loopback database")
	}
	for _, fallback := range config.Fallbacks {
		if fallback.Host != config.Host || fallback.Port != config.Port {
			t.Fatal("refuse a fallback endpoint outside the dedicated loopback database")
		}
	}
	db, err := pgx.ConnectConfig(ctx, config)
	if err != nil {
		t.Fatal("cannot connect to the dedicated PostgreSQL fixture")
	}
	t.Cleanup(func() { _ = db.Close(ctx) })
	if err := requirePostgres19(ctx, db); err != nil {
		t.Fatal(err)
	}
	return ctx, db, func() string {
		schema := "cutover_" + strings.ReplaceAll(uuid(), "-", "")
		if _, err := db.Exec(ctx, "CREATE SCHEMA "+pgx.Identifier{schema}.Sanitize()); err != nil {
			t.Fatal(err)
		}
		t.Cleanup(func() {
			if _, err := db.Exec(ctx, "DROP SCHEMA "+pgx.Identifier{schema}.Sanitize()+" CASCADE"); err != nil {
				t.Error(err)
			}
		})
		endpoint := *params
		query := endpoint.Query()
		query.Set("search_path", schema)
		endpoint.RawQuery = query.Encode()
		return endpoint.String()
	}
}

func putAcademicLegacyState(t *testing.T, directory string) (string, []byte) {
	t.Helper()
	state := initialState()
	state.Receipts["legacy-marker"] = Receipt{}
	payload, err := json.MarshalIndent(state, "", "  ")
	if err != nil {
		t.Fatal(err)
	}
	// The aggregate import must keep fields understood only by later readers as well.
	payload = append([]byte("{\"untouchedFixture\":true,"), payload[1:]...)
	path := filepath.Join(directory, "state.json")
	if err := os.WriteFile(path, payload, 0600); err != nil {
		t.Fatal(err)
	}
	return path, payload
}

func TestDeploymentPostgres19CutoverPreservesDataAndBindsTarget(t *testing.T) {
	ctx, _, newSchema := academicCutoverFixture(t)
	target := newSchema()
	directory := t.TempDir()
	statePath, original := putAcademicLegacyState(t, directory)
	open := func() *PGStore {
		pg, err := OpenDeploymentPostgres(ctx, target, directory, "persistent")
		if err != nil {
			t.Fatal(err)
		}
		return pg
	}

	pg := open()
	var matches bool
	if err := pg.pool.QueryRow(ctx, `SELECT payload = $1::jsonb FROM academic_runtime_state WHERE id=1`, string(original)).Scan(&matches); err != nil || !matches {
		t.Fatalf("legacy snapshot lost fields: %v", err)
	}
	pg.Close()
	receiptPath := filepath.Join(directory, ".postgres-cutover.json")
	receipt, exists, err := readDeploymentStorageReceipt(receiptPath)
	if err != nil || !exists || !receipt.Committed {
		t.Fatalf("committed receipt missing: %+v %t %v", receipt, exists, err)
	}

	receipt.Committed = false // Emulate process exit after the SQL commit.
	if err := writeDeploymentStorageReceipt(receiptPath, receipt); err != nil {
		t.Fatal(err)
	}
	pg = open()
	if err := pg.Update(ctx, func(state *State) error {
		state.Receipts["after-cutover"] = Receipt{}
		return nil
	}); err != nil {
		t.Fatal(err)
	}
	pg.Close()
	pg = open()
	if err := pg.View(ctx, func(state *State) error {
		if _, legacy := state.Receipts["legacy-marker"]; !legacy {
			t.Error("legacy row missing")
		}
		if _, after := state.Receipts["after-cutover"]; !after {
			t.Error("restart overwrote a committed write")
		}
		return nil
	}); err != nil {
		t.Fatal(err)
	}
	pg.Close()
	if contents, err := os.ReadFile(statePath); err != nil || !bytes.Equal(contents, original) {
		t.Fatalf("source file changed: %v", err)
	}
	if pg, err := OpenDeploymentPostgres(ctx, newSchema(), directory, "persistent"); err == nil {
		pg.Close()
		t.Fatal("a committed deployment accepted a blank sibling schema")
	}
}

func TestDeploymentPostgres19RefusesConflictingLegacyDataAndIsolatesDebug(t *testing.T) {
	ctx, db, newSchema := academicCutoverFixture(t)
	target := newSchema()
	previous, err := OpenPGStore(ctx, target)
	if err != nil {
		t.Fatal(err)
	}
	previous.Close()
	directory := t.TempDir()
	_, original := putAcademicLegacyState(t, directory)
	if pg, err := OpenDeploymentPostgres(ctx, target, directory, "persistent"); err == nil {
		pg.Close()
		t.Fatal("the existing unrelated database was overwritten")
	}
	if _, err := os.Stat(filepath.Join(directory, ".postgres-cutover.json")); !os.IsNotExist(err) {
		t.Fatal("a rejected cutover wrote a receipt")
	}
	for range 2 {
		debug, err := OpenDeploymentPostgres(ctx, target, directory, "isolated")
		if err != nil {
			t.Fatal(err)
		}
		var schema string
		var matches bool
		if err := debug.pool.QueryRow(ctx, `SELECT current_schema(), payload = $1::jsonb FROM academic_runtime_state WHERE id=1`, string(original)).Scan(&schema, &matches); err != nil || matches || !strings.HasPrefix(schema, "academic_debug_") {
			t.Fatalf("debug session used non-isolated data: %s %v", schema, err)
		}
		debug.Close()
		if _, err := db.Exec(ctx, "DROP SCHEMA "+pgx.Identifier{schema}.Sanitize()+" CASCADE"); err != nil {
			t.Fatal(err)
		}
	}
}

func TestRegisteredDeploymentDebugPostgresIsolatesRuntime(t *testing.T) {
	ctx, db, newSchema := academicCutoverFixture(t)
	target := newSchema()
	root := t.TempDir()
	dataDir := filepath.Join(root, "data")
	runtimeDir := filepath.Join(root, ".runtime")
	for _, directory := range []string{dataDir, runtimeDir} {
		if err := os.Mkdir(directory, 0700); err != nil {
			t.Fatal(err)
		}
	}
	statePath, original := putAcademicLegacyState(t, dataDir)
	persistent, err := OpenDeploymentPostgres(ctx, target, dataDir, "persistent")
	if err != nil {
		t.Fatal(err)
	}
	persistent.Close()
	receiptPath := filepath.Join(dataDir, ".postgres-cutover.json")
	receipt, exists, err := readDeploymentStorageReceipt(receiptPath)
	if err != nil || !exists || !receipt.Committed {
		t.Fatalf("missing committed fixture receipt: %v", err)
	}
	configPath := filepath.Join(runtimeDir, "config.env")
	writeConfig := func(t *testing.T, dsn string) {
		t.Helper()
		if err := os.WriteFile(configPath, []byte("# Academic fixture\nDATABASE_URL="+dsn+"\n"), 0600); err != nil {
			t.Fatal(err)
		}
	}
	readDebugSchemaCount := func(t *testing.T) int {
		t.Helper()
		var count int
		if err := db.QueryRow(ctx, `SELECT count(*) FROM pg_namespace WHERE starts_with(nspname, 'academic_debug_')`).Scan(&count); err != nil {
			t.Fatal(err)
		}
		return count
	}

	writeConfig(t, target)
	seenSchemas := make(map[string]bool)
	for range 2 {
		debug, err := OpenRegisteredDeploymentDebugPostgres(ctx, root)
		if err != nil {
			t.Fatal(err)
		}
		var schema string
		var usesPersistentPayload bool
		err = debug.pool.QueryRow(ctx, `SELECT current_schema(), payload = $1::jsonb FROM academic_runtime_state WHERE id=1`, string(original)).Scan(&schema, &usesPersistentPayload)
		debug.Close()
		if err != nil || usesPersistentPayload || !strings.HasPrefix(schema, "academic_debug_") || seenSchemas[schema] {
			t.Fatalf("registered debug did not open a fresh synthetic schema: %s, %v", schema, err)
		}
		seenSchemas[schema] = true
		t.Cleanup(func() {
			if _, err := db.Exec(ctx, "DROP SCHEMA "+pgx.Identifier{schema}.Sanitize()+" CASCADE"); err != nil {
				t.Error(err)
			}
		})
	}

	endpoint, err := url.Parse(target)
	if err != nil {
		t.Fatal("cannot parse generated fixture connection")
	}
	otherDB := *endpoint
	otherDB.Path = "/academic_not_the_registered_fixture"
	remote := *endpoint
	remoteQuery := remote.Query()
	remoteQuery.Set("host", "127.0.0.1,192.0.2.44")
	remoteQuery.Set("sslmode", "disable")
	remote.RawQuery = remoteQuery.Encode()
	wrongOrigin := receipt
	wrongOrigin.OriginID = uuid()

	for _, fixture := range []struct {
		name    string
		dsn     string
		receipt deploymentStorageReceipt
	}{
		{"different database", otherDB.String(), receipt},
		{"non-loopback fallback", remote.String(), receipt},
		{"different database origin", target, wrongOrigin},
		{"missing committed proof", target, deploymentStorageReceipt{}},
	} {
		t.Run(fixture.name, func(t *testing.T) {
			writeConfig(t, fixture.dsn)
			if fixture.receipt.OriginID != "" {
				if err := writeDeploymentStorageReceipt(receiptPath, fixture.receipt); err != nil {
					t.Fatal(err)
				}
			} else if err := os.Remove(receiptPath); err != nil {
				t.Fatal(err)
			}
			before := readDebugSchemaCount(t)
			if debug, err := OpenRegisteredDeploymentDebugPostgres(ctx, root); err == nil {
				debug.Close()
				t.Error("used a database without matching local proof")
			}
			if after := readDebugSchemaCount(t); after != before {
				t.Fatal("created a schema before validating the database target")
			}
		})
	}

	persistentSchema := endpoint.Query().Get("search_path")
	stateTable := pgx.Identifier{persistentSchema, "academic_runtime_state"}.Sanitize()
	originTable := pgx.Identifier{persistentSchema, "academic_storage_origin"}.Sanitize()
	var unchanged bool
	var originID, sourceSHA string
	if err := db.QueryRow(ctx, "SELECT payload = $1::jsonb FROM "+stateTable+" WHERE id=1", string(original)).Scan(&unchanged); err != nil || !unchanged {
		t.Fatalf("registered debug changed the persistent business payload: %v", err)
	}
	if err := db.QueryRow(ctx, "SELECT origin_id::text, source_sha256 FROM "+originTable+" WHERE id=1").Scan(&originID, &sourceSHA); err != nil || originID != receipt.OriginID || sourceSHA != receipt.SourceSHA256 {
		t.Fatalf("registered debug changed the persistent database origin: %v", err)
	}
	if contents, err := os.ReadFile(statePath); err != nil || !bytes.Equal(contents, original) {
		t.Fatalf("registered debug changed the legacy source: %v", err)
	}
}
