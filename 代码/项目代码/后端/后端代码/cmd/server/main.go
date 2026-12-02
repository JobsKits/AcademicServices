// Created by Jobs on 2026年10月30日，星期五.
package main

import (
	"context"
	"crypto/tls"
	"errors"
	"flag"
	"fmt"
	"log/slog"
	"net/http"
	"os"
	"os/signal"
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
	flag.Parse()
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
	if c.LocalTLSCert != "" {
		pair, err := tls.LoadX509KeyPair(c.LocalTLSCert, c.LocalTLSKey)
		if err != nil {
			return err
		}
		tlsConfig = &tls.Config{MinVersion: tls.VersionTLS12, Certificates: []tls.Certificate{pair}}
	}
	var store platform.Store
	ctx, cancel := context.WithTimeout(context.Background(), 15*time.Second)
	defer cancel()
	if c.DatabaseURL != "" {
		store, err = platform.OpenPGStore(ctx, c.DatabaseURL)
	} else {
		store, err = platform.OpenFileStore(c.DataDir)
	}
	if err != nil {
		return err
	}
	defer store.Close()
	api := platform.NewAPI(platform.NewEngine(store), c)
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
	slog.Info("academic service ready", "listen", c.Listen, "environment", c.Environment, "storage_postgres", c.DatabaseURL != "", "payment_mode", c.PaymentMode, "demo_mode", c.DemoMode)
	if c.Environment != "production" {
		slog.Warn("development sample identities enabled; configure passwords before production")
	}
	if tlsConfig == nil {
		err = server.ListenAndServe()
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
