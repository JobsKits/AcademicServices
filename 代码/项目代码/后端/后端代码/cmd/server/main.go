// Created by Jobs on 2026年10月30日，星期五.
package main

import (
	"context"
	"crypto/tls"
	"errors"
	"flag"
	"fmt"
	"log/slog"
	"net"
	"net/http"
	"os"
	"os/signal"
	"path/filepath"
	"runtime"
	"syscall"
	"time"

	"academic.local/platform/internal/platform"
)

func main() {
	certificateDirectory := flag.String("prepare-debug-tls", "", "生成本轮调试用 HTTPS 证书的绝对目录")
	privateIP := flag.String("lan-ip", "", "同时加入证书的私有 IPv4")
	rootDirectory := flag.String("local-ca-dir", "", "保存并复用调试 CA 的绝对目录")
	deploymentOriginTLS := flag.Bool("deployment-origin-tls", false, "为回环部署源站签发最长 90 天的 HTTPS 证书")
	resetDatabase := flag.Bool("reset-deployed-database", false, "交互式归零当前部署的业务数据库 [fzf menu]")
	cutoverDatabase := flag.Bool("migrate-postgres-deployment", false, "迁移旧快照并登记 PostgreSQL 19 部署，不启动 HTTP 服务")
	flag.Parse()
	if *cutoverDatabase {
		if *resetDatabase || *certificateDirectory != "" || *deploymentOriginTLS || *privateIP != "" || *rootDirectory != "" || flag.NArg() != 0 {
			fmt.Fprintln(os.Stderr, "PostgreSQL 切换命令不能与证书或归零选项混用。")
			os.Exit(2)
		}
		if err := cutoverDeploymentDatabase(); err != nil {
			fmt.Fprintln(os.Stderr, err)
			os.Exit(1)
		}
		fmt.Println("已校验 PostgreSQL 19 数据并登记切换，未启动 HTTP 服务。")
		return
	}
	if *deploymentOriginTLS && (*certificateDirectory == "" || *rootDirectory == "" || *privateIP != "") {
		slog.Error("回环源站证书须提供 -prepare-debug-tls 与 -local-ca-dir，且不能指定局域网地址")
		os.Exit(2)
	}
	if *resetDatabase {
		if err := resetDeployment(); err != nil {
			fmt.Fprintln(os.Stderr, err)
			if errors.Is(err, platform.ErrDatabaseResetCanceled) || errors.Is(err, context.Canceled) {
				os.Exit(130)
			}
			os.Exit(1)
		}
		return
	}
	if *certificateDirectory != "" {
		if err := prepareDebugTLS(*certificateDirectory, *privateIP, *rootDirectory, *deploymentOriginTLS); err != nil {
			slog.Error("无法准备本地调试证书", "error", err)
			os.Exit(1)
		}
		return
	}
	if err := run(); err != nil {
		slog.Error("server stopped", "error", err)
		os.Exit(1)
	}
}

func cutoverDeploymentDatabase() error {
	dataDir := os.Getenv("DATA_DIR")
	if !filepath.IsAbs(dataDir) {
		return errors.New("PostgreSQL 切换须以 DATA_DIR 指定实际数据目录的绝对路径")
	}
	signalContext, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM, syscall.SIGHUP)
	defer stop()
	ctx, cancel := context.WithTimeout(signalContext, 5*time.Minute)
	defer cancel()
	store, err := platform.OpenDeploymentPostgres(ctx, os.Getenv("DATABASE_URL"), dataDir, "persistent")
	if err != nil {
		return err
	}
	store.Close()
	return nil
}

func resetDeployment() error {
	info, err := os.Stdin.Stat()
	if err != nil || info.Mode()&os.ModeCharDevice == 0 {
		return errors.New("数据库数据归零需要在交互式终端运行")
	}
	root, err := os.Getwd()
	if err != nil {
		return err
	}
	ctx, cancel := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM, syscall.SIGHUP)
	defer cancel()
	return platform.ResetDeployedDatabase(ctx, root, os.Getenv("ACADEMIC_RESET_DESKTOP"), os.Getenv("ACADEMIC_RESET_PATH_BASE"), os.Stdin, os.Stdout)
}

