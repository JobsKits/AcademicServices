// Created by Jobs on 2026年11月27日，星期五.
package main

import (
	"crypto/ecdsa"
	"crypto/elliptic"
	"crypto/rand"
	"crypto/tls"
	"crypto/x509"
	"crypto/x509/pkix"
	"encoding/pem"
	"errors"
	"fmt"
	"math/big"
	"net"
	"os"
	"path/filepath"
	"runtime"
	"time"
)

const (
	debugServerName          = "Academic Services Debug Server"
	debugRootName            = "Academic Services Debug Root"
	debugServerLifetime      = 24 * time.Hour
	deploymentOriginLifetime = 90 * 24 * time.Hour
)

func prepareDebugTLS(directory, address, rootDirectory string, deploymentOrigin bool) error {
	if !filepath.IsAbs(directory) {
		return errors.New("调试证书须使用新的绝对会话目录")
	}
	if rootDirectory != "" && (!filepath.IsAbs(rootDirectory) || filepath.Clean(rootDirectory) == filepath.Clean(directory)) {
		return errors.New("调试CA须使用独立的绝对目录")
	}
	loopback := []net.IP{net.IPv4(127, 0, 0, 1), net.IPv6loopback}
	addresses := loopback
	lifetime := debugServerLifetime
	if deploymentOrigin {
		lifetime = deploymentOriginLifetime
	}
	if address != "" {
		ip := net.ParseIP(address)
		if ip.To4() == nil || !ip.IsPrivate() {
			return errors.New("局域网证书须使用私有IPv4")
		}
		addresses = append(addresses, ip.To4())
	}
	now := time.Now()
	root, rootKey, err := debugRoot(rootDirectory, now)
	if err != nil {
		return err
	}
	serverKey, err := ecdsa.GenerateKey(elliptic.P256(), rand.Reader)
	if err != nil {
		return err
	}
	serverSerial, err := debugCertificateSerial()
	if err != nil {
		return err
	}
	expires := now.Add(lifetime)
	if root.NotAfter.Before(expires) {
		expires = root.NotAfter
	}
	server := x509.Certificate{
		SerialNumber: serverSerial, Subject: pkix.Name{CommonName: debugServerName},
		DNSNames: []string{"localhost"}, IPAddresses: addresses,
		NotBefore: now.Add(-time.Minute), NotAfter: expires, BasicConstraintsValid: true,
		KeyUsage: x509.KeyUsageDigitalSignature, ExtKeyUsage: []x509.ExtKeyUsage{x509.ExtKeyUsageServerAuth},
	}
	serverDER, err := x509.CreateCertificate(rand.Reader, &server, root, &serverKey.PublicKey, rootKey)
	if err != nil {
		return err
	}
	keyDER, err := x509.MarshalPKCS8PrivateKey(serverKey)
	if err != nil {
		return err
	}
	files := []debugCertificateFile{
		{"root-ca.cer", root.Raw},
		{"root-ca.pem", pem.EncodeToMemory(&pem.Block{Type: "CERTIFICATE", Bytes: root.Raw})},
		{"server.pem", pem.EncodeToMemory(&pem.Block{Type: "CERTIFICATE", Bytes: serverDER})},
		{"server.key", pem.EncodeToMemory(&pem.Block{Type: "PRIVATE KEY", Bytes: keyDER})},
	}
	if address != "" {
		// 浏览器可把调试 CA 的信任限制在回环地址，第二张叶证书不能携带私网 SAN。
		server.SerialNumber, err = debugCertificateSerial()
		if err != nil {
			return err
		}
		server.IPAddresses = loopback
		der, err := x509.CreateCertificate(rand.Reader, &server, root, &serverKey.PublicKey, rootKey)
		if err != nil {
			return err
		}
		files = append(files, debugCertificateFile{"loopback.pem", pem.EncodeToMemory(&pem.Block{Type: "CERTIFICATE", Bytes: der})})
	}
	return writeDebugCertificateDirectory(directory, files)
}

// 保留旧版和外部证书的单监听行为。只有同一会话密钥的专用证书才能启用回环入口。
func loadLoopbackTLS(certPath, keyPath string, server *x509.Certificate) (*tls.Certificate, error) {
	directory := filepath.Dir(certPath)
	if server == nil || server.Subject.CommonName != debugServerName || server.Issuer.CommonName != debugRootName ||
		filepath.Base(certPath) != "server.pem" || filepath.Clean(keyPath) != filepath.Join(directory, "server.key") {
		return nil, nil
	}
	path := filepath.Join(directory, "loopback.pem")
	info, err := os.Lstat(path)
	if errors.Is(err, os.ErrNotExist) {
		return nil, nil
	}
	if err != nil {
		return nil, err
	}
	if !info.Mode().IsRegular() {
		return nil, errors.New("本机浏览器证书必须是普通文件")
	}
	pair, err := tls.LoadX509KeyPair(path, keyPath)
	if err != nil {
		return nil, fmt.Errorf("无法装载本机浏览器证书：%w", err)
	}
	leaf := pair.Leaf
	if leaf == nil || leaf.Subject.CommonName != debugServerName || leaf.Issuer.CommonName != debugRootName ||
		len(leaf.DNSNames) != 1 || leaf.DNSNames[0] != "localhost" || len(leaf.IPAddresses) != 2 ||
		leaf.VerifyHostname("127.0.0.1") != nil || leaf.VerifyHostname("::1") != nil {
		return nil, errors.New("本机浏览器证书须仅包含 localhost、127.0.0.1 和 ::1")
	}
	return &pair, nil
}

