// Created by Jobs on 2026年12月14日，星期一.
package platform

import (
	"context"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"strings"
	"sync"
	"testing"
)

func TestJobsIMInboxReply(t *testing.T) {
	var mu sync.Mutex
	var sent []jobsIMChatRequest
	upstream := httptest.NewTLSServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		var in jobsIMChatRequest
		if r.URL.Path != "/api/host-chat" || r.Header.Get("Authorization") != "Bearer "+testJobsIMHostToken ||
			json.NewDecoder(r.Body).Decode(&in) != nil || in.OrderID != "" ||
			!(in.ActorID == "customer" && in.PeerID == "admin" || in.ActorID == "admin" && in.PeerID == "customer") {
			w.WriteHeader(403)
			return
		}
		if in.Action == "open" {
			respond(w, 200, map[string]string{"conversation_id": "chat-one"})
			return
		}
		if in.ConversationID != "chat-one" {
			w.WriteHeader(404)
			return
		}
		mu.Lock()
		defer mu.Unlock()
		switch in.Action {
		case "send_text", "send_image":
			if in.Text == "offline" {
				w.WriteHeader(503)
				return
			}
			for _, previous := range sent {
				if previous.ClientID == in.ClientID && previous.ActorID == in.ActorID {
					respond(w, 200, map[string]string{"id": previous.ClientID})
					return
				}
			}
			sent = append(sent, in)
			respond(w, 200, map[string]string{"id": in.ClientID})
		case "messages":
			var items []map[string]any
			for _, m := range sent {
				items = append(items, map[string]any{
					"id": m.ClientID, "text": m.Text, "own": m.ActorID == in.ActorID,
					"image": m.Action == "send_image", "senderName": "debug_hidden",
				})
			}
			respond(w, 200, map[string]any{"items": items})
		default:
			w.WriteHeader(400)
		}
	}))
	defer upstream.Close()
	store := NewMemoryStore()
	server := httptest.NewServer(NewAPI(NewEngine(store), Config{
		Environment: "test", PaymentMode: "manual", JobsIMBaseURL: upstream.URL,
		JobsIMDebugRoots: jobsIMFixtureRoots(upstream), JobsIMHostToken: testJobsIMHostToken,
		CustomerPassword: "demo-customer", AdminPassword: "demo-admin-change-me",
	}))
	defer server.Close()
	customer := loginToken(t, server, "customer")
	admin := loginToken(t, server, "admin")
	chat := func(token string, body any, want int) map[string]any {
		t.Helper()
		status, out := request(t, server, http.MethodPost, "/api/v1/jobsim/chat", token, "", body)
		if status != want {
			t.Fatalf("chat status %d, want %d: %+v", status, want, out)
		}
		return out
	}
	inbox := jobsIMChatInput{Action: "inbox"}
	chat("", inbox, 401)
	chat(customer, inbox, 403)
	if rows := chat(admin, inbox, 200)["conversations"].([]any); len(rows) != 0 {
		t.Fatal(rows)
	}
	chat(admin, jobsIMChatInput{Action: "messages", ConversationID: "not-assigned"}, 404)
	chat(admin, map[string]string{"action": "messages", "peer_id": "customer", "conversation_id": "chat-one"}, 422)
	open := jobsIMChatInput{Action: "open"}
	if chat(customer, open, 200)["conversation_id"] != "chat-one" {
		t.Fatal("missing conversation")
	}
	checkRow := func(role string) {
		t.Helper()
		rows := chat(admin, inbox, 200)["conversations"].([]any)
		if len(rows) != 1 {
			t.Fatal(rows)
		}
		row := rows[0].(map[string]any)
		if row["conversation_id"] != "chat-one" || row["last_sender"] != role || row["customer_name"] == "" ||
			row["peer_id"] != "customer" || row["peer_role"] != "customer" {
			t.Fatal(row)
		}
	}
	checkRow("")
	chat(customer, jobsIMChatInput{Action: "send_text", ConversationID: "chat-one", ClientID: "hello", Text: "客户咨询内容"}, 200)
	chat(customer, open, 200)
	checkRow("customer")
	history := jobsIMChatInput{Action: "messages", ConversationID: "chat-one"}
	if msg := chat(admin, history, 200)["messages"].([]any)[0].(map[string]any); msg["own"] != false || msg["text"] != "客户咨询内容" || msg["senderName"] != "customer" {
		t.Fatal(msg)
	}
	chat(admin, jobsIMChatInput{Action: "send_text", ConversationID: "chat-one", ClientID: "reply", Text: "中间人回复内容"}, 200)
	chat(customer, jobsIMChatInput{Action: "send_text", ConversationID: "chat-one", ClientID: "hello", Text: "客户咨询内容"}, 200)
	chat(customer, jobsIMChatInput{Action: "send_text", ConversationID: "chat-one", ClientID: "error", Text: "offline"}, 503)
	checkRow("admin")
	if msg := chat(customer, history, 200)["messages"].([]any)[1].(map[string]any); msg["own"] != false || msg["text"] != "中间人回复内容" {
		t.Fatal(msg)
	}
	if status, out := request(t, server, "PUT", "/api/v1/auth/profile", customer, "", map[string]string{"username": "JobsMe"}); status != 200 {
		t.Fatal(status, out)
	}
	image := jobsIMChatInput{
		Action: "send_image", ConversationID: "chat-one", ClientID: uuid(), Data: "Zml4dHVyZQ==", Text: "图文消息",
	}
	for range 2 {
		if chat(customer, image, 200)["id"] != image.ClientID {
			t.Fatal("image retry lost its receipt")
		}
	}
	changed := image
	changed.Text = "另一条说明"
	chat(customer, changed, 409)
	checkRow("customer")
	for _, token := range []string{customer, admin} {
		items := chat(token, history, 200)["messages"].([]any)
		if len(items) != 3 {
			t.Fatalf("expected two texts and one captioned image: %+v", items)
		}
		for i, name := range []string{"JobsMe", "客服", "JobsMe"} {
			if msg := items[i].(map[string]any); msg["senderName"] != name {
				t.Fatalf("sender want %q: %+v", name, msg)
			}
		}
		msg := items[2].(map[string]any)
		if msg["image"] != true || msg["text"] != image.Text || msg["id"] != image.ClientID || msg["own"] != (token == customer) {
			t.Fatal(msg)
		}
	}
	if err := store.View(context.Background(), func(s *State) error {
		body, err := json.Marshal(s)
		if strings.Contains(string(body), "客户咨询内容") || strings.Contains(string(body), "中间人回复内容") || strings.Contains(string(body), image.Text) {
			t.Fatal("chat content leaked into shop state")
		}
		return err
	}); err != nil {
		t.Fatal(err)
	}
}

