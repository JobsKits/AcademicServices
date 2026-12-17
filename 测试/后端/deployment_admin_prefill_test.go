// Created by Jobs on 2026年12月14日，星期一.
package platform

import (
	"context"
	"encoding/json"
	"io"
	"net"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"
)

const adminPageFixture = `<!doctype html><script src="flutter_bootstrap.js" async></script>`

func adminPageAPI(t *testing.T, config Config) *API {
	t.Helper()
	if config.AdminPassword == "" {
		config.AdminPassword = "fixture-admin"
	}
	if config.CustomerPassword == "" {
		config.CustomerPassword = "fixture-customer"
	}
	config.AdminStaticDir = t.TempDir()
	config.ClientStaticDir = config.AdminStaticDir
	if err := os.WriteFile(filepath.Join(config.AdminStaticDir, "index.html"), []byte(adminPageFixture), 0600); err != nil {
		t.Fatal(err)
	}
	return NewAPI(NewEngine(NewMemoryStore()), config)
}

func markAdminNavigation(r *http.Request, site string) {
	r.Header.Set("Sec-Fetch-Dest", "document")
	r.Header.Set("Sec-Fetch-Mode", "navigate")
	r.Header.Set("Sec-Fetch-Site", site)
}

func TestDeploymentAdminPrefillDirectRefreshAndLogin(t *testing.T) {
	const password = "fixture-current-admin"
	api := adminPageAPI(t, Config{Environment: "debug", AdminPassword: password, DeploymentAdminPrefill: true})
	server := httptest.NewTLSServer(api)
	defer server.Close()

	open := func(t *testing.T, site string) string {
		t.Helper()
		r, err := http.NewRequest(http.MethodGet, server.URL+"/admin/", nil)
		if err != nil {
			t.Fatal(err)
		}
		markAdminNavigation(r, site)
		resp, err := server.Client().Do(r)
		if err != nil {
			t.Fatal(err)
		}
		defer resp.Body.Close()
		body, err := io.ReadAll(resp.Body)
		if err != nil || resp.StatusCode != 200 || resp.Header.Get("Cache-Control") != "no-store" ||
			resp.Header.Get("X-Frame-Options") != "DENY" || resp.Header.Get("Referrer-Policy") != "no-referrer" {
			t.Fatal("unexpected admin document or caching policy")
		}
		html := string(body)
		_, tail, ok := strings.Cut(html, `<meta name="academic-admin-prefill" content="`)
		token, _, _ := strings.Cut(tail, `"`)
		if !ok || !validPrefillSecret(token) || strings.Contains(html, password) ||
			!strings.Contains(tail, "flutter_bootstrap.js") || strings.Contains(html, "location.hash") {
			t.Fatal("expected a temporary ticket before Flutter starts, without a password")
		}
		return token
	}

	// 两个仍打开的标签页可以按任意顺序兑换，刷新不应挤掉另一个页面。
	var first, refreshed string
	t.Run("parallel tabs", func(t *testing.T) {
		t.Run("direct", func(t *testing.T) {
			t.Parallel()
			first = open(t, "none")
		})
		t.Run("refresh", func(t *testing.T) {
			t.Parallel()
			refreshed = open(t, "same-origin")
		})
	})
	if first == refreshed || len(api.sessions) != 0 {
		t.Fatal("direct navigation reused a ticket or signed in")
	}
	redeem := func(token string, forwarded bool, expected int) map[string]string {
		t.Helper()
		r, err := http.NewRequest(http.MethodPost, server.URL+debugAdminPrefillRoute, nil)
		if err != nil {
			t.Fatal(err)
		}
		r.Header.Set("Origin", server.URL)
		r.Header.Set("Authorization", "Bearer "+token)
		if forwarded {
			r.Header.Set("X-Forwarded-Proto", "https")
		}
		resp, err := server.Client().Do(r)
		if err != nil {
			t.Fatal(err)
		}
		defer resp.Body.Close()
		if resp.StatusCode != expected || resp.Header.Get("Cache-Control") != "no-store" {
			t.Fatalf("unexpected prefill status or caching policy: HTTP %d", resp.StatusCode)
		}
		var result map[string]string
		if expected == 200 && (json.NewDecoder(resp.Body).Decode(&result) != nil || len(result) != 2 ||
			result["account"] != "admin" || result["password"] != password) {
			t.Fatal("prefill did not return just the current administrator credentials")
		}
		return result
	}
	redeem(first, true, 404)
	redeem(refreshed, false, 200)
	credentials := redeem(first, false, 200)
	redeem(first, false, 404)
	expired := open(t, "none")
	api.adminPrefill.mu.Lock()
	api.adminPrefill.pages[expired] = adminPageTicket{origin: server.URL, expires: time.Now().Add(-time.Second)}
	api.adminPrefill.mu.Unlock()
	redeem(expired, false, 404)
	if len(api.sessions) != 0 {
		t.Fatal("prefill must not create a login session")
	}
	if status, result := request(t, server, "POST", "/api/v1/auth/login", "", "", credentials); status != 200 || result["token"] == nil {
		t.Fatalf("manual login after prefill failed: HTTP %d", status)
	}
	if b, err := os.ReadFile(filepath.Join(api.config.AdminStaticDir, "index.html")); err != nil || string(b) != adminPageFixture {
		t.Fatal("ticket was persisted in the static web directory")
	}
}