func run() error {
	c, err := platform.LoadConfig()
	if err != nil {
		return err
	}
	var tlsConfig *tls.Config
	var loopback *tls.Certificate
	if c.LocalTLSCert != "" {
		pair, err := tls.LoadX509KeyPair(c.LocalTLSCert, c.LocalTLSKey)
		if err != nil {
			return err
		}
		tlsConfig = &tls.Config{MinVersion: tls.VersionTLS12, Certificates: []tls.Certificate{pair}}
		if c.LANDebugHTTPS {
			loopback, err = loadLoopbackTLS(c.LocalTLSCert, c.LocalTLSKey, pair.Leaf)
			if err != nil {
				return err
			}
		}
	}
	var store platform.Store
	storageMode := c.DeploymentStorage
	if storageMode == "" && (c.Environment == "production" || c.DatabaseURL != "") {
		storageMode = "persistent"
	}
	startupTimeout := 15 * time.Second
	if storageMode == "registered-isolated" && runtime.GOOS == "darwin" {
		startupTimeout = 60 * time.Second
	}
	ctx, cancel := context.WithTimeout(context.Background(), startupTimeout)
	defer cancel()
	switch storageMode {
	case "registered-isolated":
		store, err = platform.OpenRegisteredDeploymentDebugPostgres(ctx, c.DebugPostgresRoot)
	case "":
		store, err = platform.OpenFileStore(c.DataDir)
	default:
		store, err = platform.OpenDeploymentPostgres(ctx, c.DatabaseURL, c.DataDir, storageMode)
	}
	if err != nil {
		return err
	}
	defer store.Close()
	engine := platform.NewEngine(store)
	api := platform.NewAPI(engine, c)
	maintenance, stopMaintenance := context.WithCancel(context.Background())
	maintenanceDone := make(chan struct{})
	go func() {
		defer close(maintenanceDone)
		engine.RunShopMaintenance(maintenance)
	}()
	defer func() {
		stopMaintenance()
		<-maintenanceDone
	}()
	server := &http.Server{Addr: c.Listen, Handler: api, TLSConfig: tlsConfig, ReadHeaderTimeout: 5 * time.Second, ReadTimeout: 30 * time.Second, WriteTimeout: 30 * time.Second, IdleTimeout: 60 * time.Second, MaxHeaderBytes: 32 << 10}
	done := make(chan os.Signal, 1)
	signal.Notify(done, os.Interrupt, syscall.SIGTERM, syscall.SIGHUP)
	defer signal.Stop(done)
	shutdownDone := make(chan struct{})
	go func() {
		defer close(shutdownDone)
		<-done
		shutdown, cancel := context.WithTimeout(context.Background(), 10*time.Second)
		defer cancel()
		_ = server.Shutdown(shutdown)
	}()
	slog.Info("academic service starting", "listen", c.Listen, "environment", c.Environment, "storage_postgres", c.DatabaseURL != "", "payment_mode", c.PaymentMode, "demo_mode", c.DemoMode)
	if c.Environment != "production" {
		slog.Warn("development sample identities enabled; configure passwords before production")
	}
	if tlsConfig == nil {
		err = server.ListenAndServe()
	} else if loopback != nil {
		err = serveLANDebug(server, loopback)
	} else {
		err = server.ListenAndServeTLS("", "")
	}
	if errors.Is(err, http.ErrServerClosed) {
		// Keep the data lock until in-flight HTTP requests finish shutting down.
		<-shutdownDone
		return nil
	}
	return err
}

// 两个地址共用同一份业务、登录会话和 Shutdown。任一端口冲突时均不发布服务。
func serveLANDebug(server *http.Server, loopback *tls.Certificate) error {
	lan, err := net.Listen("tcp", server.Addr)
	if err != nil {
		return err
	}
	defer lan.Close()
	_, port, err := net.SplitHostPort(lan.Addr().String())
	if err != nil {
		return err
	}
	local, err := net.Listen("tcp4", net.JoinHostPort("127.0.0.1", port))
	if err != nil {
		return fmt.Errorf("无法监听本机浏览器入口：%w", err)
	}
	defer local.Close()

	// 直连 IP 通常没有 SNI，按实际接收连接的本地地址选证书。
	lanPair := &server.TLSConfig.Certificates[0]
	server.TLSConfig.Certificates = nil
	server.TLSConfig.GetCertificate = func(hello *tls.ClientHelloInfo) (*tls.Certificate, error) {
		if hello.Conn.LocalAddr().String() == local.Addr().String() {
			return loopback, nil
		}
		return lanPair, nil
	}
	results := make(chan error, 2)
	go func() { results <- server.ServeTLS(lan, "", "") }()
	go func() { results <- server.ServeTLS(local, "", "") }()
	err = <-results
	if !errors.Is(err, http.ErrServerClosed) {
		_ = server.Close()
	}
	<-results
	return err
}
