// Created by Jobs on 2026年12月10日，星期四.
package platform

import (
	"context"
	"crypto/sha256"
	"crypto/tls"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"log/slog"
	"net/netip"
	"os"
	"path/filepath"
	"strconv"
	"strings"
	"syscall"
	"time"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"
	"github.com/jackc/pgx/v5/pgxpool"
)

const deploymentOriginDDL = `CREATE TABLE IF NOT EXISTS academic_storage_origin (
	id SMALLINT PRIMARY KEY CHECK (id = 1),
	origin_id UUID NOT NULL,
	source_sha256 TEXT NOT NULL
)`

type deploymentStorageReceipt struct {
	OriginID     string `json:"originId"`
	SourceSHA256 string `json:"sourceSha256"`
	Target       string `json:"target"`
	Committed    bool   `json:"committed"`
}

type postgresQuerier interface {
	QueryRow(context.Context, string, ...any) pgx.Row
}

func requirePostgres19(ctx context.Context, connection postgresQuerier) error {
	var version int
	if err := connection.QueryRow(ctx, `SELECT current_setting('server_version_num')::integer`).Scan(&version); err != nil {
		return errors.New("PostgreSQL 连接或版本读取失败，请核对数据库地址、权限和 TLS")
	}
	if version/10000 != 19 {
		return fmt.Errorf("学术服务平台需要 PostgreSQL 19.x，服务器版本编号为 %d", version)
	}
	return nil
}

// Validate the effective transport for every primary and fallback endpoint before connecting.
func requireVerifiedPostgresTransport(config *pgconn.Config) error {
	allowed := func(host string, port uint16, transport *tls.Config) bool {
		network, _ := pgconn.NetworkAddress(host, port)
		if network == "unix" {
			return true
		}
		if address, err := netip.ParseAddr(host); err == nil && address.Unmap().IsLoopback() {
			return true
		}
		return transport != nil && !transport.InsecureSkipVerify && transport.ServerName == host && host != ""
	}
	if !allowed(config.Host, config.Port, config.TLSConfig) {
		return errors.New("远程 PostgreSQL 需要 sslmode=verify-full 和受信任的服务器证书")
	}
	for _, fallback := range config.Fallbacks {
		if !allowed(fallback.Host, fallback.Port, fallback.TLSConfig) {
			return errors.New("远程 PostgreSQL 备用地址同样需要 sslmode=verify-full 和受信任的服务器证书")
		}
	}
	return nil
}

func registeredLocalPostgresSchema(config *pgconn.Config, receipt deploymentStorageReceipt) (string, bool) {
	address, err := netip.ParseAddr(config.Host)
	if err != nil || !address.IsLoopback() || !receipt.Committed {
		return "", false
	}
	target := strings.Split(receipt.Target, "\x1f")
	if len(target) != 4 || target[0] != config.Host || target[1] != strconv.Itoa(int(config.Port)) ||
		target[2] != config.Database || target[3] == "" {
		return "", false
	}
	for _, fallback := range config.Fallbacks {
		if fallback.Host != config.Host || fallback.Port != config.Port {
			return "", false
		}
	}
	return target[3], true
}

func connectDeploymentPostgres(ctx context.Context, config *pgx.ConnConfig, receipt deploymentStorageReceipt, out io.Writer, recoverLocal bool) (*pgx.Conn, bool, error) {
	connect := func() (*pgx.Conn, error) {
		connectCtx, cancel := context.WithTimeout(ctx, 12*time.Second)
		defer cancel()
		return pgx.ConnectConfig(connectCtx, config)
	}
	conn, err := connect()
	var recovered bool
	if recoverLocal && errors.Is(err, syscall.ECONNREFUSED) {
		var recoveryErr error
		recovered, recoveryErr = startLocalDeploymentPostgres(ctx, &config.Config, receipt, out)
		if recoveryErr != nil {
			if ctx.Err() != nil {
				return nil, false, ctx.Err()
			}
			return nil, false, recoveryErr
		}
		if recovered {
			conn, err = connect()
		}
	}
	if err != nil {
		if ctx.Err() != nil {
			return nil, false, ctx.Err()
		}
		if recovered {
			return nil, false, errors.New("已检查本机 PostgreSQL，业务连接仍不可用。请核对实例和连接配置")
		}
		return nil, false, errors.New("无法连接部署配置中的 PostgreSQL。请确认数据库服务正在运行且连接配置有效")
	}
	return conn, recovered, nil
}

