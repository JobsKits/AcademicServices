// Created by Jobs on 2026年11月27日，星期五.
package platform

import (
	"crypto/sha256"
	"crypto/x509"
	"encoding/hex"
	"encoding/json"
	"encoding/pem"
	"io"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strings"
	"sync/atomic"
	"testing"
)

const testJobsIMHostToken = "test-jobsim-host-token-at-least-32"

func TestJobsIMKitsWidgetPinSurvivesSourceRemoval(t *testing.T) {
	var requests atomic.Int64
	upstream := httptest.NewTLSServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		requests.Add(1)
		http.NotFound(w, r)
	}))
	defer upstream.Close()
	path := filepath.Join(t.TempDir(), "组件 副本.js")
	source := []byte("window.JobsIMDirectChat = {};")
	if err := os.WriteFile(path, source, 0600); err != nil {
		t.Fatal(err)
	}
	hash := sha256.Sum256(source)
	if _, err := loadJobsIMWidget(path, strings.Repeat("0", 64)); err == nil {
		t.Fatal("an unexpected browser asset SHA-256 was accepted")
	}
	pinned, err := loadJobsIMWidget(path, hex.EncodeToString(hash[:]))
	if err != nil {
		t.Fatal(err)
	}
	if err := os.Remove(path); err != nil {
		t.Fatal(err)
	}
	api := NewAPI(NewEngine(NewMemoryStore()), Config{
		Environment: "test", JobsIMBaseURL: upstream.URL, JobsIMHostToken: testJobsIMHostToken, JobsIMWidget: pinned,
	})
	response := httptest.NewRecorder()
	api.ServeHTTP(response, httptest.NewRequest("GET", "/api/v1/jobsim/widget.js", nil))
	if response.Code != http.StatusOK || response.Body.String() != string(source) || requests.Load() != 0 {
		t.Fatalf("selected local script was not served: status=%d, upstream calls=%d", response.Code, requests.Load())
	}
}

func TestJointDebugUsesSyntheticPaymentAndScopedJobsIMCA(t *testing.T) {
	upstream := httptest.NewTLSServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.URL.Path != "/JobsIMHostChat.js" {
			http.NotFound(w, r)
			return
		}
		w.Header().Set("Content-Type", "text/javascript")
		_, _ = io.WriteString(w, "window.fixture = true;")
	}))
	defer upstream.Close()
	caFile := filepath.Join(t.TempDir(), "jobsim-ca.pem")
	certificate := pem.EncodeToMemory(&pem.Block{Type: "CERTIFICATE", Bytes: upstream.Certificate().Raw})
	if err := os.WriteFile(caFile, certificate, 0600); err != nil {
		t.Fatal(err)
	}
	env := map[string]string{
		"APP_ENV": "debug", "PAYMENT_MODE": "", "DEMO_MODE": "0", "LAN_DEBUG_HTTPS": "0",
		"LOCAL_TLS_CERT": "/fixture/server.pem", "LOCAL_TLS_KEY": "/fixture/server.key",
		"LISTEN_ADDR": "127.0.0.1:18736", "DATA_DIR": t.TempDir(),
		"DATABASE_URL": "postgres://127.0.0.1/academic_debug_fixture", "ACADEMIC_DEPLOYMENT_STORAGE": "isolated",
		"CORS_ORIGINS": "", "SHOP_PAYMENT_QR": "", "JOBS_IM_BASE_URL": upstream.URL,
		"JOBS_IM_HOST_CHAT_TOKEN": testJobsIMHostToken, "JOBS_IM_CA_FILE": caFile,
		"ADMIN_PASSWORD": "debug-coordinator-test", "DEMO_CUSTOMER_PASSWORD": "debug-student-test",
	}
	for key, value := range env {
		t.Setenv(key, value)
	}
	c, err := LoadConfig()
	if err != nil || c.PaymentMode != "manual" {
		t.Fatalf("debug configuration: %s, %v", c.PaymentMode, err)
	}
	server := httptest.NewTLSServer(NewAPI(NewEngine(NewMemoryStore()), c))
	defer server.Close()
	for endpoint, contentType := range map[string]string{
		"/api/v1/shop-payment-qr":  "image/png",
		"/api/v1/jobsim/widget.js": "text/javascript; charset=utf-8",
	} {
		response, err := server.Client().Get(server.URL + endpoint)
		if err != nil {
			t.Fatal(err)
		}
		body, err := io.ReadAll(response.Body)
		response.Body.Close()
		if err != nil || response.StatusCode != http.StatusOK || response.Header.Get("Content-Type") != contentType || len(body) == 0 {
			t.Fatalf("%s: %d, %s, %v", endpoint, response.StatusCode, response.Header.Get("Content-Type"), err)
		}
		if contentType == "image/png" && string(body) != string(embeddedDebugPaymentCard) {
			t.Fatal("debug served the wrong payment asset")
		}
	}
	for key, value := range map[string]string{
		"JOBS_IM_BASE_URL": "https://jobsim.example.invalid",
		"LISTEN_ADDR":      "0.0.0.0:18736",
		"SHOP_PAYMENT_QR":  caFile,
		"DATA_DIR":         "./data",
		"APP_ENV":          "production",
	} {
		t.Run(key, func(t *testing.T) {
			t.Setenv(key, value)
			if _, err := LoadConfig(); err == nil {
				t.Fatal("debug isolation accepted an unrelated endpoint, storage or production configuration")
			}
		})
	}
	for _, mode := range []string{"", "persistent"} {
		t.Run("reject debug storage mode="+mode, func(t *testing.T) {
			t.Setenv("ACADEMIC_DEPLOYMENT_STORAGE", mode)
			if _, err := LoadConfig(); err == nil {
				t.Fatal("debug database was accepted without isolated storage")
			}
		})
	}
	t.Run("require debug database", func(t *testing.T) {
		t.Setenv("DATABASE_URL", "")
		if _, err := LoadConfig(); err == nil {
			t.Fatal("debug was accepted without a database URL")
		}
	})
	t.Run("reject plaintext loopback JobsIM", func(t *testing.T) {
		t.Setenv("JOBS_IM_BASE_URL", "http://127.0.0.1:18737")
		if _, err := LoadConfig(); err == nil || !strings.Contains(err.Error(), "JOBS_IM_BASE_URL requires HTTPS") {
			t.Fatalf("plaintext JobsIM was accepted: %v", err)
		}
	})
	t.Setenv("LISTEN_ADDR", "192.168.1.8:18736")
	t.Setenv("LAN_DEBUG_HTTPS", "1")
	c, err = LoadConfig()
	if err != nil || NewAPI(NewEngine(NewMemoryStore()), c).engine.JobsIM == nil {
		t.Fatalf("explicit private LAN debug hid JobsIM: %v", err)
	}
}

