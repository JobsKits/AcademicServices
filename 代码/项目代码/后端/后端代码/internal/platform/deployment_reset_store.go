// Created by Jobs on 2026年11月28日，星期六.
package platform

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"os"
	"path/filepath"
	"time"

	"github.com/jackc/pgx/v5"
)

type confirmDeploymentReset func(target string, postgres bool, run func(func([]byte) error) error) error

func resetFileDeployment(ctx context.Context, root string, confirm confirmDeploymentReset) error {
	dataDir := filepath.Join(root, "data")
	path := filepath.Join(dataDir, "state.json")
	original, err := readResetFile(root, "data", "state.json")
	if err != nil {
		return fmt.Errorf("无法读取文件存储 %s：%w", path, err)
	}
	state, err := decodeResetState(original)
	if err != nil {
		return err
	}
	initialInfo, err := os.Lstat(path)
	if err != nil {
		return err
	}
	return confirm(path, false, func(beforeReset func([]byte) error) error {
		current, err := os.Lstat(dataDir)
		if err != nil || !current.IsDir() {
			return errors.New("数据目录已变更，未归零")
		}
		release, err := acquireFileStoreLock(dataDir)
		if err != nil {
			return fmt.Errorf("不能独占本项目数据目录，归零已停止：%w", err)
		}
		store := &FileStore{state: state, dir: dataDir, releaseLock: release}
		defer store.Close()
		if err := verifyResetSource(root, initialInfo, original); err != nil {
			return err
		}
		if err := beforeReset(original); err != nil {
			return err
		}
		if err := verifyResetSource(root, initialInfo, original); err != nil {
			return err
		}
		return store.Update(ctx, func(next *State) error {
			*next = *initialState()
			return nil
		})
	})
}

func verifyResetSource(root string, initialInfo os.FileInfo, original []byte) error {
	current, err := readResetFile(root, "data", "state.json")
	if err != nil || !bytes.Equal(current, original) {
		return errors.New("数据已变更，未归零。请重新核对目标")
	}
	info, err := os.Lstat(filepath.Join(root, "data", "state.json"))
	if err != nil || !os.SameFile(info, initialInfo) {
		return errors.New("数据文件已更换，未归零。请重新核对目标")
	}
	return nil
}

const resetPGTable = "academic_runtime_state"

// verifyPostgresResetOrigin checks the registered target and holds its row during backup and reset.
func verifyPostgresResetOrigin(ctx context.Context, connection postgresQuerier, originTable string, receipt deploymentStorageReceipt, lock bool) error {
	if !receipt.Committed {
		return errors.New("PostgreSQL 归零需要已提交的本机切换凭据")
	}
	query := "SELECT origin_id::text, source_sha256 FROM " + originTable + " WHERE id=1"
	if lock {
		query += " FOR SHARE NOWAIT"
	}
	var originID, digest string
	if err := connection.QueryRow(ctx, query).Scan(&originID, &digest); err != nil || originID != receipt.OriginID || digest != receipt.SourceSHA256 {
		return errors.New("PostgreSQL 归零目标与本地切换凭据不匹配")
	}
	return nil
}

