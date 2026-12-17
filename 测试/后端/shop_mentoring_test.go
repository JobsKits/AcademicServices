// Created by Jobs on 2026年12月17日，星期四.
package platform

import (
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"strings"
	"sync"
	"sync/atomic"
	"testing"
	"time"
)

type mentoringIM struct {
	mu    sync.Mutex
	sent  map[string]jobsIMChatRequest
	fail  atomic.Bool
	voice chan jobsIMChatRequest
}

func (m *mentoringIM) ServeHTTP(w http.ResponseWriter, r *http.Request) {
	var q jobsIMChatRequest
	if json.NewDecoder(r.Body).Decode(&q) != nil || r.Header.Get("Authorization") != "Bearer "+testJobsIMHostToken ||
		r.URL.Path != "/api/host-chat" || q.OrderID != "" || q.TeacherID != "" || q.ActorID == q.PeerID {
		w.WriteHeader(403)
		return
	}
	switch q.Action {
	case "verify":
		w.WriteHeader(204)
	case "lookup":
		respond(w, 200, map[string]string{"peer_username": "im-" + q.PeerID, "peer_user_id": "identity-" + q.PeerID})
	case "open":
		if q.ActorID != "admin" && q.PeerID != "admin" && !q.AssignedPair {
			w.WriteHeader(403)
			return
		}
		first, last := q.ActorID, q.PeerID
		if first > last {
			first, last = last, first
		}
		respond(w, 200, map[string]string{"conversation_id": first + "-" + last, "peer_username": "im-" + q.PeerID})
	case "send_text":
		m.mu.Lock()
		defer m.mu.Unlock()
		m.sent[q.ClientID] = q
		if m.fail.Load() {
			w.WriteHeader(503)
			return
		}
		respond(w, 200, map[string]string{"id": q.ClientID})
	case "voice_poll":
		m.voice <- q
		respond(w, 200, map[string]any{"state": "idle", "remaining_ms": q.VoiceSeconds * 1000})
	default:
		w.WriteHeader(400)
	}
}

func mentoringServer(t *testing.T, store Store) (*Engine, *httptest.Server, *mentoringIM) {
	t.Helper()
	im := &mentoringIM{sent: make(map[string]jobsIMChatRequest), voice: make(chan jobsIMChatRequest, 4)}
	upstream := httptest.NewTLSServer(im)
	t.Cleanup(upstream.Close)
	e := NewEngine(store)
	api := NewAPI(e, Config{PaymentMode: "manual", Environment: "test", AdminPassword: "demo-admin-change-me", CustomerPassword: "demo-customer",
		JobsIMBaseURL: upstream.URL, JobsIMHostToken: testJobsIMHostToken, JobsIMDebugRoots: jobsIMFixtureRoots(upstream)})
	srv := httptest.NewServer(api)
	t.Cleanup(srv.Close)
	return e, srv, im
}

func rejectShop(t *testing.T, e *Engine, o *ShopOrder, u User, a ShopAction, status int) {
	t.Helper()
	a.ExpectedVersion = o.Version
	_, err := e.ActShopOrder(testCtx, u, o.ID, uuid(), a)
	if err == nil || ProblemOf(err).Status != status {
		t.Fatalf("%s accepted or unexpected result: %v", a.Action, err)
	}
}

func mentoringPaid(t *testing.T, e *Engine) *ShopOrder {
	t.Helper()
	o, err := e.CreateShopOrder(testCtx, testCustomer, uuid(), ShopCreateInput{ProductID: "graduation-mentoring", ProductVersion: 1, Contact: "private-contact"})
	if err != nil || o.Amount != 990 || o.Course.Stage != "trial_payment" || o.Course.TrialMinutes != 15 {
		t.Fatalf("incorrect trial %+v %v", o, err)
	}
	send := ShopAction{Action: "send_teacher", TeacherID: "customer2"}
	rejectShop(t, e, o, testAdmin, send, 409)
	rejectShop(t, e, o, testAdmin, ShopAction{Action: "assign_teacher", Teacher: "未经核款"}, 409)
	bindManualImage(t, e, o.ID, "proof-trial")
	o = shopAct(t, e, o, testCustomer, ShopAction{Action: "mark_paid", ConversationID: "assigned-chat", MessageID: "proof-trial"})
	rejectShop(t, e, o, testAdmin, send, 409)
	rejectShop(t, e, o, testCustomer, ShopAction{Action: "cancel"}, 409)
	o = shopAct(t, e, o, testAdmin, ShopAction{Action: "confirm_received"})
	if !o.CanSendTeacher || !o.IsNewPaid || o.Course.Stage != "awaiting_assignment" || o.PaymentStatus != "received" {
		t.Fatalf("missing confirmed payer %+v", o)
	}
	rejectShop(t, e, o, testCustomer, send, 403)
	rejectShop(t, e, o, testCustomer, ShopAction{Action: "cancel"}, 409)
	rejectShop(t, e, o, testAdmin, ShopAction{Action: "send_teacher", TeacherID: "customer2", TrialMinutes: 14}, 422)
	rejectShop(t, e, o, testAdmin, ShopAction{Action: "start"}, 409)
	return o
}