func debugRoot(directory string, now time.Time) (*x509.Certificate, *ecdsa.PrivateKey, error) {
	lifetime := 48 * time.Hour
	if directory != "" {
		if _, err := os.Lstat(directory); err == nil {
			return loadDebugRoot(directory, now)
		} else if !errors.Is(err, os.ErrNotExist) {
			return nil, nil, err
		}
		lifetime = 365 * 24 * time.Hour
	}
	rootKey, err := ecdsa.GenerateKey(elliptic.P256(), rand.Reader)
	if err != nil {
		return nil, nil, err
	}
	serial, err := debugCertificateSerial()
	if err != nil {
		return nil, nil, err
	}
	root := x509.Certificate{
		SerialNumber: serial, Subject: pkix.Name{CommonName: debugRootName},
		NotBefore: now.Add(-time.Minute), NotAfter: now.Add(lifetime),
		BasicConstraintsValid: true, IsCA: true, MaxPathLenZero: true,
		KeyUsage:                    x509.KeyUsageCertSign | x509.KeyUsageCRLSign,
		PermittedDNSDomainsCritical: true,
		PermittedDNSDomains:         []string{"localhost"},
		PermittedIPRanges: []*net.IPNet{
			{IP: net.IPv4(127, 0, 0, 1).To4(), Mask: net.CIDRMask(32, 32)},
			{IP: net.IPv6loopback, Mask: net.CIDRMask(128, 128)},
			{IP: net.IPv4(10, 0, 0, 0).To4(), Mask: net.CIDRMask(8, 32)},
			{IP: net.IPv4(172, 16, 0, 0).To4(), Mask: net.CIDRMask(12, 32)},
			{IP: net.IPv4(192, 168, 0, 0).To4(), Mask: net.CIDRMask(16, 32)},
		},
	}
	rootDER, err := x509.CreateCertificate(rand.Reader, &root, &root, &rootKey.PublicKey, rootKey)
	if err != nil {
		return nil, nil, err
	}
	certificate, err := x509.ParseCertificate(rootDER)
	if err != nil {
		return nil, nil, err
	}
	if directory != "" {
		keyDER, err := x509.MarshalPKCS8PrivateKey(rootKey)
		if err != nil {
			return nil, nil, err
		}
		if err := writeDebugCertificateDirectory(directory, []debugCertificateFile{
			{"root-ca.pem", pem.EncodeToMemory(&pem.Block{Type: "CERTIFICATE", Bytes: rootDER})},
			{"root-ca.key", pem.EncodeToMemory(&pem.Block{Type: "PRIVATE KEY", Bytes: keyDER})},
		}); err != nil {
			return nil, nil, err
		}
	}
	return certificate, rootKey, nil
}

func loadDebugRoot(directory string, now time.Time) (*x509.Certificate, *ecdsa.PrivateKey, error) {
	certPath := filepath.Join(directory, "root-ca.pem")
	keyPath := filepath.Join(directory, "root-ca.key")
	for _, path := range []string{directory, certPath, keyPath} {
		info, err := os.Lstat(path)
		if err != nil {
			return nil, nil, fmt.Errorf("调试CA材料不完整：%w", err)
		}
		if (path == directory && !info.IsDir()) || (path != directory && !info.Mode().IsRegular()) ||
			(runtime.GOOS != "windows" && info.Mode().Perm()&0077 != 0) {
			return nil, nil, fmt.Errorf("调试CA材料类型或权限异常：%s", path)
		}
	}
	pair, err := tls.LoadX509KeyPair(certPath, keyPath)
	if err != nil {
		return nil, nil, fmt.Errorf("无法装载既有调试CA：%w", err)
	}
	root, err := x509.ParseCertificate(pair.Certificate[0])
	if err != nil {
		return nil, nil, err
	}
	rootKey, ok := pair.PrivateKey.(*ecdsa.PrivateKey)
	if !ok || !root.IsCA || root.CheckSignatureFrom(root) != nil || now.Before(root.NotBefore) || now.Add(debugServerLifetime).After(root.NotAfter) {
		return nil, nil, errors.New("既有调试CA无效或剩余有效期不足一天，请核对后轮换")
	}
	return root, rootKey, nil
}

func debugCertificateSerial() (*big.Int, error) {
	serial, err := rand.Int(rand.Reader, new(big.Int).Lsh(big.NewInt(1), 127))
	if err != nil {
		return nil, err
	}
	return serial.Add(serial, big.NewInt(1)), nil
}

type debugCertificateFile struct {
	name string
	data []byte
}

// Publish the full pair together so a failed write never leaves a half-created CA.
func writeDebugCertificateDirectory(directory string, files []debugCertificateFile) error {
	if _, err := os.Lstat(directory); err == nil {
		return fmt.Errorf("调试证书目录已存在：%s", directory)
	} else if !errors.Is(err, os.ErrNotExist) {
		return err
	}
	staging, err := os.MkdirTemp(filepath.Dir(directory), ".academic-tls-")
	if err != nil {
		return err
	}
	defer os.RemoveAll(staging)
	for _, material := range files {
		if err := os.WriteFile(filepath.Join(staging, material.name), material.data, 0600); err != nil {
			return err
		}
	}
	return os.Rename(staging, directory)
}