func TestJobsIMInboxScope(t *testing.T) {
	ctx := context.Background()
	engine := NewEngine(NewMemoryStore())
	admin := User{ID: "admin", Role: "admin"}
	if _, err := engine.shopInbox(ctx, admin); err == nil {
		t.Fatal("inbox available without JobsIM")
	}
	engine.JobsIM = &JobsIMBridge{}
	if err := engine.Store.Update(ctx, func(s *State) error {
		s.ShopOrders["order"] = &ShopOrder{ID: "order", OwnerID: "payer", CoordinatorID: admin.ID}
		if err := engine.rememberShopChat(s, User{ID: "payer", Role: "customer"}, admin.ID, "order", "from-order", "proof"); err != nil {
			return err
		}
		return engine.rememberShopChat(s, admin, "payer", "", "from-order", "answer")
	}); err != nil {
		t.Fatal(err)
	}
	if peer, err := engine.shopInboxPeer(ctx, admin, "from-order"); err != nil || peer.PeerID != "payer" {
		t.Fatal(peer, err)
	}
	for _, other := range []User{{ID: "someone", Role: "admin"}, {ID: "admin", Role: "customer"}} {
		if _, err := engine.shopInboxPeer(ctx, other, "from-order"); err == nil {
			t.Fatal("unauthorized", other)
		}
	}
	if err := engine.Store.Update(ctx, func(s *State) error {
		s.ShopOrders["order"].CoordinatorID = "replacement"
		return nil
	}); err != nil {
		t.Fatal(err)
	}
	if rows, err := engine.shopInbox(ctx, admin); err != nil || len(rows) != 0 {
		t.Fatal(rows, err)
	}
	if _, err := engine.shopInboxPeer(ctx, admin, "from-order"); err == nil {
		t.Fatal("lost order access")
	}
}

func TestJobsIMInboxImageAfterRestart(t *testing.T) {
	ctx := context.Background()
	directory := t.TempDir()
	store, err := OpenFileStore(directory)
	if err != nil {
		t.Fatal(err)
	}
	engine := NewEngine(store)
	customer := User{ID: "customer", Role: "customer"}
	admin := User{ID: "admin", Role: "admin"}
	image := jobsIMChatInput{
		Action: "send_image", ClientID: uuid(), ConversationID: "from-home", Data: "Zml4dHVyZQ==",
	}
	if _, err := engine.reserveShopImageSend(ctx, customer, admin.ID, image); err != nil {
		store.Close()
		t.Fatal(err)
	}
	if _, err := engine.shopInboxPeer(ctx, admin, image.ConversationID); err == nil {
		store.Close()
		t.Fatal("unconfirmed image exposed a conversation")
	}
	if err := engine.finishShopImageSend(ctx, customer, image.ClientID, "received-image"); err != nil {
		store.Close()
		t.Fatal(err)
	}
	store.Close()
	reopened, err := OpenFileStore(directory)
	if err != nil {
		t.Fatal(err)
	}
	defer reopened.Close()
	engine = NewEngine(reopened)
	engine.JobsIM = &JobsIMBridge{}
	rows, err := engine.shopInbox(ctx, admin)
	if err != nil || len(rows) != 1 || rows[0].ConversationID != image.ConversationID || rows[0].LastSender != "customer" {
		t.Fatal(rows, err)
	}
	engine.ShopCoordinatorID = "changed"
	if _, err := engine.shopInboxPeer(ctx, admin, image.ConversationID); err == nil {
		t.Fatal("former coordinator retained direct access")
	}
}
