// Created by Jobs on 2026年12月12日，星期六.
package platform

import (
	"crypto/rand"
	"crypto/subtle"
	"encoding/hex"
	"net/http"
	"strings"
	"sync"
	"time"
)

const debugAdminPrefillRoute = "/api/v1/deployment/admin-prefill"

type deploymentAdminPrefill struct {
	mu      sync.Mutex
	key     string
	ticket  string
	origin  string
	expires time.Time
}

func newDeploymentAdminPrefill(c Config) *deploymentAdminPrefill {
	if c.Environment != "debug" || !validPrefillSecret(c.DebugAdminPrefillKey) {
		return nil
	}
	return &deploymentAdminPrefill{key: c.DebugAdminPrefillKey}
}

func validPrefillSecret(secret string) bool {
	if len(secret) != 64 {
		return false
	}
	_, err := hex.DecodeString(secret)
	return err == nil
}

func (a *API) serveDebugAdminPrefill(w http.ResponseWriter, r *http.Request) {
	prefill := a.adminPrefill
	if prefill == nil || r.Method != http.MethodPost || r.TLS == nil {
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

	if r.URL.Path == debugAdminPrefillRoute+"/issue" {
		if subtle.ConstantTimeCompare([]byte(token), []byte(prefill.key)) != 1 || origin != "" {
			http.NotFound(w, r)
			return
		}
		requestedOrigin := r.Header.Get("X-Academic-Admin-Origin")
		if _, valid := parseCORSOrigin(requestedOrigin, false); !valid {
			http.NotFound(w, r)
			return
		}
		var secret [32]byte
		if _, err := rand.Read(secret[:]); err != nil {
			http.Error(w, "无法生成本轮后台预填票据", http.StatusServiceUnavailable)
			return
		}
		prefill.ticket = hex.EncodeToString(secret[:])
		prefill.origin = requestedOrigin
		prefill.expires = time.Now().Add(5 * time.Minute)
		respond(w, http.StatusOK, map[string]string{"ticket": prefill.ticket})
		return
	}

	if origin != "https://"+r.Host || origin != prefill.origin || time.Now().After(prefill.expires) ||
		subtle.ConstantTimeCompare([]byte(token), []byte(prefill.ticket)) != 1 {
		http.NotFound(w, r)
		return
	}
	prefill.ticket = ""
	respond(w, http.StatusOK, map[string]string{"account": "admin", "password": a.config.AdminPassword})
}