// OpenDeploymentPostgres selects the verified production database or a per-run debug schema.
func OpenDeploymentPostgres(ctx context.Context, databaseURL, dataDir, mode string) (*PGStore, error) {
	if mode != "persistent" && mode != "isolated" {
		return nil, errors.New("学术服务平台部署数据库模式无效")
	}
	if strings.TrimSpace(databaseURL) == "" {
		return nil, errors.New("学术服务平台部署需要配置 PostgreSQL 19.x 连接串")
	}
	config, err := pgxpool.ParseConfig(databaseURL)
	if err != nil {
		return nil, errors.New("PostgreSQL 连接串无效")
	}
	if err = requireVerifiedPostgresTransport(&config.ConnConfig.Config); err != nil {
		return nil, err
	}
	if reservedResetDB(config.ConnConfig.Database) {
		return nil, errors.New("请明确指定学术服务平台专用 PostgreSQL 数据库")
	}
	pool, err := pgxpool.NewWithConfig(ctx, config)
	if err != nil {
		return nil, errors.New("无法创建 PostgreSQL 连接池")
	}
	if err = requirePostgres19(ctx, pool); err != nil {
		pool.Close()
		return nil, err
	}
	if mode == "isolated" {
		defer pool.Close()
		return openDeploymentDebugSchema(ctx, config, pool.Exec)
	}
	if err = initializeDeploymentPostgres(ctx, pool, config, dataDir); err != nil {
		pool.Close()
		return nil, err
	}
	return &PGStore{pool: pool}, nil
}

// OpenRegisteredDeploymentDebugPostgres uses the Academic deployment receipt to authenticate its local database.
func OpenRegisteredDeploymentDebugPostgres(ctx context.Context, root string) (*PGStore, error) {
	if !filepath.IsAbs(root) {
		return nil, errors.New("缺少学术平台自己的部署目录，无法定位本机调试数据库")
	}
	root, err := filepath.EvalSymlinks(root)
	if err != nil {
		return nil, errors.New("无法读取学术平台自己的部署目录")
	}
	configFile, err := readResetFile(root, ".runtime", "config.env")
	if err != nil {
		return nil, errors.New("无法读取学术平台的 .runtime/config.env。请先配置本项目 PostgreSQL，或预设 ACADEMIC_DEBUG_DATABASE_URL")
	}
	databaseURL, err := resetDatabaseURL(configFile)
	if err != nil || strings.TrimSpace(databaseURL) == "" {
		return nil, errors.New("学术平台未配置唯一的 DATABASE_URL。请先配置本项目 PostgreSQL，或预设 ACADEMIC_DEBUG_DATABASE_URL")
	}
	receipt, exists, err := readDeploymentStorageReceipt(filepath.Join(root, "data", ".postgres-cutover.json"))
	if err != nil || !exists || !receipt.Committed {
		return nil, errors.New("学术平台未找到有效的已提交 PostgreSQL 切换凭据。请先完成本项目数据库登记，或预设 ACADEMIC_DEBUG_DATABASE_URL")
	}
	config, err := pgxpool.ParseConfig(databaseURL)
	if err != nil || reservedResetDB(config.ConnConfig.Database) {
		return nil, errors.New("学术平台的 PostgreSQL 连接配置无效")
	}
	schema, ok := registeredLocalPostgresSchema(&config.ConnConfig.Config, receipt)
	if !ok {
		return nil, errors.New("调试默认使用学术平台已登记的本机 PostgreSQL。请核对回环地址、端口和数据库，或预设 ACADEMIC_DEBUG_DATABASE_URL")
	}
	conn, _, err := connectDeploymentPostgres(ctx, config.ConnConfig, receipt, os.Stderr, true)
	if err != nil {
		return nil, err
	}
	defer conn.Close(context.Background())
	if err = requirePostgres19(ctx, conn); err != nil {
		return nil, err
	}
	origin := pgx.Identifier{schema, "academic_storage_origin"}.Sanitize()
	if err = verifyPostgresResetOrigin(ctx, conn, origin, receipt, false); err != nil {
		return nil, errors.New("本机 PostgreSQL 的库内登记与学术平台切换凭据不匹配，未创建调试数据")
	}
	slog.Info("调试数据库已核验，使用学术平台自己的本机 PostgreSQL")
	return openDeploymentDebugSchema(ctx, config, conn.Exec)
}