func TestDeploymentAdminPrefillScope(t *testing.T) {
	const local = "https://127.0.0.1:8180"
	addr := &net.TCPAddr{IP: net.ParseIP("127.0.0.1"), Port: 8180}
	navigate := func(api *API, url, peer, header, value string, listener *net.TCPAddr) bool {
		t.Helper()
		r := httptest.NewRequest(http.MethodGet, url, nil)
		markAdminNavigation(r, "none")
		r.RemoteAddr = peer
		if header != "" {
			r.Header.Set(header, value)
		}
		r = r.WithContext(context.WithValue(r.Context(), http.LocalAddrContextKey, listener))
		w := httptest.NewRecorder()
		api.ServeHTTP(w, r)
		if w.Code != http.StatusOK {
			t.Fatalf("could not open %s: HTTP %d", url, w.Code)
		}
		body := w.Body.String()
		customer := r.URL.Path == "/client/"
		if strings.Contains(body, "academic-admin-prefill") && customer || strings.Contains(body, "academic-customer-prefill") && !customer {
			t.Fatal("wrong portal received a ticket")
		}
		return strings.Contains(body, "academic-admin-prefill") || strings.Contains(body, "academic-customer-prefill")
	}
	const loopback = "127.0.0.1:1234"
	for _, tc := range []struct {
		name            string
		config          Config
		enabled, public bool
	}{
		{"absent switch", Config{Environment: "debug"}, false, false},
		{"production", Config{Environment: "production", DeploymentAdminPrefill: true, DebugAdminPrefillKey: strings.Repeat("aa", 32)}, false, false},
		{"mock alone", Config{Environment: "production", PaymentMode: "mock", DeploymentAdminPrefill: true}, false, false},
		{"joint", Config{Environment: "debug", DeploymentAdminPrefill: true}, true, false},
		{"LAN", Config{Environment: "production", LANDebugHTTPS: true, PaymentMode: "mock", DeploymentAdminPrefill: true}, true, false},
		{"private demo", Config{Environment: "production", DemoMode: true, DeploymentStorage: "persistent", DeploymentAdminPrefill: true}, true, false},
		{"public demo", Config{Environment: "production", DemoMode: true, DeploymentStorage: "isolated", DeploymentAdminPrefill: true}, true, true},
	} {
		t.Run(tc.name, func(t *testing.T) {
			api := adminPageAPI(t, tc.config)
			if !tc.enabled && api.adminPrefill != nil {
				t.Fatal("disabled deployment retained an administrator prefill route")
			}
			if navigate(api, local+"/admin/", loopback, "", "", addr) != tc.enabled ||
				navigate(api, "https://public.example/admin/", loopback, "Cf-Ray", "test", addr) != tc.public ||
				navigate(api, local+"/client/", loopback, "", "", addr) != tc.enabled ||
				navigate(api, "https://public.example/client/", loopback, "Cf-Ray", "test", addr) != tc.public {
				t.Fatal("prefill was not restricted to the selected deployment mode and portal")
			}
		})
	}
	api := adminPageAPI(t, Config{Environment: "debug", DeploymentAdminPrefill: true})
	lan := &net.TCPAddr{IP: net.ParseIP("192.168.1.10"), Port: 8180}
	if navigate(api, local+"/admin/", "192.168.1.11:1234", "", "", addr) ||
		navigate(api, local+"/admin/", loopback, "", "", lan) ||
		navigate(api, "https://127.0.0.1:8181/admin/", loopback, "", "", addr) ||
		navigate(api, local+"/admin/?a=b", loopback, "", "", addr) {
		t.Fatal("unexpected prefill outside the direct loopback entry")
	}
	for name, value := range map[string]string{
		"Sec-Fetch-Dest": "iframe", "Sec-Fetch-Mode": "cors", "Sec-Fetch-Site": "cross-site",
		"Forwarded": "proto=https", "Cf-Connecting-Ip": "127.0.0.1", "X-Forwarded-For": "127.0.0.1", "X-Real-IP": "127.0.0.1",
	} {
		if navigate(api, local+"/admin/", loopback, name, value, addr) || navigate(api, local+"/client/", loopback, name, value, addr) {
			t.Errorf("prefill must be suppressed for %s", name)
		}
	}
}