func TestMentoringTrialFeedbackAndReplacement(t *testing.T) {
	e, _, im := mentoringServer(t, NewMemoryStore())
	// 本地周五凌晨，UTC 仍是周四。
	now := time.Date(2026, 12, 17, 17, 0, 0, 0, time.UTC)
	e.Now = func() time.Time { return now }
	o := mentoringPaid(t, e)
	key := uuid()
	send := ShopAction{Action: "send_teacher", TeacherID: "customer2", TrialMinutes: 16, ExpectedVersion: o.Version}
	o, err := e.ActShopOrder(testCtx, testAdmin, o.ID, key, send)
	if err != nil || o.CanSendTeacher || o.Course.FeedbackDue != "2026-12-22T17:00:00Z" || o.Course.TrialMinutes != 16 ||
		o.Course.JobsIMNumber != "im-customer2" || o.Course.Replacements != 0 || !o.Course.VoiceEnabled {
		t.Fatalf("assignment %+v %v", o, err)
	}
	again, err := e.ActShopOrder(testCtx, testAdmin, o.ID, key, send)
	if err != nil || again.Version != o.Version || len(im.sent) != 1 {
		t.Fatalf("send replay %+v %v", again, err)
	}
	for _, q := range im.sent {
		if q.PeerID != "customer" || q.ActorID != "admin" || !strings.Contains(q.Text, "im-customer2") {
			t.Fatalf("wrong recipient or message %+v", q)
		}
	}
	now = now.Add(30 * time.Minute)
	o, err = e.ShopOrder(testCtx, testAdmin, o.ID)
	if err != nil || o.IsNewPaid {
		t.Fatal("new badge did not expire", err)
	}
	rejectShop(t, e, o, testAdmin, send, 409)
	rejectShop(t, e, o, testAdmin, ShopAction{Action: "complete_trial"}, 409)
	now, _ = time.Parse(time.RFC3339Nano, o.Course.FeedbackDue)
	o = shopAct(t, e, o, testCustomer, ShopAction{Action: "decline_trial"})
	if o.Course.Stage != "awaiting_replacement" || o.Course.VoiceEnabled {
		t.Fatal(o.Course)
	}
	rejectShop(t, e, o, testAdmin, send, 422)
	if _, err = e.teacherPeer(testCtx, testOther, jobsIMChatInput{OrderID: o.ID, TeacherID: testOther.ID}); err == nil {
		t.Fatal("replaced teacher still has chat access")
	}
	now = now.Add(24 * time.Hour)
	o = shopAct(t, e, o, testAdmin, ShopAction{Action: "send_teacher", TeacherID: "customer3"})
	if o.Course.Replacements != 1 || o.Course.TrialMinutes != 15 || o.Course.FeedbackDue != timestamp(addWorkdays(now, 3)) {
		t.Fatal(o.Course)
	}
	o = shopAct(t, e, o, testCustomer, ShopAction{Action: "decline_trial"})
	if o.Status != "completed" || o.Course.Stage != "declined" || o.Course.VoiceEnabled || o.PaymentStatus != "received" || o.Amount != 990 {
		t.Fatal(o)
	}
	rejectShop(t, e, o, testCustomer, ShopAction{Action: "cancel"}, 409)
	rejectShop(t, e, o, testCustomer, ShopAction{Action: "decline_trial"}, 409)
	rejectShop(t, e, o, testCustomer, ShopAction{Action: "accept_trial"}, 409)
	rejectShop(t, e, o, testAdmin, send, 409)
}