func openDeploymentDebugSchema(ctx context.Context, config *pgxpool.Config, exec func(context.Context, string, ...any) (pgconn.CommandTag, error)) (*PGStore, error) {
	schema := "academic_debug_" + strings.ReplaceAll(uuid(), "-", "")
	_, err := exec(ctx, "CREATE SCHEMA "+pgx.Identifier{schema}.Sanitize())
	if err != nil {
		return nil, errors.New("无法为当前调试会话建立独立 PostgreSQL 模式，请核对数据库 CREATE 权限")
	}
	config = config.Copy()
	config.ConnConfig.RuntimeParams["search_path"] = schema
	isolated, err := pgxpool.NewWithConfig(ctx, config)
	if err != nil {
		return nil, errors.New("无法打开本轮调试数据库")
	}
	var active string
	if err = isolated.QueryRow(ctx, `SELECT current_schema()`).Scan(&active); err != nil || active != schema {
		isolated.Close()
		return nil, errors.New("无法确认当前 PostgreSQL 调试模式，已停止")
	}
	if err = seedDeploymentPostgres(ctx, isolated); err != nil {
		isolated.Close()
		return nil, err
	}
	slog.Info("academic PostgreSQL debug schema ready", "schema", schema)
	return &PGStore{pool: isolated}, nil
}

func seedDeploymentPostgres(ctx context.Context, pool *pgxpool.Pool) error {
	state := initialState()
	state.Banners = defaultBannerMap()
	payload, err := json.Marshal(state)
	if err != nil {
		return err
	}
	tx, err := pool.Begin(ctx)
	if err != nil {
		return errors.New("无法开启 PostgreSQL 调试初始化事务")
	}
	defer tx.Rollback(ctx)
	if _, err = tx.Exec(ctx, AggregateDDL); err != nil {
		return errors.New("无法建立 PostgreSQL 调试聚合表")
	}
	if _, err = tx.Exec(ctx, `INSERT INTO academic_runtime_state(id,schema_version,payload) VALUES(1,2,$1::jsonb)`, string(payload)); err != nil {
		return errors.New("无法初始化 PostgreSQL 调试数据")
	}
	return tx.Commit(ctx)
}