func TestIsolatedDemoDoesNotExposeManualOrdersOrJobsIM(t *testing.T) {
	e, manualOrder, _ := testManualShopOrder(t, "editing-polish")
	server := httptest.NewServer(NewAPI(e, Config{
		Environment: "test", DemoMode: true, JobsIMBaseURL: "https://127.0.0.1:1234",
		JobsIMHostToken: testJobsIMHostToken, CustomerPassword: "demo-customer",
	}))
	defer server.Close()
	switchMode, config := request(t, server, http.MethodGet, "/api/v1/shop-config", "", "", nil)
	if switchMode != http.StatusOK || config["jobsim_enabled"] != false || config["payment_mode"] != "mock" {
		t.Fatalf("demo exposed the JobsIM connection: %d %+v", switchMode, config)
	}
	if e.JobsIM != nil {
		t.Fatal("demo kept a previously configured bridge")
	}
	for _, user := range []User{testCustomer, testAdmin} {
		orders, err := e.ShopOrders(testCtx, user)
		if err != nil || len(orders) != 0 {
			t.Fatalf("demo exposed a manual order: %+v, %v", orders, err)
		}
		if _, err = e.ShopOrder(testCtx, user, manualOrder.ID); err == nil || ProblemOf(err).Status != http.StatusNotFound {
			t.Fatalf("manual order was directly accessible: %v", err)
		}
	}
	if status, _ := request(t, server, http.MethodGet, "/api/v1/shop-payment-qr", "", "", nil); status != http.StatusNotFound {
		t.Fatalf("demo exposed a real payment image: %d", status)
	}
}