func TestMentoringUnpaidCancellationCannotReopen(t *testing.T) {
	e, _, im := mentoringServer(t, NewMemoryStore())
	o, err := e.CreateShopOrder(testCtx, testCustomer, uuid(), ShopCreateInput{ProductID: "journal-mentoring", ProductVersion: 1})
	if err != nil {
		t.Fatal(err)
	}
	bindManualImage(t, e, o.ID, "proof-cancel")
	o = shopAct(t, e, o, testCustomer, ShopAction{Action: "cancel"})
	if o.Status != "cancelled" {
		t.Fatal(o.Status)
	}
	rejectShop(t, e, o, testCustomer, ShopAction{Action: "mark_paid", ConversationID: "assigned-chat", MessageID: "proof-cancel"}, 409)
	rejectShop(t, e, o, testAdmin, ShopAction{Action: "confirm_received"}, 409)
	rejectShop(t, e, o, testAdmin, ShopAction{Action: "send_teacher", TeacherID: "customer2"}, 409)
	if len(im.sent) != 0 {
		t.Fatal("cancelled order dispatched")
	}
}

func TestMentoringExpiryAndRecoverableDispatch(t *testing.T) {
	dir := t.TempDir()
	store, err := OpenFileStore(dir)
	if err != nil {
		t.Fatal(err)
	}
	e, _, im := mentoringServer(t, store)
	now := time.Now()
	e.Now = func() time.Time { return now }
	o := mentoringPaid(t, e)
	im.fail.Store(true)
	key := uuid()
	send := ShopAction{Action: "send_teacher", TeacherID: "customer2", ExpectedVersion: o.Version}
	if _, err = e.ActShopOrder(testCtx, testAdmin, o.ID, key, send); err == nil || ProblemOf(err).Code != "teacher_delivery_pending" {
		t.Fatal(err)
	}
	if cur, err := e.ShopOrder(testCtx, testCustomer, o.ID); err != nil || cur.Course.Sent != "" || cur.Course.FeedbackDue != "" || cur.Course.TeacherID != "" {
		t.Fatalf("unconfirmed dispatch leaked %+v %v", cur, err)
	}
	rejectShop(t, e, o, testAdmin, ShopAction{Action: "send_teacher", TeacherID: "customer3"}, 409)
	store.Close()
	e.Store, err = OpenFileStore(dir)
	if err != nil {
		t.Fatal(err)
	}
	defer e.Store.Close()
	im.fail.Store(false)
	o, err = e.ActShopOrder(testCtx, testAdmin, o.ID, key, send)
	if err != nil || o.Course.Stage != "trial" || len(im.sent) != 1 {
		t.Fatalf("recovery %+v %v", o, err)
	}
	now, _ = time.Parse(time.RFC3339Nano, o.Course.FeedbackDue)
	now = now.Add(time.Nanosecond)
	rejectShop(t, e, o, testCustomer, ShopAction{Action: "accept_trial"}, 409)
	if _, err = e.teacherPeer(testCtx, testCustomer, jobsIMChatInput{OrderID: o.ID, TeacherID: "customer2"}); err == nil {
		t.Fatal("expired chat")
	}
	o, err = e.ShopOrder(testCtx, testAdmin, o.ID)
	if err != nil || o.Course.Stage != "expired" || o.Status != "completed" || o.Course.VoiceEnabled || o.Completed == "" {
		t.Fatal(o, err)
	}
}

