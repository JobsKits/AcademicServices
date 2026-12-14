// Created by Jobs on 2026年11月29日，星期日.
package platform

import (
	"bufio"
	"context"
	"crypto/ecdsa"
	"crypto/elliptic"
	"crypto/rand"
	"crypto/tls"
	"crypto/x509"
	"encoding/base64"
	"fmt"
	"io"
	"math/big"
	"net"
	"net/textproto"
	"strings"
	"testing"
	"time"
)

func TestSMTPVerificationOverTLS(t *testing.T) {
	cert, roots := smtpFixtureCertificate(t)
	for _, mode := range []string{"starttls", "implicit", "no-tls"} {
		t.Run(mode, func(t *testing.T) {
			listener, err := net.Listen("tcp", "127.0.0.1:0")
			if err != nil {
				t.Fatal(err)
			}
			defer listener.Close()
			result := make(chan error, 1)
			go func() {
				conn, err := listener.Accept()
				if err != nil {
					result <- err
					return
				}
				defer conn.Close()
				_ = conn.SetDeadline(time.Now().Add(4 * time.Second))
				result <- serveSMTPFixture(conn, cert, mode)
			}()
			host, port, _ := net.SplitHostPort(listener.Addr().String())
			config := Config{
				SMTPHost: host, SMTPPort: port, SMTPTLSMode: mode,
				SMTPFrom: "知序 <sender@example.test>", SMTPUsername: "fixture-user", SMTPPassword: "fixture-password",
			}
			ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
			defer cancel()
			err = sendSMTPVerification(ctx, config, &tls.Config{ServerName: host, RootCAs: roots, MinVersion: tls.VersionTLS12}, "reader@example.test", "register", "123456")
			if mode == "no-tls" {
				if err == nil || !strings.Contains(err.Error(), "requires TLS") {
					t.Fatalf("unencrypted transport not rejected: %v", err)
				}
			} else if err != nil {
				t.Fatal(err)
			}
			select {
			case err := <-result:
				if err != nil {
					t.Fatal(err)
				}
			case <-ctx.Done():
				t.Fatal(ctx.Err())
			}
		})
	}
}

func TestSMTPConfigurationDefaultsAndValidation(t *testing.T) {
	t.Setenv("APP_ENV", "test")
	t.Setenv("DEMO_MODE", "0")
	t.Setenv("LAN_DEBUG_HTTPS", "0")
	t.Setenv("LAN_DEBUG_HTTP", "0")
	t.Setenv("SMTP_HOST", "mail.example.test")
	t.Setenv("SMTP_FROM", "sender@example.test")
	t.Setenv("SMTP_USERNAME", "")
	t.Setenv("SMTP_PASSWORD", "")
	t.Setenv("SMTP_PORT", "")
	t.Setenv("SMTP_TLS_MODE", "starttls")
	config, err := LoadConfig()
	if err != nil || config.SMTPPort != "587" {
		t.Fatal("STARTTLS configuration", err)
	}
	t.Setenv("SMTP_TLS_MODE", "implicit")
	config, err = LoadConfig()
	if err != nil || config.SMTPPort != "465" {
		t.Fatal("implicit TLS configuration", err)
	}
	t.Setenv("SMTP_PORT", "65536")
	if _, err = LoadConfig(); err == nil || !strings.Contains(err.Error(), "SMTP_PORT") {
		t.Fatal("invalid SMTP port accepted", err)
	}
	t.Setenv("SMTP_PORT", "2525")
	t.Setenv("SMTP_USERNAME", "fixture-user")
	if _, err = LoadConfig(); err == nil || !strings.Contains(err.Error(), "SMTP_PASSWORD") {
		t.Fatal("incomplete credentials accepted", err)
	}
	t.Setenv("SMTP_PASSWORD", "fixture-password")
	t.Setenv("SMTP_FROM", "not-an-address")
	if _, err = LoadConfig(); err == nil || !strings.Contains(err.Error(), "SMTP_FROM") {
		t.Fatal("invalid sender accepted", err)
	}
}

