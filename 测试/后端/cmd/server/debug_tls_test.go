// Created by Jobs on 2026年12月13日，星期日.
package main

import (
	"context"
	"crypto/tls"
	"crypto/x509"
	"encoding/json"
	"errors"
	"net"
	"net/http"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"academic.local/platform/internal/platform"
)

func TestBrowserCertificateScope(t *testing.T) {
	for _, address := range []string{"", "192.168.1.15"} {
		dir := filepath.Join(t.TempDir(), "certs")
		if err := prepareDebugTLS(dir, address, "", false); err != nil {
			t.Fatal(err)
		}
		certPath, keyPath := filepath.Join(dir, "server.pem"), filepath.Join(dir, "server.key")
		lan, err := tls.LoadX509KeyPair(certPath, keyPath)
		if err != nil {
			t.Fatal(err)
		}
		pair, err := loadLoopbackTLS(certPath, keyPath, lan.Leaf)
		if err != nil || (pair != nil) != (address != "") {
			t.Fatalf("unexpected browser certificate for %q: %v", address, err)
		}
		if address == "" {
			continue
		}
		if browser, err := loadLoopbackTLS(certPath, dir+"//server.key", lan.Leaf); err != nil || browser == nil {
			t.Fatal("a redundant separator in the session path disabled the browser listener")
		}
		if foreign, err := loadLoopbackTLS(certPath, keyPath, &x509.Certificate{}); err != nil || foreign != nil {
			t.Fatal("custom TLS configuration enabled another listener")
		}
		browserPath := filepath.Join(dir, "loopback.pem")
		if err := os.Remove(browserPath); err != nil {
			t.Fatal(err)
		}
		if legacy, err := loadLoopbackTLS(certPath, keyPath, lan.Leaf); err != nil || legacy != nil {
			t.Fatal("legacy LAN-only configuration should remain supported")
		}
		data, err := os.ReadFile(certPath)
		if err != nil {
			t.Fatal(err)
		}
		if err := os.WriteFile(browserPath, data, 0600); err != nil {
			t.Fatal(err)
		}
		if _, err := loadLoopbackTLS(certPath, keyPath, lan.Leaf); err == nil {
			t.Fatal("LAN certificate accepted on constrained browser listener")
		}
	}
}

func TestLANDebugHTTPSAndSharedAdminTicket(t *testing.T) {
	const lanIP = "192.168.1.15"
	dir := filepath.Join(t.TempDir(), "tls")
	if err := prepareDebugTLS(dir, lanIP, "", false); err != nil {
		t.Fatal(err)
	}
	certPath, keyPath := filepath.Join(dir, "server.pem"), filepath.Join(dir, "server.key")
	lan, err := tls.LoadX509KeyPair(certPath, keyPath)
	if err != nil {
		t.Fatal(err)
	}
	browser, err := loadLoopbackTLS(certPath, keyPath, lan.Leaf)
	if err != nil || browser == nil {
		t.Fatalf("missing loopback certificate: %v", err)
	}
	roots := x509.NewCertPool()
	ca, err := os.ReadFile(filepath.Join(dir, "root-ca.pem"))
	if err != nil || !roots.AppendCertsFromPEM(ca) {
		t.Fatalf("cannot read test root: %v", err)
	}
	// 以 IPv6 回环模拟另一张网卡，整个测试不对同网设备开放。
	reserved, err := net.Listen("tcp4", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	defer reserved.Close()
	_, port, _ := net.SplitHostPort(reserved.Addr().String())
	addr := net.JoinHostPort("::1", port)
	probe, err := net.Listen("tcp6", addr)
	if err != nil {
		t.Skipf("IPv6 loopback unavailable: %v", err)
	}
	probe.Close()
	if err := serveLANDebug(&http.Server{Addr: addr}, browser); err == nil || !strings.Contains(err.Error(), "本机浏览器入口") {
		t.Fatalf("occupied loopback port did not prevent startup: %v", err)
	}
	reserved.Close()
	key := strings.Repeat("a1", 32)
	web := t.TempDir()
	if err := os.WriteFile(filepath.Join(web, "index.html"), []byte("fixture"), 0600); err != nil {
		t.Fatal(err)
	}
	api := platform.NewAPI(platform.NewEngine(platform.NewMemoryStore()), platform.Config{
		Environment: "debug", LANDebugHTTPS: true, AdminStaticDir: web, ClientStaticDir: web,
		DebugAdminPrefillKey: key, AdminPassword: "test-admin", CustomerPassword: "test-customer",
	})
	server := &http.Server{Addr: addr, Handler: api, TLSConfig: &tls.Config{
		MinVersion: tls.VersionTLS12, Certificates: []tls.Certificate{lan},
	}}
	done := make(chan error, 1)
	go func() { done <- serveLANDebug(server, browser) }()
	defer server.Close()
	client := &http.Client{Timeout: 2 * time.Second, Transport: &http.Transport{
		TLSClientConfig: &tls.Config{RootCAs: roots}, DisableKeepAlives: true,
	}}
	lanURL, localURL := "https://"+addr, "https://127.0.0.1:"+port
	deadline := time.Now().Add(3 * time.Second)
	for _, base := range []string{lanURL, localURL} {
		for _, route := range []string{"/healthz", "/client/", "/admin/"} {
			res, err := client.Get(base + route)
			for err != nil && time.Now().Before(deadline) {
				time.Sleep(10 * time.Millisecond)
				res, err = client.Get(base + route)
			}
			if err != nil {
				t.Fatal(err)
			}
			res.Body.Close()
			leaf := res.TLS.PeerCertificates[0]
			if res.StatusCode != 200 || (leaf.VerifyHostname(lanIP) == nil) != (base == lanURL) {
				t.Fatalf("wrong certificate or response from %s%s: %d", base, route, res.StatusCode)
			}
		}
	}

	const route = "/api/v1/deployment/admin-prefill"
	post := func(url, token, header string) string {
		t.Helper()
		req, err := http.NewRequest(http.MethodPost, url, nil)
		if err != nil {
			t.Fatal(err)
		}
		req.Header.Set("Authorization", "Bearer "+token)
		req.Header.Set(header, localURL)
		res, err := client.Do(req)
		if err != nil {
			t.Fatal(err)
		}
		defer res.Body.Close()
		var body map[string]string
		if res.StatusCode != http.StatusOK || json.NewDecoder(res.Body).Decode(&body) != nil {
			t.Fatalf("admin prefill failed: HTTP %d", res.StatusCode)
		}
		return body["ticket"]
	}
	ticket := post(lanURL+route+"/issue", key, "X-Academic-Admin-Origin")
	post(localURL+route, ticket, "Origin")

	ctx, cancel := context.WithTimeout(t.Context(), 3*time.Second)
	defer cancel()
	if err := server.Shutdown(ctx); err != nil {
		t.Fatal(err)
	}
	select {
	case err := <-done:
		if !errors.Is(err, http.ErrServerClosed) {
			t.Fatal(err)
		}
	case <-ctx.Done():
		t.Fatal("both listeners must stop with one shutdown")
	}
}
