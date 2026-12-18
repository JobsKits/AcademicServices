// Created by Jobs on 2026年12月18日，星期五.
package platform

import (
	"context"
	"encoding/json"
	"io"
	"net/http"
	"slices"
	"time"
)

// 只投影宿主工作台需要的字段。上游响应、地址和凭据均不直接透传。
type jobsIMProbe struct {
	Role      string `json:"role"`
	Status    string `json:"status"`
	Stage     string `json:"stage"`
	LatencyMS int    `json:"latencyMs"`
}

type jobsIMMonitor struct {
	CheckedAt time.Time     `json:"checkedAt"`
	Status    string        `json:"status"`
	Services  []jobsIMProbe `json:"services"`
}

func (m jobsIMMonitor) valid() bool {
	roles := []string{"gateway", "identity", "directory", "conversation", "message", "media", "control", "journal", "governance", "sync"}
	if age := time.Since(m.CheckedAt); age > 15*time.Second || age < -5*time.Second || len(m.Services) != len(roles) {
		return false
	}
	seen := map[string]bool{}
	worst := "healthy"
	for _, p := range m.Services {
		if !slices.Contains(roles, p.Role) || seen[p.Role] || p.LatencyMS < 0 ||
			!slices.Contains([]string{"ok", "http", "timeout", "database", "pool", "jetstream", "latency"}, p.Stage) {
			return false
		}
		seen[p.Role] = true
		switch p.Status {
		case "failed":
			worst = "failed"
		case "overloaded":
			if worst == "healthy" {
				worst = p.Status
			}
		case "healthy":
			if p.Stage != "ok" {
				return false
			}
		default:
			return false
		}
	}
	return m.Status == worst
}

func (bridge *JobsIMBridge) monitor(ctx context.Context) (*jobsIMMonitor, error) {
	ctx, cancel := context.WithTimeout(ctx, 2*time.Second)
	defer cancel()
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, bridge.baseURL+"/api/host/monitor", nil)
	if err != nil {
		return nil, jobsIMUnavailable()
	}
	req.Header.Set("Authorization", "Bearer "+bridge.token)
	resp, err := bridge.client.Do(req)
	if err != nil {
		return nil, jobsIMUnavailable()
	}
	defer resp.Body.Close()
	if resp.StatusCode != http.StatusOK {
		return nil, jobsIMUnavailable()
	}
	const maxSize = 32 << 10
	body, err := io.ReadAll(io.LimitReader(resp.Body, maxSize+1))
	var snapshot jobsIMMonitor
	if err != nil || len(body) > maxSize || json.Unmarshal(body, &snapshot) != nil || !snapshot.valid() {
		return nil, jobsIMUnavailable()
	}
	return &snapshot, nil
}

func (a *API) adminJobsIMMonitor(w http.ResponseWriter, ctx context.Context, u User) {
	if u.Role != "admin" {
		fail(w, denied())
		return
	}
	if a.engine.JobsIM == nil || a.engine.shopIsolatedDemo {
		respond(w, http.StatusOK, map[string]string{"status": "unconfigured"})
		return
	}
	snapshot, err := a.engine.JobsIM.monitor(ctx)
	if err != nil {
		fail(w, err)
		return
	}
	respond(w, http.StatusOK, snapshot)
}