func TestMentoringFormalLessonAndCommission(t *testing.T) {
	e, _, im := mentoringServer(t, NewMemoryStore())
	now := time.Date(2026, 12, 18, 3, 10, 0, 0, time.UTC)
	e.Now = func() time.Time { return now }
	o := mentoringPaid(t, e)
	o = shopAct(t, e, o, testAdmin, ShopAction{Action: "send_teacher", TeacherID: testOther.ID})
	o = shopAct(t, e, o, testCustomer, ShopAction{Action: "accept_trial"})
	if o.Course.Stage != "awaiting_duration" || o.Course.VoiceEnabled {
		t.Fatal(o.Course)
	}
	orders, err := e.teacherOrders(testCtx, testOther)
	if err != nil || len(orders) != 1 || orders[0].Editable || orders[0].PaymentProof != nil || orders[0].Contact != "" || len(orders[0].Events) != 0 {
		t.Fatal(orders, err)
	}
	duration := ShopAction{Action: "confirm_duration", LessonMinutes: 60}
	rejectShop(t, e, o, testCustomer, duration, 403)
	rejectShop(t, e, o, testAdmin, duration, 403)
	rejectShop(t, e, o, testOther, ShopAction{Action: "confirm_duration"}, 422)
	o = shopAct(t, e, o, testOther, duration)
	if o.Course.Stage != "awaiting_quote" || o.Course.LessonMinutes != 60 {
		t.Fatal(o.Course)
	}
	o = shopAct(t, e, o, testAdmin, ShopAction{Action: "quote_course", Amount: 65000})
	if o.Course.Stage != "course_payment" || o.PaymentStatus != "pending_payment" || o.Amount != 65000 || o.PaymentProof != nil {
		t.Fatal(o)
	}
	rejectShop(t, e, o, testCustomer, ShopAction{Action: "cancel"}, 409)
	rejectShop(t, e, o, testAdmin, ShopAction{Action: "start"}, 409)
	rejectShop(t, e, o, testCustomer, ShopAction{Action: "mark_paid", ConversationID: "assigned-chat", MessageID: "proof-trial"}, 422)
	bindManualImage(t, e, o.ID, "proof-formal")
	o = shopAct(t, e, o, testCustomer, ShopAction{Action: "mark_paid", ConversationID: "assigned-chat", MessageID: "proof-formal"})
	o = shopAct(t, e, o, testAdmin, ShopAction{Action: "confirm_received"})
	if len(im.sent) != 4 || o.Course.Stage != "course_confirmed" || len(o.PaymentProofs) != 2 {
		t.Fatal(o, len(im.sent))
	}
	confirmed := 0
	for _, n := range im.sent {
		if !strings.Contains(n.Text, "正式课费已收款") {
			continue
		}
		confirmed++
		if n.PeerID != testOther.ID || n.ActorID != testAdmin.ID || n.Text != "正式课费已收款，可安排授课。课时 60 分钟，订单 "+o.ID+"。" ||
			n.MessageID != "" || n.Data != "" || n.Filename != "" {
			t.Fatal("unexpected teacher receipt payload")
		}
	}
	if confirmed != 1 {
		t.Fatal("wrong receipt count", confirmed)
	}
	o = shopAct(t, e, o, testAdmin, ShopAction{Action: "start"})
	settle := ShopAction{Action: "record_teacher_settlement", Amount: 40000, Text: "ref-01"}
	rejectShop(t, e, o, testAdmin, settle, 409)
	o = shopAct(t, e, o, testAdmin, ShopAction{Action: "deliver", Text: "课时完成"})
	if o.Course.SettlementDue != "2027-01-01T03:10:00Z" {
		t.Fatal(o.Course)
	}
	o = shopAct(t, e, o, testCustomer, ShopAction{Action: "accept"})
	o = shopAct(t, e, o, testCustomer, ShopAction{Action: "review", Rating: 5, Text: "谢谢"})
	o = shopAct(t, e, o, testAdmin, ShopAction{Action: "record_follow_up"})
	o = shopAct(t, e, o, testAdmin, settle)
	if o.Status != "completed" || o.Course.Settlement != 40000 || o.Course.SettlementRef != "ref-01" {
		t.Fatal(o)
	}
	rejectShop(t, e, o, testAdmin, settle, 409)
	payer, err := e.ShopOrder(testCtx, testCustomer, o.ID)
	wire, _ := json.Marshal(payer)
	if err != nil || payer.Course.SettlementRef != "" || payer.Course.Settlement != 0 || strings.Contains(string(wire), "ref-01") {
		t.Fatal(payer, err)
	}
}