// The held legacy guard keeps the original store stable while the target is verified and committed.
func initializeDeploymentPostgres(ctx context.Context, pool *pgxpool.Pool, config *pgxpool.Config, dataDir string) error {
	if err := os.MkdirAll(dataDir, 0700); err != nil {
		return err
	}
	info, err := os.Lstat(dataDir)
	if err != nil || !info.IsDir() || info.Mode()&os.ModeSymlink != 0 {
		return errors.New("旧数据目录必须是普通目录")
	}
	release, err := acquireFileStoreLock(dataDir)
	if err != nil {
		return err
	}
	defer release()

	source, err := readMigrationFile(filepath.Join(dataDir, "state.json"))
	if err != nil {
		return err
	}
	var digest string
	if len(source) != 0 {
		if _, err = decodeResetState(source); err != nil {
			return errors.New("旧 state.json 校验失败，已保留原文件")
		}
		hash := sha256.Sum256(source)
		digest = hex.EncodeToString(hash[:])
	}
	tx, err := pool.Begin(ctx)
	if err != nil {
		return errors.New("无法开启 PostgreSQL 迁移事务")
	}
	defer tx.Rollback(ctx)
	var database, schema string
	if err = tx.QueryRow(ctx, `SELECT current_database(), current_schema()`).Scan(&database, &schema); err != nil || schema == "" {
		return errors.New("无法确认 PostgreSQL 目标数据库与模式")
	}
	if _, err = tx.Exec(ctx, `SELECT pg_advisory_xact_lock(hashtext(current_schema()), 1902)`); err != nil {
		return errors.New("无法锁定本项目 PostgreSQL 迁移")
	}
	target := deploymentTarget(config, database, schema)
	receiptPath := filepath.Join(dataDir, ".postgres-cutover.json")
	receipt, exists, err := readDeploymentStorageReceipt(receiptPath)
	if err != nil {
		return err
	}
	if exists && receipt.SourceSHA256 != digest && (digest != "" || !receipt.Committed) {
		return errors.New("旧 state.json 在数据库切换登记后已变化，保留数据库和文件并停止")
	}
	if err = initializeDeploymentAggregate(ctx, tx, receiptPath, &receipt, exists, target, digest, source); err != nil {
		return err
	}
	if err = tx.Commit(ctx); err != nil {
		return errors.New("无法确认 PostgreSQL 迁移提交，保留切换凭据，使用同一目标重试")
	}
	if !receipt.Committed {
		receipt.Committed = true
		if err = writeDeploymentStorageReceipt(receiptPath, receipt); err != nil {
			return errors.New("PostgreSQL 迁移已提交，但本地切换凭据尚未确认；使用同一目标重试")
		}
	}
	return nil
}

func deploymentTarget(config *pgxpool.Config, database, schema string) string {
	cfg := config.ConnConfig
	return strings.Join([]string{cfg.Host, strconv.Itoa(int(cfg.Port)), database, schema}, "\u001f")
}

