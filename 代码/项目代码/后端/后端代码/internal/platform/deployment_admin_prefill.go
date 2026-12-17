// Created by Jobs on 2026年12月12日，星期六.
package platform

import (
	"bytes"
	"crypto/rand"
	"crypto/subtle"
	"encoding/hex"
	"fmt"
	"io"
	"net"
	"net/http"
	"strconv"
	"strings"
	"sync"
	"time"
)

const (
	debugAdminPrefillRoute    = "/api/v1/deployment/admin-prefill"
	debugCustomerPrefillRoute = "/api/v1/deployment/customer-prefill"
)

type adminPageTicket struct {
	origin  string
	expires time.Time
}

// 每个入口独立持有菜单和页面票据。账号由服务端绑定，兑换时不接受客户端指定角色。
type deploymentPrefill struct {
	account, prefix, password string
	mu                        sync.Mutex
	key                       string
	ticket                    string
	origin                    string
	expires                   time.Time
	pages                     map[string]adminPageTicket
	publicDemo                bool
}

func newDeploymentPrefill(c Config, account, prefix, password string) *deploymentPrefill {
	p := &deploymentPrefill{account: account, prefix: prefix, password: password}
	if c.Environment == "debug" && validPrefillSecret(c.DebugAdminPrefillKey) {
		p.key = c.DebugAdminPrefillKey
	}
	// 单项目调试沿用 production 运行参数，必须同时核实显式测试开关和实际部署模式。
	if c.DeploymentAdminPrefill && (c.Environment == "debug" || c.DemoMode || (c.LANDebugHTTPS && c.PaymentMode == "mock")) {
		p.pages = make(map[string]adminPageTicket)
		// 只有已公开演示账号的隔离 Demo 可以从临时域名直接预填。
		p.publicDemo = c.DemoMode && (c.DeploymentStorage == "isolated" || c.DeploymentStorage == "registered-isolated")
	}
	if p.key == "" && p.pages == nil {
		return nil
	}
	return p
}

func validPrefillSecret(secret string) bool {
	if len(secret) != 64 {
		return false
	}
	_, err := hex.DecodeString(secret)
	return err == nil
}

func prefillTicket() string {
	var secret [32]byte
	rand.Read(secret[:])
	return hex.EncodeToString(secret[:])
}

// 不依据 Host 或转发头推断本机身份。签发与兑换都核对实际监听端、直连对端和浏览器地址。
func (p *deploymentPrefill) allowsPage(r *http.Request) bool {
	if r.TLS == nil || p.pages == nil {
		return false
	}
	origin, valid := parseCORSOrigin("https://"+r.Host, false)
	if !valid {
		return false
	}
	if p.publicDemo {
		return true
	}
	local, ok := r.Context().Value(http.LocalAddrContextKey).(*net.TCPAddr)
	peer, _, err := net.SplitHostPort(r.RemoteAddr)
	if !ok || !local.IP.IsLoopback() || err != nil || !net.ParseIP(peer).IsLoopback() {
		return false
	}
	port := origin.Port()
	if port == "" {
		port = "443"
	}
	if port != strconv.Itoa(local.Port) || (!strings.EqualFold(origin.Hostname(), "localhost") && !local.IP.Equal(net.ParseIP(origin.Hostname()))) {
		return false
	}
	for name := range r.Header {
		if name == "Forwarded" || strings.HasPrefix(name, "X-Forwarded-") || name == "X-Real-Ip" || strings.HasPrefix(name, "Cf-") {
			return false
		}
	}
	return true
}