func TestDeploymentCustomerPageAndMenuAreRoleBound(t *testing.T) {
	const origin = "https://127.0.0.1:8180"
	const page = `<html><head><script type="module" src="shop.js"></script></head></html>`
	key := strings.Repeat("ab", 32)
	api := adminPageAPI(t, Config{Environment: "debug", DebugAdminPrefillKey: key, DeploymentAdminPrefill: true})
	if err := os.WriteFile(filepath.Join(api.config.ClientStaticDir, "index.html"), []byte(page), 0600); err != nil {
		t.Fatal(err)
	}
	local := &net.TCPAddr{IP: net.ParseIP("127.0.0.1"), Port: 8180}
	call := func(route, bearer string, want int) map[string]string {
		t.Helper()
		r := httptest.NewRequest(http.MethodPost, origin+route, nil)
		r.RemoteAddr = "127.0.0.1:54321"
		r.Header.Set("Authorization", "Bearer "+bearer)
		if strings.HasSuffix(route, "/issue") {
			r.Header.Set("X-Academic-Admin-Origin", origin)
		} else {
			r.Header.Set("Origin", origin)
		}
		w := httptest.NewRecorder()
		api.ServeHTTP(w, r.WithContext(context.WithValue(r.Context(), http.LocalAddrContextKey, local)))
		if w.Code != want || w.Header().Get("Cache-Control") != "no-store" {
			t.Fatalf("%s: HTTP %d", route, w.Code)
		}
		var resp map[string]string
		if want == http.StatusOK && json.Unmarshal(w.Body.Bytes(), &resp) != nil {
			t.Fatal("bad response")
		}
		return resp
	}
	for _, site := range []string{"none", "same-origin"} {
		r := httptest.NewRequest(http.MethodGet, origin+"/client/", nil)
		markAdminNavigation(r, site)
		r.RemoteAddr = "127.0.0.1:54321"
		w := httptest.NewRecorder()
		api.ServeHTTP(w, r.WithContext(context.WithValue(r.Context(), http.LocalAddrContextKey, local)))
		body := w.Body.String()
		_, rest, ok := strings.Cut(body, `<meta name="academic-customer-prefill" content="`)
		ticket, tail, _ := strings.Cut(rest, `">`)
		if !ok || !validPrefillSecret(ticket) || !strings.HasPrefix(tail, "<script") || strings.Contains(body, "fixture-") || w.Header().Get("X-Frame-Options") != "DENY" || w.Header().Get("Cache-Control") != "no-store" {
			t.Fatal("expected only a temporary page ticket before the app module")
		}
		call(debugAdminPrefillRoute, ticket, 404)
		c := call(debugCustomerPrefillRoute, ticket, 200)
		if c["account"] != "customer" || c["password"] != api.config.CustomerPassword || len(c) != 2 {
			t.Fatal("wrong customer credentials")
		}
		call(debugCustomerPrefillRoute, ticket, 404)
	}
	admin := call(debugAdminPrefillRoute+"/issue", key, 200)["ticket"]
	buyer := call(debugCustomerPrefillRoute+"/issue", key, 200)["ticket"]
	call(debugAdminPrefillRoute, buyer, 404)
	call(debugCustomerPrefillRoute, admin, 404)
	if call(debugCustomerPrefillRoute, buyer, 200)["password"] != api.config.CustomerPassword ||
		call(debugAdminPrefillRoute, admin, 200)["password"] != api.config.AdminPassword || len(api.sessions) != 0 {
		t.Fatal("simultaneous launch mixed roles or automatically logged in")
	}
	call(debugCustomerPrefillRoute, buyer, 404)
}

func TestDeploymentPrefillAfterProfileRename(t *testing.T) {
	config := Config{Environment: "debug", DeploymentAdminPrefill: true,
		AdminPassword: "fixture-admin", CustomerPassword: "fixture-customer"}
	store := NewMemoryStore()
	server := httptest.NewTLSServer(NewAPI(NewEngine(store), config))
	defer server.Close()
	for _, name := range []string{"customer", "admin"} {
		password := "fixture-" + name
		token, _ := accountToken(t, server, name, password)
		status, _ := request(t, server, "PUT", "/api/v1/auth/profile", token, "", map[string]string{"username": "renamed-" + name})
		if status != http.StatusOK {
			t.Fatalf("profile update failed: %d", status)
		}
		_, user := accountToken(t, server, name, password)
		if user["id"] != name || user["username"] != "renamed-"+name {
			t.Fatal("deployment account lost its profile")
		}
	}

	config.Environment = "production"
	config.DeploymentAdminPrefill = false
	formal := httptest.NewTLSServer(NewAPI(NewEngine(store), config))
	defer formal.Close()
	for _, name := range []string{"customer", "admin"} {
		password := "fixture-" + name
		status, _ := request(t, formal, "POST", "/api/v1/auth/login", "", "", map[string]string{"account": name, "password": password})
		if status != http.StatusUnauthorized {
			t.Fatalf("test alias remained active for %s", name)
		}
		accountToken(t, formal, "renamed-"+name, password)
	}
}