func testShopProofBridge(t *testing.T) (*JobsIMBridge, *atomic.Int32) {
	t.Helper()
	var requests atomic.Int32
	server := httptest.NewTLSServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		requests.Add(1)
		var request jobsIMChatRequest
		err := json.NewDecoder(r.Body).Decode(&request)
		if err != nil || r.URL.Path != "/api/host-chat" || r.Method != http.MethodPost ||
			r.Header.Get("Authorization") != "Bearer "+testJobsIMHostToken ||
			request.Action != "verify" || request.ActorID != testCustomer.ID || request.PeerID != testAdmin.ID ||
			request.ConversationID != "assigned-chat" || !strings.HasPrefix(request.MessageID, "proof-") {
			w.WriteHeader(http.StatusNotFound)
			return
		}
		w.WriteHeader(http.StatusNoContent)
	}))
	t.Cleanup(server.Close)
	bridge := newJobsIMBridge(server.URL, testJobsIMHostToken)
	bridge.trustDebugCA(jobsIMFixtureRoots(server))
	return bridge, &requests
}

func jobsIMFixtureRoots(server *httptest.Server) *x509.CertPool {
	roots := x509.NewCertPool()
	roots.AddCert(server.Certificate())
	return roots
}

func testManualShopOrder(t *testing.T, productID string) (*Engine, *ShopOrder, *atomic.Int32) {
	t.Helper()
	e := NewEngine(NewMemoryStore())
	e.PaymentMode = "manual"
	bridge, calls := testShopProofBridge(t)
	e.JobsIM = bridge
	order, err := e.CreateShopOrder(testCtx, testCustomer, uuid(), ShopCreateInput{ProductID: productID, ProductVersion: 1})
	if err != nil || order.PaymentStatus != "pending_payment" || order.CoordinatorID != testAdmin.ID {
		t.Fatalf("creation: %+v %v", order, err)
	}
	return e, order, calls
}

func reserveManualImage(t *testing.T, e *Engine, orderID string) jobsIMChatInput {
	t.Helper()
	input := jobsIMChatInput{Action: "send_image", OrderID: orderID, ConversationID: "assigned-chat", ClientID: uuid(), Data: "Zml4dHVyZQ=="}
	if result, err := e.reserveShopImageSend(testCtx, testCustomer, testAdmin.ID, input); err != nil || result != "" {
		t.Fatalf("reserve image: %s, %v", result, err)
	}
	return input
}

func bindManualImage(t *testing.T, e *Engine, orderID, messageID string) {
	t.Helper()
	input := reserveManualImage(t, e, orderID)
	if err := e.finishShopImageSend(testCtx, testCustomer, input.ClientID, messageID); err != nil {
		t.Fatal(err)
	}
}

