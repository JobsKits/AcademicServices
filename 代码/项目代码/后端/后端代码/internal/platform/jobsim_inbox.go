// Created by Jobs on 2026年12月14日，星期一.
package platform

import (
	"cmp"
	"context"
	"slices"
	"strings"
	"time"
)

// JobsIM 持有消息和图片。商店只记录宿主确认的会话双方、授权来源和回执编号。
type ShopChat struct {
	CustomerID    string              `json:"customer_id"`
	CoordinatorID string              `json:"coordinator_id"`
	Direct        bool                `json:"direct,omitempty"`
	OrderID       string              `json:"order_id,omitempty"`
	LastSender    string              `json:"last_sender,omitempty"`
	Receipts      map[string]struct{} `json:"receipts,omitempty"`
	Updated       time.Time           `json:"updated"`
}

type shopInboxRow struct {
	ConversationID string    `json:"conversation_id"`
	PeerID         string    `json:"peer_id"`
	PeerRole       string    `json:"peer_role"`
	CustomerName   string    `json:"customer_name"`
	LastSender     string    `json:"last_sender"`
	Updated        time.Time `json:"updated_at"`
}

func (e *Engine) rememberShopChat(s *State, actor User, peerID, orderID, conversationID, messageID string) error {
	customer, coordinator := actor.ID, peerID
	if actor.Role == "admin" {
		customer, coordinator = peerID, actor.ID
	}
	chat, exists := s.ShopChats[conversationID]
	if exists && (chat.CustomerID != customer || chat.CoordinatorID != coordinator) {
		return jobsIMUnavailable()
	}
	if !exists {
		chat = ShopChat{CustomerID: customer, CoordinatorID: coordinator, Updated: e.Now().UTC()}
	}
	// 客户端可能在收到对方回复后重试旧请求。重放的回执不能把已回复改回待回复。
	if _, replay := chat.Receipts[messageID]; replay {
		return nil
	}
	// 同一对参与者可能从首页及订单进入同一条私聊。后台回复不能将订单授权升级为首页授权。
	if orderID != "" {
		chat.OrderID = orderID
	} else if _, teacher := e.teacherByID(s, customer); actor.Role == "customer" || (teacher && actor.ID == e.shopDefaultCoordinator()) {
		chat.Direct = true
	}
	if messageID != "" {
		if chat.Receipts == nil {
			chat.Receipts = make(map[string]struct{})
		}
		chat.Receipts[messageID] = struct{}{}
		chat.LastSender, chat.Updated = actor.Role, e.Now().UTC()
	}
	if s.ShopChats == nil {
		s.ShopChats = make(map[string]ShopChat)
	}
	s.ShopChats[conversationID] = chat
	return nil
}

func (e *Engine) shopInboxAllows(s *State, user User, chat ShopChat) bool {
	if user.Role != "admin" || user.ID == "" || user.ID != chat.CoordinatorID || chat.CustomerID == "" {
		return false
	}
	if chat.Direct && user.ID == e.shopDefaultCoordinator() {
		return true
	}
	order := s.ShopOrders[chat.OrderID]
	return order != nil && order.OwnerID == chat.CustomerID && e.shopCanSee(user, order) &&
		cmp.Or(e.shopOrderCoordinator(order), e.shopDefaultCoordinator()) == user.ID
}

func shopChatCustomerNameByID(s *State, id string) string {
	customer, ok := s.Accounts[id]
	// 首次修改资料前，内置调试账号只保存在部署凭据中。
	if !ok && (id == "customer" || id == "customer2" || id == "customer3") {
		return id
	}
	return shopChatCustomerName(customer.User)
}

func shopChatCustomerName(user User) string {
	for _, name := range []string{user.Username, user.Name} {
		if name = strings.TrimSpace(name); name != "" && !strings.HasPrefix(strings.ToLower(name), "debug_") {
			return name
		}
	}
	return "客户"
}

func (e *Engine) inboxIdentity(s *State, id string) (string, string) {
	if teacher, ok := e.teacherByID(s, id); ok {
		return "teacher", teacher.Nickname
	}
	return "customer", shopChatCustomerNameByID(s, id)
}

func (e *Engine) shopInboxPeer(ctx context.Context, user User, conversationID string) (shopChatParticipants, error) {
	var participants shopChatParticipants
	err := e.Store.View(ctx, func(s *State) error {
		chat := s.ShopChats[conversationID]
		if !e.shopInboxAllows(s, user, chat) {
			return missing()
		}
		_, name := e.inboxIdentity(s, chat.CustomerID)
		participants = shopChatParticipants{PeerID: chat.CustomerID, CustomerName: name}
		return nil
	})
	return participants, err
}

func (e *Engine) shopInbox(ctx context.Context, user User) ([]shopInboxRow, error) {
	if user.Role != "admin" || user.ID == "" {
		return nil, denied()
	}
	if e.JobsIM == nil {
		return nil, jobsIMUnavailable()
	}
	rows := []shopInboxRow{}
	err := e.Store.View(ctx, func(s *State) error {
		for id, chat := range s.ShopChats {
			if !e.shopInboxAllows(s, user, chat) {
				continue
			}
			role, name := e.inboxIdentity(s, chat.CustomerID)
			rows = append(rows, shopInboxRow{
				ConversationID: id, CustomerName: name, PeerID: chat.CustomerID, PeerRole: role,
				LastSender: chat.LastSender, Updated: chat.Updated,
			})
		}
		return nil
	})
	slices.SortFunc(rows, func(a, b shopInboxRow) int {
		return cmp.Or(b.Updated.Compare(a.Updated), cmp.Compare(a.ConversationID, b.ConversationID))
	})
	return rows, err
}
