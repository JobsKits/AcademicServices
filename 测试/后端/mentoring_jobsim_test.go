// Created by Jobs on 2026年12月17日，星期四.
package platform

import (
	"encoding/json"
	"net/http/httptest"
	"os"
	"strings"
	"testing"
)

// 仅连接显式指定的本机联合调试实例，使用全新随机宿主账号。
func TestMentoringJobsIMLoopback(t *testing.T) {
	path := os.Getenv("ACADEMIC_JOBSIM_READY_FILE")
	if path == "" {
		t.Skip("需要独立回环 JobsIM 联调实例")
	}
	var cfg struct{ URL, Bearer, CAFile string }
	body, err := os.ReadFile(path)
	if err != nil || json.Unmarshal(body, &cfg) != nil || validateJobsIMConfig("debug", cfg.URL, cfg.Bearer) != nil || cfg.URL == "" {
		t.Fatal("invalid local JobsIM debug configuration")
	}
	roots, err := loadJobsIMDebugRoots("debug", cfg.URL, cfg.CAFile)
	if err != nil {
		t.Fatal(err)
	}
	store := NewMemoryStore()
	student := User{ID: uuid(), Role: "customer", Username: "student_" + uuid()[:8]}
	teacher := User{ID: uuid(), Role: "customer", Username: "teacher_" + uuid()[:8]}
	store.state.Accounts = map[string]Account{
		student.ID: newAccount(student, "demo-customer"),
		teacher.ID: newAccount(teacher, "demo-customer"),
	}
	e := NewEngine(store)
	api := NewAPI(e, Config{Environment: "debug", PaymentMode: "manual", AdminPassword: "demo-admin-change-me", CustomerPassword: "demo-customer",
		JobsIMBaseURL: cfg.URL, JobsIMHostToken: cfg.Bearer, JobsIMDebugRoots: roots})
	server := httptest.NewTLSServer(api)
	defer server.Close()
	admin := loginToken(t, server, "admin")
	buyer := loginToken(t, server, student.Username)
	tutor := loginToken(t, server, teacher.Username)
	post := func(path, token string, body any) map[string]any {
		t.Helper()
		code, out := request(t, server, "POST", "/api/v1/"+path, token, uuid(), body)
		if code != 200 {
			t.Fatalf("post %s %d %v", path, code, out["error"])
		}
		return out
	}
	entry := post("admin/teachers", admin, map[string]string{"id": teacher.Username, "nickname": "联调教师"})["teacher"].(map[string]any)
	number := entry["jobsim_number"].(string)
	if number == "" {
		t.Fatal("unbound JobsIM teacher")
	}
	open := post("jobsim/chat", admin, jobsIMChatInput{Action: "open", TeacherID: teacher.ID})
	post("jobsim/chat", admin, jobsIMChatInput{Action: "send_text", TeacherID: teacher.ID, ConversationID: open["conversation_id"].(string), ClientID: uuid(), Text: "联调离线留言"})
	teacherChat := post("jobsim/chat", tutor, jobsIMChatInput{Action: "open"})
	if teacherChat["conversation_id"] != open["conversation_id"] {
		t.Fatal("teacher support entry did not reopen the admin conversation")
	}
	inbox := post("jobsim/chat", tutor, jobsIMChatInput{Action: "messages", ConversationID: teacherChat["conversation_id"].(string)})
	rows := inbox["messages"].([]any)
	if len(rows) == 0 || rows[len(rows)-1].(map[string]any)["text"] != "联调离线留言" {
		t.Fatal("no teacher inbox")
	}
	o, err := e.CreateShopOrder(testCtx, student, uuid(), ShopCreateInput{ProductID: "journal-mentoring", ProductVersion: 1})
	if err != nil {
		t.Fatal(err)
	}
	chat := post("jobsim/chat", buyer, jobsIMChatInput{Action: "open", OrderID: o.ID})["conversation_id"].(string)
	_, data, _ := strings.Cut(randomAvatar(), ",")
	proof := post("jobsim/chat", buyer, jobsIMChatInput{Action: "send_image", OrderID: o.ID, ConversationID: chat, ClientID: uuid(),
		Data: data, ContentType: "image/png", Filename: "test.png"})
	o = shopAct(t, e, o, student, ShopAction{Action: "mark_paid", ConversationID: chat, MessageID: proof["id"].(string)})
	o = shopAct(t, e, o, testAdmin, ShopAction{Action: "confirm_received"})
	o = shopAct(t, e, o, testAdmin, ShopAction{Action: "send_teacher", TeacherID: teacher.ID})
	messages := post("jobsim/chat", buyer, jobsIMChatInput{Action: "messages", OrderID: o.ID, ConversationID: chat})["messages"].([]any)
	received := false
	for _, item := range messages {
		text, _ := item.(map[string]any)["text"].(string)
		if strings.Contains(text, number) {
			received = true
		}
	}
	if !received {
		t.Fatal("student did not receive the actual teacher number")
	}
	for _, who := range []string{buyer, tutor} {
		pair := post("jobsim/chat", who, jobsIMChatInput{Action: "open", OrderID: o.ID, TeacherID: teacher.ID})
		voice := post("jobsim/chat", who, jobsIMChatInput{Action: "voice_poll", OrderID: o.ID, TeacherID: teacher.ID,
			ConversationID: pair["conversation_id"].(string), ClientID: uuid()})
		if voice["remaining_ms"] != float64(900000) {
			t.Fatalf("unexpected allowance %v", voice["remaining_ms"])
		}
	}
	o = shopAct(t, e, o, student, ShopAction{Action: "accept_trial"})
	o = shopAct(t, e, o, teacher, ShopAction{Action: "confirm_duration", LessonMinutes: 60})
	if o.Course.Stage != courseQuote || len(store.state.ShopNotices) != 0 {
		t.Fatal("incomplete teaching notifications")
	}
	conversations := post("jobsim/chat", admin, jobsIMChatInput{Action: "inbox"})["conversations"].([]any)
	roles := map[string]string{}
	for _, raw := range conversations {
		row := raw.(map[string]any)
		roles[row["peer_id"].(string)] = row["peer_role"].(string)
	}
	if roles[student.ID] != "customer" || roles[teacher.ID] != "teacher" {
		t.Fatal("inbox did not separate customer and teacher")
	}
	key := uuid()
	params := map[string]string{"nickname": "临时联调教师"}
	const registration = "/api/v1/admin/teachers/register"
	status, created := request(t, server, "POST", registration, admin, key, params)
	account, _ := created["account"].(string)
	password, _ := created["initial_password"].(string)
	if status != 200 || account == "" || password == "" {
		t.Fatalf("temporary teacher registration status %d", status)
	}
	status, replay := request(t, server, "POST", registration, admin, key, params)
	if status != 200 || replay["account"] != account || replay["initial_password"] != nil || replay["teacher"].(map[string]any)["initial_password_required"] != true {
		t.Fatal("temporary teacher replay returned invalid state")
	}
	status, blocked := request(t, server, "POST", "/api/v1/auth/login", "", "", map[string]string{"account": account, "password": password})
	if status != 403 || blocked["token"] != nil {
		t.Fatalf("unexpected initial login status %d", status)
	}
}