func TestTeacherDirectoryAndBoundVoiceHTTP(t *testing.T) {
	e, server, im := mentoringServer(t, NewMemoryStore())
	admin := loginToken(t, server, "admin")
	customer := loginToken(t, server, "customer")
	teacher := loginToken(t, server, "customer2")
	other := loginToken(t, server, "customer3")
	call := func(method, path, token string, body any, want int) map[string]any {
		t.Helper()
		status, out := request(t, server, method, "/api/v1"+path, token, uuid(), body)
		if status != want {
			t.Fatalf("%s %s: %d want %d %+v", method, path, status, want, out)
		}
		return out
	}
	call("GET", "/admin/teachers", customer, nil, 403)
	rows := call("GET", "/admin/teachers", admin, nil, 200)["teachers"].([]any)
	if len(rows) != 2 || rows[0].(map[string]any)["jobsim_number"] != "im-customer2" {
		t.Fatal(rows)
	}
	const teacherPath = "/admin/teachers/customer2"
	call("PUT", teacherPath, admin, map[string]any{"expected_version": 1, "nickname": "   "}, 422)
	call("PUT", teacherPath, admin, map[string]any{"expected_version": 1, "avatar_url": "data:image/png;base64,eA=="}, 422)
	update := map[string]any{"expected_version": 1, "nickname": "新昵称", "avatar_url": randomAvatar()}
	entry := call("PUT", teacherPath, admin, update, 200)["teacher"].(map[string]any)
	if entry["version"] != float64(2) || entry["avatar_url"] != update["avatar_url"] {
		t.Fatal(entry)
	}
	call("PUT", teacherPath, admin, update, 409)
	call("POST", "/admin/teachers", admin, map[string]string{"id": "unknown", "nickname": "未注册"}, 422)
	student := newAccount(User{ID: uuid(), Username: "registered", Role: "customer"}, "test-strong-password")
	if err := e.Store.Update(testCtx, func(s *State) error {
		s.Accounts = map[string]Account{student.User.ID: student}
		return nil
	}); err != nil {
		t.Fatal(err)
	}
	key := uuid()
	code, created := request(t, server, "POST", "/api/v1/admin/teachers", admin, key, map[string]string{"id": "registered", "nickname": "已注册"})
	if code != 200 || created["teacher"].(map[string]any)["id"] != student.User.ID {
		t.Fatal(code, created)
	}
	call("GET", "/shop-operations/"+key, admin, nil, 200)
	chat := func(who string, body any, want int) map[string]any {
		return call("POST", "/jobsim/chat", who, body, want)
	}
	open := jobsIMChatInput{Action: "open", TeacherID: "customer2"}
	chat(customer, open, 403)
	chat(admin, open, 200)
	rows = chat(admin, jobsIMChatInput{Action: "inbox"}, 200)["conversations"].([]any)
	if len(rows) != 1 {
		t.Fatal("missing teacher conversation")
	}
	row := rows[0].(map[string]any)
	if row["peer_role"] != "teacher" || row["peer_id"] != "customer2" || row["customer_name"] != "新昵称" {
		t.Fatal("wrong teacher inbox identity")
	}
	o := mentoringPaid(t, e)
	open.OrderID = o.ID
	chat(customer, open, 404)
	o = shopAct(t, e, o, testAdmin, ShopAction{Action: "send_teacher", TeacherID: "customer2", TrialMinutes: 17})
	if o.Course.Teacher != "新昵称" {
		t.Fatal(o.Course)
	}
	conversation := chat(customer, open, 200)["conversation_id"].(string)
	chat(teacher, open, 200)
	chat(other, open, 403)
	chat(admin, open, 404)
	chat(customer, map[string]any{"action": "voice_poll", "order_id": o.ID, "teacher_id": "customer2", "voice_seconds": 9999, "conversation_id": conversation}, 422)
	poll := jobsIMChatInput{Action: "voice_poll", OrderID: o.ID, TeacherID: "customer2", ConversationID: conversation, ClientID: uuid()}
	for _, who := range []string{customer, teacher} {
		out := chat(who, poll, 200)
		if out["remaining_ms"] != float64(1020000) {
			t.Fatal(out)
		}
		q := <-im.voice
		if q.VoiceSeconds != 1020 || q.VoiceScope != o.ID+"-0" || (who == teacher) != (q.ActorID == "customer2") {
			t.Fatal(q)
		}
	}
	disabled := false
	o = shopAct(t, e, o, testAdmin, ShopAction{Action: "set_trial_voice", VoiceEnabled: &disabled})
	chat(customer, poll, 403)
	chat(teacher, poll, 403)
	chat(customer, open, 200)
	teacherOrders := call("GET", "/teacher-orders", teacher, nil, 200)["orders"].([]any)
	if len(teacherOrders) != 1 {
		t.Fatal(teacherOrders)
	}
	call("GET", "/shop-orders/"+o.ID, teacher, nil, 404)
	o = shopAct(t, e, o, testCustomer, ShopAction{Action: "accept_trial"})
	confirmation := call("POST", "/shop-orders/"+o.ID+"/actions", teacher, ShopAction{Action: "confirm_duration", ExpectedVersion: o.Version, LessonMinutes: 45}, 200)
	if confirmation["order"].(map[string]any)["contact"] != "" {
		t.Fatal("teacher saw payer contact")
	}
}

