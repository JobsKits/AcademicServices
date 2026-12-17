// Created by Jobs on 2026年11月27日，星期五.
package platform

import "context"

type ShopImageSend struct {
	Digest         string `json:"digest"`
	ActorID        string `json:"actor_id"`
	PeerID         string `json:"peer_id"`
	ConversationID string `json:"conversation_id"`
	OrderID        string `json:"order_id,omitempty"`
	Stage          string `json:"stage,omitempty"`
	MessageID      string `json:"message_id,omitempty"`
}

func shopPaymentStage(order *ShopOrder) (string, error) {
	if order.Course == nil {
		return "service", nil
	}
	return shopCoursePaymentScope(order)
}

// Reserve before forwarding so an unknown send result can only be retried in its original scope.
func (e *Engine) reserveShopImageSend(ctx context.Context, user User, peerID string, in jobsIMChatInput) (string, error) {
	if !validShopIMID(in.ClientID) || in.Data == "" {
		return "", invalid("图片发送请求缺少有效的客户端消息编号或图片")
	}
	digest := hash(struct {
		Request jobsIMChatInput
		PeerID  string
	}{in, peerID})
	key := receiptName(user, in.ClientID)
	var messageID string
	err := e.Store.Update(ctx, func(state *State) error {
		if previous, exists := state.ShopImageSends[key]; exists {
			if previous.Digest != digest {
				return &Problem{409, "idempotency_conflict", "同一图片发送编号已用于另外的消息或订单"}
			}
			messageID = previous.MessageID
			return nil
		}
		send := ShopImageSend{
			Digest: digest, ActorID: user.ID, PeerID: peerID, ConversationID: in.ConversationID, OrderID: in.OrderID,
		}
		if order := state.ShopOrders[in.OrderID]; order != nil &&
			user.Role == "customer" && user.ID == order.OwnerID && peerID == e.shopOrderCoordinator(order) &&
			order.Status == "pending_payment" && e.shopManualStatus(order) == "pending_payment" {
			send.Stage, _ = shopPaymentStage(order)
		}
		if state.ShopImageSends == nil {
			state.ShopImageSends = make(map[string]ShopImageSend)
		}
		state.ShopImageSends[key] = send
		return nil
	})
	return messageID, err
}

func (e *Engine) finishShopImageSend(ctx context.Context, user User, clientID, messageID string) error {
	key := receiptName(user, clientID)
	return e.Store.Update(ctx, func(state *State) error {
		send, exists := state.ShopImageSends[key]
		if !exists {
			return jobsIMUnavailable()
		}
		if send.MessageID == messageID {
			return nil
		}
		if send.MessageID != "" {
			return conflict("同一次图片发送返回了不同的消息")
		}
		for _, other := range state.ShopImageSends {
			if other.ConversationID == send.ConversationID && other.MessageID == messageID {
				return conflict("图片消息已绑定原发送范围")
			}
		}
		send.MessageID = messageID
		state.ShopImageSends[key] = send
		return e.rememberShopChat(state, user, send.PeerID, send.OrderID, send.ConversationID, messageID)
	})
}

func verifyShopImageScope(state *State, actorID, peerID, orderID, stage, conversationID, messageID string) error {
	for _, send := range state.ShopImageSends {
		if send.ActorID == actorID && send.PeerID == peerID && send.OrderID == orderID && send.Stage == stage &&
			send.ConversationID == conversationID && send.MessageID == messageID {
			return nil
		}
	}
	return invalid("请在本订单当前付款阶段发送截图，再标记已付款")
}