func TestJointDebugSMTPRequiresExplicitOptIn(t *testing.T) {
	for name, value := range map[string]string{
		"APP_ENV": "debug", "DEMO_MODE": "0", "PAYMENT_MODE": "manual",
		"DATABASE_URL": "postgres://127.0.0.1/academic_debug_fixture", "ACADEMIC_DEPLOYMENT_STORAGE": "isolated",
		"DATA_DIR": t.TempDir(), "SHOP_PAYMENT_QR": "",
		"LISTEN_ADDR": "127.0.0.1:8080", "LOCAL_TLS_CERT": "fixture-cert", "LOCAL_TLS_KEY": "fixture-key",
		"LAN_DEBUG_HTTP": "0", "LAN_DEBUG_HTTPS": "0", "CORS_ORIGINS": "",
		"JOBS_IM_BASE_URL": "https://127.0.0.1:8787", "JOBS_IM_HOST_CHAT_TOKEN": strings.Repeat("a", 32), "JOBS_IM_CA_FILE": "",
		"ADMIN_PASSWORD": "debug-admin-password", "DEMO_CUSTOMER_PASSWORD": "debug-buyer-password",
		"SMTP_HOST": "mail.example.test", "SMTP_FROM": "sender@example.test", "SMTP_PORT": "", "SMTP_TLS_MODE": "implicit",
		"SMTP_USERNAME": "fixture-user", "SMTP_PASSWORD": "fixture-password",
	} {
		t.Setenv(name, value)
	}
	for _, value := range []string{"", "0", "true", "1"} {
		t.Setenv("ACADEMIC_DEBUG_SMTP", value)
		config, err := LoadConfig()
		if err != nil {
			t.Fatal(err)
		}
		if value == "1" {
			if config.SMTPHost != "mail.example.test" || config.SMTPPort != "465" {
				t.Fatal("explicit SMTP opt-in lost the configured endpoint")
			}
		} else if config.SMTPHost != "" {
			t.Fatalf("debug SMTP enabled without exact opt-in %q", value)
		}
	}
}

func smtpFixtureCertificate(t *testing.T) (tls.Certificate, *x509.CertPool) {
	t.Helper()
	key, err := ecdsa.GenerateKey(elliptic.P256(), rand.Reader)
	if err != nil {
		t.Fatal(err)
	}
	template := &x509.Certificate{
		SerialNumber: big.NewInt(1), NotBefore: time.Now().Add(-time.Minute), NotAfter: time.Now().Add(time.Hour),
		IPAddresses: []net.IP{net.IPv4(127, 0, 0, 1)}, ExtKeyUsage: []x509.ExtKeyUsage{x509.ExtKeyUsageServerAuth},
	}
	der, err := x509.CreateCertificate(rand.Reader, template, template, &key.PublicKey, key)
	if err != nil {
		t.Fatal(err)
	}
	root, err := x509.ParseCertificate(der)
	if err != nil {
		t.Fatal(err)
	}
	roots := x509.NewCertPool()
	roots.AddCert(root)
	return tls.Certificate{Certificate: [][]byte{der}, PrivateKey: key}, roots
}

func serveSMTPFixture(conn net.Conn, cert tls.Certificate, mode string) error {
	secured := mode == "implicit"
	serverTLS := &tls.Config{Certificates: []tls.Certificate{cert}, MinVersion: tls.VersionTLS12}
	if secured {
		conn = tls.Server(conn, serverTLS)
	}
	reader := textproto.NewReader(bufio.NewReader(conn))
	if _, err := fmt.Fprint(conn, "220 SMTP fixture\r\n"); err != nil {
		return err
	}
	gotData := false
	for {
		line, err := reader.ReadLine()
		if err != nil {
			if mode == "no-tls" && err == io.EOF {
				return nil
			}
			return err
		}
		var reply string
		switch {
		case strings.HasPrefix(line, "EHLO "):
			reply = "250-fixture\r\n250 AUTH PLAIN\r\n"
			if !secured && mode == "starttls" {
				reply = "250-fixture\r\n250 STARTTLS\r\n"
			}
		case line == "STARTTLS" && mode == "starttls" && !secured:
			if _, err := fmt.Fprint(conn, "220 start TLS\r\n"); err != nil {
				return err
			}
			conn = tls.Server(conn, serverTLS)
			reader = textproto.NewReader(bufio.NewReader(conn))
			secured = true
			continue
		case secured && line == "AUTH PLAIN "+base64.StdEncoding.EncodeToString([]byte("\x00fixture-user\x00fixture-password")):
			reply = "235 authenticated\r\n"
		case secured && (line == "MAIL FROM:<sender@example.test>" || line == "RCPT TO:<reader@example.test>"):
			reply = "250 OK\r\n"
		case secured && line == "DATA":
			if _, err := fmt.Fprint(conn, "354 awaiting message\r\n"); err != nil {
				return err
			}
			message, err := reader.ReadDotBytes()
			if err != nil {
				return err
			}
			gotData = strings.Contains(string(message), "To: reader@example.test") &&
				strings.Contains(string(message), "register verification code is 123456")
			reply = "250 queued\r\n"
		case line == "QUIT" && gotData:
			_, err := fmt.Fprint(conn, "221 goodbye\r\n")
			return err
		default:
			_, _ = fmt.Fprint(conn, "500 invalid fixture command\r\n")
			return fmt.Errorf("unexpected SMTP command or protection state")
		}
		if _, err := fmt.Fprint(conn, reply); err != nil {
			return err
		}
	}
}