func TestMentoringConcurrentSendAndDirectCatalog(t *testing.T) {
	e, _, im := mentoringServer(t, NewMemoryStore())
	products, err := e.Products(testCtx, false, "")
	if err != nil {
		t.Fatal(err)
	}
	for _, p := range products {
		if *p.Mentoring != strings.HasSuffix(p.ID, "-mentoring") {
			t.Fatal(p)
		}
		o, err := e.CreateShopOrder(testCtx, testCustomer, uuid(), ShopCreateInput{ProductID: p.ID, ProductVersion: p.Version})
		if err != nil || isMentoring(o) != *p.Mentoring {
			t.Fatal(o, err)
		}
	}
	custom := productInput(products[0])
	custom.ExpectedVersion = 0
	yes := true
	custom.Mentoring = &yes
	p, err := e.SaveProduct(testCtx, testAdmin, "", uuid(), custom)
	if err != nil || !*p.Mentoring {
		t.Fatal(p, err)
	}
	o := mentoringPaid(t, e)
	results := make(chan error, 2)
	for _, id := range []string{"customer2", "customer3"} {
		go func() {
			_, err := e.ActShopOrder(testCtx, testAdmin, o.ID, uuid(), ShopAction{Action: "send_teacher", TeacherID: id, ExpectedVersion: o.Version})
			results <- err
		}()
	}
	first, second := <-results, <-results
	if (first == nil) == (second == nil) || len(im.sent) != 1 {
		t.Fatal("double send", first, second, len(im.sent))
	}
}

func TestNewPayerBadgeDoesNotRestartOnRepeatOrder(t *testing.T) {
	e, _, _ := mentoringServer(t, NewMemoryStore())
	now := time.Now()
	e.Now = func() time.Time { return now }
	first := mentoringPaid(t, e)
	now = now.Add(31 * time.Minute)
	o, err := e.CreateShopOrder(testCtx, testCustomer, uuid(), ShopCreateInput{ProductID: "graduation-proposal", ProductVersion: 1})
	if err != nil {
		t.Fatal(err)
	}
	if o.Amount != 1 || o.Course != nil {
		t.Fatal("ordinary 0.01 purchase became a trial")
	}
	bindManualImage(t, e, o.ID, "proof-direct")
	o = shopAct(t, e, o, testCustomer, ShopAction{Action: "mark_paid", ConversationID: "assigned-chat", MessageID: "proof-direct"})
	o = shopAct(t, e, o, testAdmin, ShopAction{Action: "confirm_received"})
	if !first.IsNewPaid || o.IsNewPaid || o.CanSendTeacher || o.Status != "pending_completion" {
		t.Fatal(first, o)
	}
	rejectShop(t, e, o, testAdmin, ShopAction{Action: "send_teacher", TeacherID: "customer2"}, 409)
	o = shopAct(t, e, o, testAdmin, ShopAction{Action: "start"})
	if o.Fulfillment != "in_progress" {
		t.Fatal(o)
	}
}

func TestMentoringOfflineNotificationsFollowLatestStage(t *testing.T) {
	store := NewMemoryStore()
	e, _, im := mentoringServer(t, store)
	o := mentoringPaid(t, e)
	o = shopAct(t, e, o, testAdmin, ShopAction{Action: "send_teacher", TeacherID: testOther.ID})
	im.fail.Store(true)
	check := func(stage string) {
		t.Helper()
		if stage == "" && len(store.state.ShopNotices) == 0 {
			return
		}
		if len(store.state.ShopNotices) != 1 {
			t.Fatal(stage, len(store.state.ShopNotices))
		}
		for _, n := range store.state.ShopNotices {
			if n.Stage != stage {
				t.Fatalf("stale notification %s wanted %s", n.Stage, stage)
			}
		}
	}
	o = shopAct(t, e, o, testCustomer, ShopAction{Action: "accept_trial"})
	check(courseDuration)
	o = shopAct(t, e, o, testOther, ShopAction{Action: "confirm_duration", LessonMinutes: 60})
	check(courseQuote)
	o = shopAct(t, e, o, testAdmin, ShopAction{Action: "quote_course", Amount: 10000})
	check("")
	bindManualImage(t, e, o.ID, "proof-lesson")
	o = shopAct(t, e, o, testCustomer, ShopAction{Action: "mark_paid", ConversationID: "assigned-chat", MessageID: "proof-lesson"})
	o = shopAct(t, e, o, testAdmin, ShopAction{Action: "confirm_received"})
	check(courseConfirmed)
	o = shopAct(t, e, o, testAdmin, ShopAction{Action: "start"})
	shopAct(t, e, o, testAdmin, ShopAction{Action: "deliver", Text: "课时结束"})
	check("")
}
