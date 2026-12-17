// Created by Jobs on 2026年12月17日，星期四.
package platform

import (
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strconv"
	"strings"
	"sync"
	"testing"
)

func TestTemporaryTeacherInitialPasswordAndRestart(t *testing.T) {
	var mu sync.Mutex
	requests := 0
	account := "jt_" + strings.ReplaceAll(uuid(), "-", "")[:24]
	initial, password, id := uuid(), uuid(), uuid()
	hostID := ""
	changed := false
	unavailable := false
	upstream := httptest.NewTLSServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		var q jobsIMChatRequest
		if r.Header.Get("Authorization") != "Bearer "+testJobsIMHostToken ||
			json.NewDecoder(r.Body).Decode(&q) != nil || q.ActorID != "admin" || q.PeerID == "" {
			w.WriteHeader(http.StatusForbidden)
			return
		}
		mu.Lock()
		defer mu.Unlock()
		if unavailable {
			w.WriteHeader(http.StatusServiceUnavailable)
			return
		}
		reply := map[string]string{"peer_username": account, "peer_user_id": id, "initial_password_required": strconv.FormatBool(!changed)}
		switch q.Action {
		case "register_teacher":
			if q.ClientID != q.PeerID || q.Password != "" || q.Username != "" {
				t.Error("unexpected registration credentials")
			}
			requests++
			if requests == 1 {
				hostID = q.PeerID
				w.WriteHeader(http.StatusServiceUnavailable)
				return
			}
			if hostID != q.PeerID {
				t.Error("retried registration changed identity")
			}
			if requests == 2 {
				reply["initial_password"] = initial
			}
		case "verify_teacher":
			if q.PeerID != hostID || q.Username != account || (changed && q.Password != password) || (!changed && q.Password != initial) {
				w.WriteHeader(http.StatusUnauthorized)
				return
			}
			if !changed {
				w.WriteHeader(http.StatusForbidden)
				return
			}
		case "lookup":
			if q.PeerID != hostID {
				w.WriteHeader(http.StatusNotFound)
				return
			}
		default:
			w.WriteHeader(http.StatusBadRequest)
			return
		}
		respond(w, 200, reply)
	}))
	defer upstream.Close()
	dir := t.TempDir()
	start := func() (*Engine, *httptest.Server, func()) {
		store, err := OpenFileStore(dir)
		if err != nil {
			t.Fatal(err)
		}
		e := NewEngine(store)
		api := NewAPI(e, Config{Environment: "test", PaymentMode: "manual", AdminPassword: "demo-admin-change-me", CustomerPassword: "demo-customer", JobsIMBaseURL: upstream.URL, JobsIMHostToken: testJobsIMHostToken, JobsIMDebugRoots: jobsIMFixtureRoots(upstream)})
		server := httptest.NewTLSServer(api)
		return e, server, func() { server.Close(); store.Close() }
	}
	e, srv, stop := start()
	defer func() { stop() }()
	admin := loginToken(t, srv, "admin")
	customer := loginToken(t, srv, "customer")
	key := uuid()
	register := func(token string, body any, want int) map[string]any {
		t.Helper()
		status, out := request(t, srv, "POST", "/api/v1/admin/teachers/register", token, key, body)
		if status != want {
			t.Fatalf("register status %d, want %d", status, want)
		}
		return out
	}
	name := map[string]string{"nickname": "测试讲师"}
	register(customer, name, 403)
	register(admin, map[string]string{"nickname": "测试讲师", "password": uuid()}, 422)
	register(admin, map[string]string{"nickname": " "}, 422)
	register(admin, name, 503)
	if status, _ := request(t, srv, "GET", "/api/v1/shop-operations/"+key, admin, "", nil); status != 503 {
		t.Fatal("incomplete registration reported as complete")
	}
	stop()
	e, srv, stop = start()
	admin = loginToken(t, srv, "admin")
	first := register(admin, name, 200)
	teacher := first["teacher"].(map[string]any)
	if first["account"] != account || first["initial_password"] != initial || teacher["id"] != hostID ||
		teacher["temporary"] != true || teacher["initial_password_required"] != true || teacher["jobsim_number"] != account {
		t.Fatal("registration identity or one-time credentials missing")
	}
	register(admin, map[string]string{"nickname": "另一位"}, 409)
	requireNoPassword := func(data any) {
		t.Helper()
		wire, err := json.Marshal(data)
		if err != nil || strings.Contains(string(wire), initial) || strings.Contains(string(wire), password) || strings.Contains(string(wire), `"initial_password"`) {
			t.Fatal("credentials leaked outside initial response")
		}
	}
	requireNoPassword(register(admin, name, 200))
	for _, path := range []string{"/api/v1/shop-operations/" + key, "/api/v1/admin/teachers"} {
		status, body := request(t, srv, "GET", path, admin, "", nil)
		if status != 200 {
			t.Fatalf("directory read %d", status)
		}
		requireNoPassword(body)
	}
	if _, err := e.JobsIM.teacherNumber(testCtx, "admin", hostID, id); err == nil {
		t.Fatal("initial password allowed assignment")
	}
	login := func(pwd string, want int) map[string]any {
		t.Helper()
		status, body := request(t, srv, "POST", "/api/v1/auth/login", "", "", map[string]string{"account": account, "password": pwd})
		if status != want || want != 200 && body["token"] != nil {
			t.Fatalf("login status %d want %d", status, want)
		}
		requireNoPassword(body)
		return body
	}
	login(initial, 403)
	login(password, 401)
	stop()
	e, srv, stop = start()
	admin = loginToken(t, srv, "admin")
	requireNoPassword(register(admin, name, 200))
	mu.Lock()
	count := requests
	changed = true
	mu.Unlock()
	if count != 2 {
		t.Fatal("completed registration replay reached JobsIM")
	}
	if number, err := e.JobsIM.teacherNumber(testCtx, "admin", hostID, id); err != nil || number != account {
		t.Fatal("activated teacher lookup failed")
	}
	if _, err := e.JobsIM.teacherNumber(testCtx, "admin", hostID, uuid()); err == nil {
		t.Fatal("lookup ignored changed JobsIM identity")
	}
	login(initial, 401)
	session := login(password, 200)
	token := session["token"].(string)
	if user := session["user"].(map[string]any); user["role"] != "customer" || user["id"] != hostID {
		t.Fatal("unexpected temporary teacher identity")
	}
	status, body := request(t, srv, "GET", "/api/v1/teacher-orders", token, "", nil)
	if status != 200 || body["teacher"].(map[string]any)["id"] != hostID {
		t.Fatal("temporary teacher lacks assignments")
	}
	if status, _ = request(t, srv, "PUT", "/api/v1/auth/profile", token, "", map[string]string{"username": "renamed"}); status != 409 {
		t.Fatal("teacher renamed local login")
	}
	mu.Lock()
	unavailable = true
	mu.Unlock()
	login(password, 503)
	if err := e.Store.View(testCtx, func(s *State) error {
		linked := s.Accounts[hostID]
		if linked.JobsIMUserID != id || len(linked.Hash) > 0 || len(linked.Salt) > 0 {
			t.Fatal("local credentials should not exist")
		}
		requireNoPassword(s)
		return validState(s)
	}); err != nil {
		t.Fatal(err)
	}
	raw, err := os.ReadFile(filepath.Join(dir, "state.json"))
	if err != nil || strings.Contains(string(raw), initial) || strings.Contains(string(raw), password) {
		t.Fatal("persisted initial or changed password")
	}
}
