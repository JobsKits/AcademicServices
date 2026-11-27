// Created by Jobs on 2026年10月30日，星期五.
package main

import (
	"context"
	"crypto/tls"
	"errors"
	"flag"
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
	flag.Parse()
	if *certificateDirectory != "" {
		if err := prepareDebugTLS(*certificateDirectory, *privateIP, *rootDirectory); err != nil {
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