func TestManualShopPaymentProofAndRemarkVisibility(t *testing.T) {
	e, order, verifies := testManualShopOrder(t, "editing-polish")
	action := ShopAction{Action: "mark_paid", ExpectedVersion: order.Version, ConversationID: "assigned-chat", MessageID: "other-message"}
	if _, err := e.ActShopOrder(testCtx, testCustomer, order.ID, uuid(), action); ProblemOf(err).Status != 422 {
		t.Fatal("unverified attachment accepted", err)
	}
	action.MessageID = "proof-first"
	if _, err := e.ActShopOrder(testCtx, testAdmin, order.ID, uuid(), action); ProblemOf(err).Status != 403 {
		t.Fatal("coordinator was able to mark payment on behalf of payer", err)
	}
	if _, err := e.ActShopOrder(testCtx, testAdmin, order.ID, uuid(), ShopAction{Action: "confirm_received", ExpectedVersion: order.Version}); ProblemOf(err).Status != 409 {
		t.Fatal("coordinator confirmed before payment was marked", err)
	}
	e.PaymentMode = "mock"
	if _, err := e.ActShopOrder(testCtx, testCustomer, order.ID, uuid(), ShopAction{Action: "pay", Channel: "wechat", ExpectedVersion: order.Version}); ProblemOf(err).Status != 503 {
		t.Fatal("manual order was eligible for a mock payment", err)
	}
	e.PaymentMode = "manual"
	bindManualImage(t, e, order.ID, "proof-first")
	second, err := e.CreateShopOrder(testCtx, testCustomer, uuid(), ShopCreateInput{ProductID: "editing-polish", ProductVersion: 1})
	if err != nil {
		t.Fatal(err)
	}
	wrongOrder := action
	wrongOrder.ExpectedVersion = second.Version
	callsBeforeWrongOrder := verifies.Load()
	if _, err := e.ActShopOrder(testCtx, testCustomer, second.ID, uuid(), wrongOrder); ProblemOf(err).Status != 422 || verifies.Load() != callsBeforeWrongOrder {
		t.Fatal("unused proof from another order accepted or forwarded to JobsIM", err)
	}
	key := uuid()
	paid, err := e.ActShopOrder(testCtx, testCustomer, order.ID, key, action)
	if err != nil || paid.Status != "pending_payment" || paid.PaymentStatus != "paid" || paid.Payment != nil || paid.PaymentProof.MessageID != "proof-first" {
		t.Fatalf("mark: %+v %v", paid, err)
	}
	calls := verifies.Load()
	replayed, err := e.ActShopOrder(testCtx, testCustomer, order.ID, key, action)
	if err != nil || replayed.Version != paid.Version || verifies.Load() != calls {
		t.Fatalf("replay performed an extra write or upload verification: %+v %v", replayed, err)
	}
	otherAdmin := User{ID: "other-admin", Role: "admin"}
	confirm := ShopAction{Action: "confirm_received", ExpectedVersion: paid.Version}
	if _, err := e.ActShopOrder(testCtx, otherAdmin, paid.ID, uuid(), confirm); ProblemOf(err).Status != 403 {
		t.Fatal("unassigned operator confirmed receipt", err)
	}
	confirmed := shopAct(t, e, paid, testAdmin, confirm)
	if confirmed.PaymentStatus != "received" || confirmed.Status != "pending_completion" || confirmed.Received == "" || confirmed.Payment != nil {
		t.Fatalf("receipt did not enter fulfillment without platform accounting: %+v", confirmed)
	}
	buyerRemark := shopAct(t, e, confirmed, testCustomer, ShopAction{Action: "save_remark", Text: "付款方备注"})
	if len(buyerRemark.Remarks) != 1 || !buyerRemark.Remarks[0].Visible {
		t.Fatal("new remark is not visible by default")
	}
	private := false
	buyerRemark = shopAct(t, e, buyerRemark, testCustomer, ShopAction{Action: "save_remark", Text: "buyer-private-text", Visible: &private})
	coordinatorRemark := shopAct(t, e, buyerRemark, testAdmin, ShopAction{Action: "save_remark", Text: "协调方备注"})
	wire, err := json.Marshal(coordinatorRemark)
	if err != nil || len(coordinatorRemark.Remarks) != 1 || strings.Contains(string(wire), "buyer-private-text") {
		t.Fatalf("private remark leaked into the counterpart view or event list: %s, %v", wire, err)
	}
	payerView, err := e.ShopOrder(testCtx, testCustomer, confirmed.ID)
	if err != nil || len(payerView.Remarks) != 2 || payerView.Remarks[0].Visible {
		t.Fatalf("payer view lost original remark: %+v %v", payerView, err)
	}
	unassignedView, err := e.ShopOrder(testCtx, otherAdmin, confirmed.ID)
	if err != nil || len(unassignedView.Remarks) != 0 || unassignedView.PaymentProof != nil || len(unassignedView.PaymentProofs) != 0 {
		t.Fatalf("order collaboration exposed to unassigned operator: %+v %v", unassignedView, err)
	}
}