// 只改写本次顶层导航的内存响应。两端读取后立即删除标记，保留业务路由及运行菜单票据。
func (p *deploymentPrefill) serveLoginPage(w http.ResponseWriter, r *http.Request, file io.ReaderAt, size int64) bool {
	if r.URL.Path != p.prefix || p.password == "" || r.URL.RawQuery != "" || r.Header.Get("Sec-Fetch-Dest") != "document" ||
		r.Header.Get("Sec-Fetch-Mode") != "navigate" || r.Header.Get("Range") != "" || !p.allowsPage(r) {
		return false
	}
	if site := r.Header.Get("Sec-Fetch-Site"); site != "none" && site != "same-origin" {
		return false
	}
	if origin := r.Header.Get("Origin"); origin != "" && origin != "https://"+r.Host {
		return false
	}
	if size <= 0 || size > 1<<20 {
		return false
	}
	html := make([]byte, size)
	if _, err := file.ReadAt(html, 0); err != nil {
		return false
	}
	start := bytes.Index(html, []byte("<script"))
	flutter := bytes.Contains(html, []byte("flutter_bootstrap.js"))
	if start < 0 || !flutter && (p.account != "customer" || !bytes.Contains(html, []byte(`src="shop.js"`))) {
		return false
	}
	token := p.newPageTicket("https://" + r.Host)
	if token == "" {
		return false
	}
	w.Header().Set("Content-Type", "text/html; charset=utf-8")
	w.Header().Set("Content-Security-Policy", "frame-ancestors 'none'")
	w.Header().Set("X-Frame-Options", "DENY")
	w.Write(html[:start])
	fmt.Fprintf(w, `<meta name="academic-%s-prefill" content="%s">`, p.account, token)
	w.Write(html[start:])
	return true
}

// 多个标签页各自领取，互不挤掉运行菜单的单次票据。
func (p *deploymentPrefill) newPageTicket(origin string) string {
	p.mu.Lock()
	defer p.mu.Unlock()
	now := time.Now()
	for key, ticket := range p.pages {
		if !now.Before(ticket.expires) {
			delete(p.pages, key)
		}
	}
	if len(p.pages) >= 64 {
		return ""
	}
	token := prefillTicket()
	p.pages[token] = adminPageTicket{origin: origin, expires: now.Add(time.Minute)}
	return token
}

func (prefill *deploymentPrefill) serve(w http.ResponseWriter, r *http.Request) {
	if prefill == nil || prefill.password == "" || r.Method != http.MethodPost || r.TLS == nil {
		http.NotFound(w, r)
		return
	}

	prefill.mu.Lock()
	defer prefill.mu.Unlock()
	origin := r.Header.Get("Origin")
	token, hasBearer := strings.CutPrefix(r.Header.Get("Authorization"), "Bearer ")
	if !hasBearer || !validPrefillSecret(token) {
		http.NotFound(w, r)
		return
	}

	if strings.HasSuffix(r.URL.Path, "/issue") {
		if prefill.key == "" || subtle.ConstantTimeCompare([]byte(token), []byte(prefill.key)) != 1 || origin != "" {
			http.NotFound(w, r)
			return
		}
		requestedOrigin := r.Header.Get("X-Academic-Admin-Origin")
		if _, valid := parseCORSOrigin(requestedOrigin, false); !valid {
			http.NotFound(w, r)
			return
		}
		prefill.ticket = prefillTicket()
		prefill.origin = requestedOrigin
		prefill.expires = time.Now().Add(5 * time.Minute)
		respond(w, http.StatusOK, map[string]string{"ticket": prefill.ticket})
		return
	}

	if origin != "https://"+r.Host {
		http.NotFound(w, r)
		return
	}
	if page, ok := prefill.pages[token]; ok && origin == page.origin && time.Now().Before(page.expires) && prefill.allowsPage(r) {
		delete(prefill.pages, token)
	} else if origin == prefill.origin && time.Now().Before(prefill.expires) && subtle.ConstantTimeCompare([]byte(token), []byte(prefill.ticket)) == 1 {
		prefill.ticket = ""
	} else {
		http.NotFound(w, r)
		return
	}
	respond(w, http.StatusOK, map[string]string{"account": prefill.account, "password": prefill.password})
}
