// Created by Jobs on 2026年12月18日，星期五.
package platform

import (
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"strings"
	"sync/atomic"
	"testing"
	"time"
)

func TestAdminJobsIMMonitor(t *testing.T) {
	var step atomic.Int32
	source := httptest.NewTLSServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Method != http.MethodGet || r.URL.RequestURI() != "/api/host/monitor" ||
			r.Header.Get("Origin") != "" || r.Header.Get("Authorization") != "Bearer "+testJobsIMHostToken {
			w.WriteHeader(403)
			return
		}
		var probes []jobsIMProbe
		for _, role := range []string{"gateway", "identity", "directory", "conversation", "message", "media", "control", "journal", "governance", "sync"} {
			probes = append(probes, jobsIMProbe{Role: role, Status: "healthy", Stage: "ok", LatencyMS: 1})
		}
		checked := time.Now()
		status := "healthy"
		switch step.Add(1) {
		case 1:
			status = "overloaded"
			probes[4].Status, probes[4].Stage = status, "pool"
		case 2:
			status = "failed"
			probes[0].Status, probes[0].Stage = status, "timeout"
		case 3:
			checked = checked.Add(-time.Minute)
		case 4:
			probes[1].Role = "gateway"
		case 5:
			http.Redirect(w, r, "/redirect", http.StatusTemporaryRedirect)
			return
		case 6:
			probes[4].Status = "failed"
		}
		respond(w, 200, map[string]any{"checkedAt": checked, "status": status, "services": probes, "private": testJobsIMHostToken})
	}))
	defer source.Close()
	cfg := Config{Environment: "test", PaymentMode: "manual", JobsIMBaseURL: source.URL,
		JobsIMDebugRoots: jobsIMFixtureRoots(source), JobsIMHostToken: testJobsIMHostToken,
		AdminPassword: "demo-admin-change-me", CustomerPassword: "demo-customer"}
	server := httptest.NewServer(NewAPI(NewEngine(NewMemoryStore()), cfg))
	defer server.Close()
	const path = "/api/v1/admin/jobsim/monitor"
	for i, token := range []string{"", loginToken(t, server, "customer"), loginToken(t, server, "admin")} {
		expected := []int{401, 403, 200}[i]
		code, res := request(t, server, "GET", path, token, "", nil)
		if code != expected {
			t.Fatal(i, code)
		}
		if i != 2 {
			continue
		}
		raw, _ := json.Marshal(res)
		if res["status"] != "overloaded" || strings.Contains(string(raw), testJobsIMHostToken) || len(res["services"].([]any)) != 10 {
			t.Fatal("unexpected host projection")
		}
		code, res = request(t, server, "GET", path, token, "", nil)
		if code != 200 || res["status"] != "failed" {
			t.Fatal(code, res)
		}
		for j := range 4 {
			if code, _ := request(t, server, "GET", path, token, "", nil); code != 503 {
				t.Fatal(j, code)
			}
		}
		code, res = request(t, server, "GET", path, token, "", nil)
		if code != 200 || res["status"] != "healthy" {
			t.Fatal(code, res)
		}
	}
	cfg.JobsIMBaseURL = ""
	cfg.JobsIMHostToken = ""
	offline := httptest.NewServer(NewAPI(NewEngine(NewMemoryStore()), cfg))
	defer offline.Close()
	if code, res := request(t, offline, "GET", path, loginToken(t, offline, "admin"), "", nil); code != 200 || res["status"] != "unconfigured" {
		t.Fatal(code, res)
	}
}