func resetPostgresDeployment(ctx context.Context, databaseURL string, receipt deploymentStorageReceipt, out io.Writer, confirm confirmDeploymentReset) error {
	if !receipt.Committed {
		return errors.New("PostgreSQL 归零需要已提交的本机切换凭据")
	}
	config, err := pgx.ParseConfig(databaseURL)
	if err != nil {
		return errors.New("部署配置中的 PostgreSQL 连接设置无法解析")
	}
	if err = requireVerifiedPostgresTransport(&config.Config); err != nil {
		return err
	}
	if reservedResetDB(config.Database) {
		return errors.New("请在部署配置中明确指定本项目专用的 PostgreSQL 库")
	}
	conn, recovered, err := connectDeploymentPostgres(ctx, config, receipt, out, os.Getenv("ACADEMIC_RECOVER_LOCAL_POSTGRES") == "1")
	if err != nil {
		return err
	}
	defer conn.Close(context.Background())
	connectCtx, cancel := context.WithTimeout(ctx, 12*time.Second)
	defer cancel()
	if err = requirePostgres19(connectCtx, conn); err != nil {
		return err
	}

	var database, schema string
	err = conn.QueryRow(connectCtx, "SELECT current_database(), n.nspname FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace WHERE c.oid = to_regclass($1) AND c.relkind = 'r'", resetPGTable).Scan(&database, &schema)
	if err != nil {
		return errors.New("未找到当前部署的 PostgreSQL 学术服务业务表")
	}
	if reservedResetDB(database) || database != config.Database {
		return errors.New("当前连接与配置的业务数据库不一致，未归零")
	}
	originTable := pgx.Identifier{schema, "academic_storage_origin"}.Sanitize()
	if err = verifyPostgresResetOrigin(connectCtx, conn, originTable, receipt, false); err != nil {
		return err
	}
	table := pgx.Identifier{schema, resetPGTable}.Sanitize()
	query := "SELECT tableoid::text, xmin::text, schema_version, payload::text FROM ONLY " + table + " WHERE id=1"
	var tableOID, version, payload string
	var schemaVersion int
	err = conn.QueryRow(connectCtx, query).Scan(&tableOID, &version, &schemaVersion, &payload)
	if err != nil || schemaVersion != 2 {
		return errors.New("找不到支持的 PostgreSQL 学术服务状态，未归零")
	}
	if _, err := decodeResetState([]byte(payload)); err != nil {
		return err
	}
	if recovered {
		fmt.Fprintln(out, "本机 PostgreSQL 19 已就绪，业务库已通过归零目标校验。")
	}
	target := fmt.Sprintf("PostgreSQL %s / 库 %q / 表 %s", conn.PgConn().Conn().RemoteAddr(), database, table)
	return confirm(target, true, func(beforeReset func([]byte) error) error {
		lockCtx, stop := context.WithTimeout(ctx, 12*time.Second)
		defer stop()
		tx, err := conn.Begin(lockCtx)
		if err != nil {
			return errors.New("无法开启 PostgreSQL 事务，未归零")
		}
		defer tx.Rollback(context.Background())
		if _, err := tx.Exec(lockCtx, "LOCK TABLE ONLY "+table+" IN ACCESS EXCLUSIVE MODE NOWAIT"); err != nil {
			return errors.New("无法独占 PostgreSQL 业务表，归零已停止")
		}
		if err = verifyPostgresResetOrigin(lockCtx, tx, originTable, receipt, true); err != nil {
			return err
		}
		var active bool
		err = tx.QueryRow(lockCtx, "SELECT EXISTS (SELECT 1 FROM pg_stat_activity WHERE datname=current_database() AND backend_type='client backend' AND pid<>pg_backend_pid())").Scan(&active)
		if err != nil || active {
			return errors.New("无法确认数据库已独占。请关闭当前业务库的其它客户端连接后重试")
		}
		var currentOID, currentVersion, currentPayload string
		var currentSchema int
		err = tx.QueryRow(lockCtx, query).Scan(&currentOID, &currentVersion, &currentSchema, &currentPayload)
		if err != nil || currentOID != tableOID || currentVersion != version || currentSchema != schemaVersion || currentPayload != payload {
			return errors.New("确认后数据库已变更，未归零。请重新核对目标")
		}
		if err := beforeReset([]byte(payload)); err != nil {
			return err
		}
		seed, err := json.Marshal(initialState())
		if err != nil {
			return err
		}
		writeCtx, stopWrite := context.WithTimeout(ctx, 12*time.Second)
		defer stopWrite()
		change, err := tx.Exec(writeCtx, "UPDATE ONLY "+table+" SET payload=$1::jsonb, updated_at=now() WHERE id=1 AND schema_version=2", string(seed))
		if err != nil || change.RowsAffected() != 1 {
			return errors.New("PostgreSQL 状态更新失败，事务已回滚")
		}
		if err := tx.Commit(writeCtx); err != nil {
			return errors.New("无法确认 PostgreSQL 提交结果，请核对业务状态和备份")
		}
		return nil
	})
}

func reservedResetDB(database string) bool {
	switch database {
	case "", "postgres", "template0", "template1":
		return true
	default:
		return false
	}
}