func TestLegacyManualCourseRequiresSeparateTrialAndFormalReceipts(t *testing.T) {
	e, order, _ := testManualShopOrder(t, "graduation-outline")
	// 论文提纲新单直接收款，升级前已约定的试听合同继续按原条款履行。
	if order.Course != nil {
		t.Fatal("new direct-service order unexpectedly requires a trial")
	}
	if err := e.Store.Update(testCtx, func(s *State) error {
		s.ShopOrders[order.ID].Course = &ShopCourse{Stage: courseAwaitingAssignment, TrialAmount: 990, TrialMinutes: 10}
		return nil
	}); err != nil {
		t.Fatal(err)
	}
	order, _ = e.ShopOrder(testCtx, testCustomer, order.ID)
	if order.Course == nil || order.Course.Stage != "awaiting_assignment" || order.Course.TrialAmount != 990 || order.Course.TrialMinutes != 10 {
		t.Fatalf("trial terms %+v", order.Course)
	}
	order = shopAct(t, e, order, testAdmin, ShopAction{Action: "assign_teacher", Teacher: "王老师"})
	bindManualImage(t, e, order.ID, "proof-trial")
	stillSending := reserveManualImage(t, e, order.ID)
	order = shopAct(t, e, order, testCustomer, ShopAction{Action: "mark_paid", ConversationID: "assigned-chat", MessageID: "proof-trial"})
	order = shopAct(t, e, order, testAdmin, ShopAction{Action: "confirm_received"})
	if order.Course.Stage != "trial" || order.Status != "pending_payment" {
		t.Fatalf("trial payment authorized full course: %+v", order)
	}
	order = shopAct(t, e, order, testAdmin, ShopAction{Action: "complete_trial"})
	order = shopAct(t, e, order, testCustomer, ShopAction{Action: "accept_trial"})
	if order.Course.Stage != "course_payment" || order.PaymentStatus != "pending_payment" || order.PaymentProof != nil || order.Amount != 49800 {
		t.Fatalf("formal terms %+v", order)
	}
	if _, err := e.reserveShopImageSend(testCtx, testCustomer, testAdmin.ID, stillSending); err != nil {
		t.Fatalf("same image could not be retried after payment phase change: %v", err)
	}
	if err := e.finishShopImageSend(testCtx, testCustomer, stillSending.ClientID, "proof-unused-trial"); err != nil {
		t.Fatal(err)
	}
	for _, image := range []string{"proof-trial", "proof-unused-trial"} {
		crossStage := ShopAction{Action: "mark_paid", ExpectedVersion: order.Version, ConversationID: "assigned-chat", MessageID: image}
		if _, err := e.ActShopOrder(testCtx, testCustomer, order.ID, uuid(), crossStage); ProblemOf(err).Status != 422 {
			t.Fatal("trial proof accepted for the formal course", err)
		}
	}
	order = shopAct(t, e, order, testAdmin, ShopAction{Action: "schedule_course", Schedule: "周六 10:00"})
	bindManualImage(t, e, order.ID, "proof-formal")
	order = shopAct(t, e, order, testCustomer, ShopAction{Action: "mark_paid", ConversationID: "assigned-chat", MessageID: "proof-formal"})
	order = shopAct(t, e, order, testAdmin, ShopAction{Action: "confirm_received"})
	if order.Course.Stage != "course_confirmed" || len(order.PaymentProofs) != 2 || order.PaymentProofs[0].Stage != "trial" || order.PaymentProofs[1].Stage != "course" {
		t.Fatalf("both receipts were not retained: %+v", order)
	}
	order = shopAct(t, e, order, testAdmin, ShopAction{Action: "start"})
	if order.Fulfillment != "in_progress" {
		t.Fatal(order)
	}
}