func initializeDeploymentAggregate(ctx context.Context, tx pgx.Tx, receiptPath string, receipt *deploymentStorageReceipt, exists bool, target, digest string, source []byte) error {
	if _, err := tx.Exec(ctx, AggregateDDL); err != nil {
		return errors.New("无法准备 PostgreSQL 聚合表")
	}
	if _, err := tx.Exec(ctx, deploymentOriginDDL); err != nil {
		return errors.New("无法准备 PostgreSQL 切换登记表")
	}
	var origin, recordedDigest string
	err := tx.QueryRow(ctx, `SELECT origin_id::text, source_sha256 FROM academic_storage_origin WHERE id=1`).Scan(&origin, &recordedDigest)
	if err == nil {
		if !exists || receipt.OriginID != origin || receipt.SourceSHA256 != recordedDigest {
			return errors.New("PostgreSQL 已登记给不同的数据目录，或本机切换凭据缺失")
		}
		var payload []byte
		if err = tx.QueryRow(ctx, `SELECT payload FROM academic_runtime_state WHERE id=1`).Scan(&payload); err != nil {
			return errors.New("已登记的 PostgreSQL 聚合状态缺失")
		}
		if _, err = decodeResetState(payload); err != nil {
			return errors.New("已登记的 PostgreSQL 聚合状态未通过校验")
		}
		return nil
	}
	if !errors.Is(err, pgx.ErrNoRows) {
		return errors.New("无法读取 PostgreSQL 切换登记")
	}
	if exists && (receipt.Committed || receipt.Target != target || receipt.SourceSHA256 != digest) {
		return errors.New("当前 PostgreSQL 缺少匹配的已登记切换，保留现有数据并停止")
	}

	var targetPayload []byte
	err = tx.QueryRow(ctx, `SELECT payload FROM academic_runtime_state WHERE id=1 FOR UPDATE`).Scan(&targetPayload)
	switch {
	case err == nil:
		if _, err = decodeResetState(targetPayload); err != nil {
			return errors.New("已配置的 PostgreSQL 聚合状态未通过校验")
		}
		if len(source) != 0 {
			var identical bool
			err = tx.QueryRow(ctx, `SELECT payload = $1::jsonb FROM academic_runtime_state WHERE id=1`, string(source)).Scan(&identical)
			if err != nil || !identical {
				return errors.New("目标 PostgreSQL 和旧 state.json 含不同数据，已保留两份，禁止自动覆盖")
			}
		}
	case errors.Is(err, pgx.ErrNoRows):
		payload := source
		if len(payload) == 0 {
			state := initialState()
			state.Banners = defaultBannerMap()
			payload, err = json.Marshal(state)
			if err != nil {
				return err
			}
		}
		if _, err = tx.Exec(ctx, `INSERT INTO academic_runtime_state(id,schema_version,payload) VALUES(1,2,$1::jsonb)`, string(payload)); err != nil {
			return errors.New("写入 PostgreSQL 迁移数据失败")
		}
	default:
		return errors.New("无法读取目标 PostgreSQL 聚合状态")
	}
	if !exists {
		*receipt = deploymentStorageReceipt{OriginID: uuid(), SourceSHA256: digest, Target: target}
		if err = writeDeploymentStorageReceipt(receiptPath, *receipt); err != nil {
			return errors.New("无法写入私有 PostgreSQL 待提交切换凭据")
		}
	}
	if _, err = tx.Exec(ctx, `INSERT INTO academic_storage_origin(id,origin_id,source_sha256) VALUES(1,$1,$2)`, receipt.OriginID, receipt.SourceSHA256); err != nil {
		return errors.New("写入 PostgreSQL 切换登记失败，请使用同一目标重试")
	}
	return nil
}

func readMigrationFile(path string) ([]byte, error) {
	info, err := os.Lstat(path)
	if os.IsNotExist(err) {
		return nil, nil
	}
	if err != nil || !info.Mode().IsRegular() || info.Size() == 0 {
		return nil, errors.New("迁移文件必须是非空普通文件")
	}
	file, err := os.Open(path)
	if err != nil {
		return nil, err
	}
	defer file.Close()
	actual, err := file.Stat()
	if err != nil || !os.SameFile(info, actual) {
		return nil, errors.New("迁移文件读取期间发生变化")
	}
	return io.ReadAll(file)
}

func readDeploymentStorageReceipt(path string) (deploymentStorageReceipt, bool, error) {
	var receipt deploymentStorageReceipt
	parent, err := os.Lstat(filepath.Dir(path))
	if os.IsNotExist(err) {
		return receipt, false, nil
	}
	if err != nil || !parent.IsDir() {
		return receipt, false, errors.New("PostgreSQL 本机切换凭据须在实际数据目录内")
	}
	raw, err := readMigrationFile(path)
	if err != nil || len(raw) == 0 {
		return receipt, false, err
	}
	if err = json.Unmarshal(raw, &receipt); err != nil || len(receipt.OriginID) != 36 || receipt.Target == "" ||
		(receipt.SourceSHA256 != "" && len(receipt.SourceSHA256) != 64) {
		return receipt, false, errors.New("本地 PostgreSQL 切换凭据无效")
	}
	return receipt, true, nil
}

func writeDeploymentStorageReceipt(path string, receipt deploymentStorageReceipt) error {
	f, err := os.CreateTemp(filepath.Dir(path), ".postgres-cutover-*")
	if err != nil {
		return err
	}
	defer os.Remove(f.Name())
	writeErr := json.NewEncoder(f).Encode(receipt)
	syncErr := f.Sync()
	closeErr := f.Close()
	if err = errors.Join(writeErr, syncErr, closeErr); err != nil {
		return err
	}
	return os.Rename(f.Name(), path)
}