func TestManualShopHTTPRelayAndQR(t *testing.T) {
	var sendCount atomic.Int32
	upstream := httptest.NewTLSServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.URL.Path == "/JobsIMHostChat.js" {
			w.Header().Set("Content-Type", "text/javascript")
			_, _ = io.WriteString(w, "export const fixture = true;")
			return
		}
		var input jobsIMChatRequest
		err := json.NewDecoder(r.Body).Decode(&input)
		if err != nil || r.URL.Path != "/api/host-chat" || input.ActorID != "customer" || input.PeerID != "admin" || input.OrderID != "" ||
			r.Header.Get("Authorization") != "Bearer "+testJobsIMHostToken {
			w.WriteHeader(http.StatusForbidden)
			return
		}
		switch input.Action {
		case "open":
			_, _ = io.WriteString(w, `{"conversation_id":"assigned-chat"}`)
		case "messages":
			_, _ = io.WriteString(w, `{"items":[{"id":"proof-one","own":true,"image":true}]}`)
		case "send_image":
			sendCount.Add(1)
			_, _ = io.WriteString(w, `{"id":"proof-one"}`)
		case "verify":
			w.WriteHeader(http.StatusNoContent)
		default:
			w.WriteHeader(http.StatusBadRequest)
		}
	}))
	defer upstream.Close()
	server := httptest.NewServer(NewAPI(NewEngine(NewMemoryStore()), Config{
		Environment: "test", PaymentMode: "manual", JobsIMBaseURL: upstream.URL,
		JobsIMDebugRoots: jobsIMFixtureRoots(upstream),
		JobsIMHostToken:  testJobsIMHostToken, CustomerPassword: "demo-customer", AdminPassword: "demo-admin-change-me",
	}))
	defer server.Close()
	status, config := request(t, server, http.MethodGet, "/api/v1/shop-config", "", "", nil)
	if status != http.StatusOK || config["payment_mode"] != "manual" || config["version"] != "1.0.0" || config["jobsim_enabled"] != true {
		t.Fatalf("config %d %+v", status, config)
	}
	token := loginToken(t, server, "customer")
	status, chat := request(t, server, http.MethodPost, "/api/v1/jobsim/chat", token, "", map[string]string{"action": "open"})
	if status != http.StatusOK || chat["conversation_id"] != "assigned-chat" {
		t.Fatalf("open %d %+v", status, chat)
	}
	status, chat = request(t, server, http.MethodPost, "/api/v1/jobsim/chat", token, "", map[string]string{"action": "messages", "conversation_id": "assigned-chat"})
	if messages, ok := chat["messages"].([]any); status != http.StatusOK || !ok || len(messages) != 1 {
		t.Fatalf("messages %d %+v", status, chat)
	}
	status, created := request(t, server, http.MethodPost, "/api/v1/shop-orders", token, uuid(), ShopCreateInput{ProductID: "editing-polish", ProductVersion: 1})
	if status != http.StatusCreated {
		t.Fatalf("order %d %+v", status, created)
	}
	order := created["order"].(map[string]any)
	orderID := order["id"].(string)
	input := jobsIMChatInput{Action: "send_image", ClientID: uuid(), OrderID: orderID, ConversationID: "assigned-chat", Data: "Zml4dHVyZQ=="}
	for range 2 {
		status, sent := request(t, server, http.MethodPost, "/api/v1/jobsim/chat", token, "", input)
		if status != http.StatusOK || sent["id"] != "proof-one" {
			t.Fatalf("send image %d %+v", status, sent)
		}
	}
	if sendCount.Load() != 1 {
		t.Fatalf("expected one upstream send, got %d", sendCount.Load())
	}
	input.OrderID = ""
	status, resent := request(t, server, http.MethodPost, "/api/v1/jobsim/chat", token, "", input)
	if status != http.StatusConflict {
		t.Fatalf("client nonce replay escaped its original order %d %+v", status, resent)
	}
	status, paid := request(t, server, http.MethodPost, "/api/v1/shop-orders/"+orderID+"/actions", token, uuid(), ShopAction{
		Action: "mark_paid", ExpectedVersion: int(order["version"].(float64)), ConversationID: "assigned-chat", MessageID: "proof-one",
	})
	if status != http.StatusOK || paid["order"].(map[string]any)["payment_status"] != "paid" {
		t.Fatalf("mark on original order with unchanged version %d %+v", status, paid)
	}
	for route, contentType := range map[string]string{
		"/api/v1/shop-payment-qr":  "image/jpeg",
		"/api/v1/jobsim/widget.js": "text/javascript; charset=utf-8",
	} {
		response, err := server.Client().Get(server.URL + route)
		if err != nil {
			t.Fatal(err)
		}
		_ = response.Body.Close()
		if response.StatusCode != http.StatusOK || response.Header.Get("Content-Type") != contentType {
			t.Fatalf("%s: %d %v", route, response.StatusCode, response.Header)
		}
	}
}

func TestManualIncompleteImageSendRetainsScopeAfterRestart(t *testing.T) {
	directory := t.TempDir()
	file, err := OpenFileStore(directory)
	if err != nil {
		t.Fatal(err)
	}
	e := NewEngine(file)
	e.PaymentMode = "manual"
	order, err := e.CreateShopOrder(testCtx, testCustomer, uuid(), ShopCreateInput{ProductID: "editing-polish", ProductVersion: 1})
	if err != nil {
		file.Close()
		t.Fatal(err)
	}
	input := reserveManualImage(t, e, order.ID)
	file.Close()

	reopened, err := OpenFileStore(directory)
	if err != nil {
		t.Fatal(err)
	}
	defer reopened.Close()
	e = NewEngine(reopened)
	e.PaymentMode = "manual"
	e.JobsIM, _ = testShopProofBridge(t)
	changed := input
	changed.OrderID = ""
	if _, err := e.reserveShopImageSend(testCtx, testCustomer, testAdmin.ID, changed); ProblemOf(err).Status != 409 {
		t.Fatal("lost response could change upload scope after restart", err)
	}
	if messageID, err := e.reserveShopImageSend(testCtx, testCustomer, testAdmin.ID, input); err != nil || messageID != "" {
		t.Fatalf("original send could not be retried: %q %v", messageID, err)
	}
	if err := e.finishShopImageSend(testCtx, testCustomer, input.ClientID, "proof-recovered"); err != nil {
		t.Fatal(err)
	}
	paid := shopAct(t, e, order, testCustomer, ShopAction{Action: "mark_paid", ConversationID: "assigned-chat", MessageID: "proof-recovered"})
	if paid.PaymentStatus != "paid" || paid.PaymentProof.Stage != "service" {
		t.Fatalf("original service payment scope was lost: %+v", paid)
	}
}
