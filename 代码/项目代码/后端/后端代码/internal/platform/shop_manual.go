// Created by Jobs on 2026年11月27日，星期五.
package platform

import (
	"context"
	_ "embed"
	"io"
	"net/http"
	"os"
	"strings"
	"time"
	"unicode/utf8"
)

const shopRuntimeVersion = "1.0.0"

//go:embed Assets/wechat-payment-qr.jpg
var embeddedShopPaymentQR []byte

//go:embed Assets/debug-payment.png
var embeddedDebugPaymentCard []byte

type ShopPaymentProof struct {
	ConversationID string `json:"conversation_id"`
	MessageID      string `json:"message_id"`
	Stage          string `json:"stage"`
	Declared       string `json:"declared_at"`
	Received       string `json:"received_at,omitempty"`
}

type ShopRemark struct {
	AuthorRole string `json:"author_role"`
	Text       string `json:"text"`
	Visible    bool   `json:"visible"`
	Updated    string `json:"updated_at"`
}

func (e *Engine) shopDefaultCoordinator() string {
	if e.ShopCoordinatorID != "" {
		return e.ShopCoordinatorID
	}
	return "admin"
}

func (e *Engine) shopManualStatus(order *ShopOrder) string {
	if order.PaymentStatus != "" {
		return order.PaymentStatus
	}
	if e.PaymentMode == "manual" && order.Status == "pending_payment" && order.Payment == nil {
		return "pending_payment"
	}
	return ""
}

func (e *Engine) shopOrderCoordinator(order *ShopOrder) string {
	if order.CoordinatorID != "" {
		return order.CoordinatorID
	}
	if e.shopManualStatus(order) != "" {
		return e.shopDefaultCoordinator()
	}
	return ""
}

func shopParticipantRole(user User, order *ShopOrder, coordinator string) string {
	switch {
	case user.Role == "customer" && user.ID == order.OwnerID:
		return "payer"
	case user.Role == "admin" && user.ID == coordinator:
		return "coordinator"
	default:
		return ""
	}
}

func validShopIMID(value string) bool {
	if value == "" || len(value) > 128 {
		return false
	}
	for _, r := range value {
		if r >= 'a' && r <= 'z' || r >= 'A' && r <= 'Z' || r >= '0' && r <= '9' || r == '-' || r == '_' {
			continue
		}
		return false
	}
	return true
}

func (e *Engine) shopManualActor(user User, order *ShopOrder) (string, error) {
	if order == nil || !e.shopCanSee(user, order) {
		return "", missing()
	}
	role := shopParticipantRole(user, order, e.shopOrderCoordinator(order))
	if role == "" {
		return "", denied()
	}
	if e.shopManualStatus(order) == "" {
		return "", conflict("订单不使用人工确认付款")
	}
	return role, nil
}

// Verify before the write transaction. Store access must not wait on JobsIM.
func (e *Engine) verifyShopPaymentProof(ctx context.Context, user User, orderID, key, digest string, in ShopAction) error {
	var peerID string
	err := e.Store.View(ctx, func(state *State) error {
		order := state.ShopOrders[orderID]
		role, err := e.shopManualActor(user, order)
		if err != nil {
			return err
		}
		if role != "payer" {
			return denied()
		}
		if _, repeated, err := shopRepeat(state, user, key, digest); repeated {
			return err
		}
		if order.Version != in.ExpectedVersion {
			return &Problem{409, "version_conflict", "订单已变化，请刷新后核对"}
		}
		if e.shopManualStatus(order) != "pending_payment" || order.Status != "pending_payment" {
			return conflict("订单当前不可标记为已付款")
		}
		stage, err := shopPaymentStage(order)
		if err != nil {
			return err
		}
		peerID = e.shopOrderCoordinator(order)
		return verifyShopImageScope(state, user.ID, peerID, order.ID, stage, in.ConversationID, in.MessageID)
	})
	if err != nil || peerID == "" {
		return err
	}
	return e.JobsIM.verifyImage(ctx, user.ID, peerID, in.ConversationID, in.MessageID)
}

func (e *Engine) actShopManualPayment(ctx context.Context, user User, orderID, key string, in ShopAction) (*ShopOrder, error) {
	digest := hash(struct {
		ID    string
		Input ShopAction
	}{orderID, in})
	if in.Action == "mark_paid" {
		if !validShopIMID(in.ConversationID) || !validShopIMID(in.MessageID) {
			return nil, invalid("请从本订单关联会话选择一张已发送的付款截图")
		}
		if err := e.verifyShopPaymentProof(ctx, user, orderID, key, digest, in); err != nil {
			return nil, err
		}
	}
	var result *ShopOrder
	var noticeID string
	err := e.Store.Update(ctx, func(state *State) error {
		order := state.ShopOrders[orderID]
		role := "teacher"
		if in.Action != "confirm_duration" {
			var err error
			role, err = e.shopManualActor(user, order)
			if err != nil {
				return err
			}
		} else if !e.isAssignedTeacher(user, order) {
			return denied()
		}
		if _, repeated, err := shopRepeat(state, user, key, digest); repeated {
			if err == nil {
				result = e.publicShopOrder(order, user)
			}
			return err
		}
		if order.Version != in.ExpectedVersion {
			return &Problem{409, "version_conflict", "订单已变化，请刷新后核对"}
		}
		order.PaymentStatus, order.CoordinatorID = e.shopManualStatus(order), e.shopOrderCoordinator(order)
		now := e.Now()
		before := order.Status + ":" + order.PaymentStatus
		switch in.Action {
		case "mark_paid":
			if role != "payer" {
				return denied()
			}
			if err := markShopPaymentPaid(state, order, user.ID, in, now); err != nil {
				return err
			}
		case "confirm_received":
			if role != "coordinator" {
				return denied()
			}
			if err := confirmShopPaymentReceived(state, order, now); err != nil {
				return err
			}
		case "save_remark":
			if err := saveShopRemark(order, role, in, now); err != nil {
				return err
			}
		default:
			handled, err := e.applyShopCourseAction(user, order, in, now)
			if err != nil {
				return err
			}
			if !handled {
				return invalid("未知商城动作")
			}
		}
		if isMentoring(order) {
			noticeID = queueLessonNotice(state, order, in.Action)
		}
		order.Version++
		order.Updated = timestamp(now)
		// Private remarks must never leak through the shared order event stream.
		order.Events = append(order.Events, shopEvent(state, user, orderID, in.Action, "", before, order.Status+":"+order.PaymentStatus, now))
		state.ShopReceipts[receiptName(user, key)] = ShopReceipt{digest, "order", orderID, in.Action, user.ID, timestamp(now)}
		result = e.publicShopOrder(order, user)
		return nil
	})
	if err == nil && noticeID != "" {
		// 工单已落库，通知失败留队重试，不要求客服重复核款。
		_ = e.deliverShopNotice(ctx, noticeID)
	}
	return result, err
}

func markShopPaymentPaid(state *State, order *ShopOrder, actorID string, in ShopAction, now time.Time) error {
	if order.Status != "pending_payment" || order.PaymentStatus != "pending_payment" {
		return conflict("订单当前不可标记为已付款")
	}
	stage, err := shopPaymentStage(order)
	if err != nil {
		return err
	}
	if err := verifyShopImageScope(state, actorID, order.CoordinatorID, order.ID, stage, in.ConversationID, in.MessageID); err != nil {
		return err
	}
	for _, other := range state.ShopOrders {
		for _, proof := range other.PaymentProofs {
			if proof.ConversationID == in.ConversationID && proof.MessageID == in.MessageID {
				return conflict("这张截图消息已关联一笔付款，请发送本次付款截图")
			}
		}
	}
	proof := ShopPaymentProof{
		ConversationID: in.ConversationID,
		MessageID:      in.MessageID,
		Stage:          stage,
		Declared:       timestamp(now),
	}
	order.Paid = proof.Declared
	order.PaymentStatus = "paid"
	order.PaymentProof = &proof
	order.PaymentProofs = append(order.PaymentProofs, proof)
	return nil
}

func confirmShopPaymentReceived(state *State, order *ShopOrder, now time.Time) error {
	if order.Status != "pending_payment" || order.PaymentStatus != "paid" || order.PaymentProof == nil || len(order.PaymentProofs) == 0 {
		return conflict("请先由付款人提交付款截图并标记已付款")
	}
	// new 只跟随该买方首次核收的订单，复购和正式课二次收款均不重置。
	if len(order.PaymentProofs) == 1 {
		for _, prior := range state.ShopOrders {
			if prior.ID != order.ID && prior.OwnerID == order.OwnerID &&
				(prior.Received != "" || len(prior.PaymentProofs) > 0 && prior.PaymentProofs[0].Received != "") {
				order.ReturningBuyer = true
				break
			}
		}
	}
	order.Received = timestamp(now)
	order.PaymentStatus = "received"
	order.PaymentProof.Received = order.Received
	order.PaymentProofs[len(order.PaymentProofs)-1].Received = order.Received
	if acceptShopCourseReceipt(order) {
		order.Status = "pending_completion"
	}
	return nil
}

func saveShopRemark(order *ShopOrder, role string, in ShopAction, now time.Time) error {
	if utf8.RuneCountInString(in.Text) > 2000 || strings.ContainsRune(in.Text, 0) {
		return invalid("备注最多2000字")
	}
	remark := ShopRemark{AuthorRole: role, Text: in.Text, Visible: true, Updated: timestamp(now)}
	for i, previous := range order.Remarks {
		if previous.AuthorRole == role {
			remark.Visible = previous.Visible
			if in.Visible != nil {
				remark.Visible = *in.Visible
			}
			order.Remarks[i] = remark
			return nil
		}
	}
	if in.Visible != nil {
		remark.Visible = *in.Visible
	}
	order.Remarks = append(order.Remarks, remark)
	return nil
}

func jobsIMUnavailable() error {
	return &Problem{http.StatusServiceUnavailable, "jobsim_unavailable", "会话服务当前不可用，请稍后重试"}
}

func (a *API) shopPaymentQR(w http.ResponseWriter) {
	if a.engine.PaymentMode != "manual" || a.engine.shopIsolatedDemo {
		fail(w, missing())
		return
	}
	if a.config.Environment == "debug" {
		w.Header().Set("Content-Type", "image/png")
		_, _ = w.Write(embeddedDebugPaymentCard)
		return
	}
	image := embeddedShopPaymentQR
	if a.config.ShopPaymentQR != "" {
		const limit = 4 << 20
		file, err := os.Open(a.config.ShopPaymentQR)
		if err != nil {
			fail(w, &Problem{http.StatusServiceUnavailable, "payment_qr_unavailable", "微信收款码暂不可用，请联系协调人员"})
			return
		}
		defer file.Close()
		image, err = io.ReadAll(io.LimitReader(file, limit+1))
		if err != nil || len(image) > limit || http.DetectContentType(image) != "image/jpeg" {
			fail(w, &Problem{http.StatusServiceUnavailable, "payment_qr_unavailable", "微信收款码暂不可用，请联系协调人员"})
			return
		}
	}
	w.Header().Set("Content-Type", "image/jpeg")
	w.Header().Set("X-Content-Type-Options", "nosniff")
	w.Header().Set("Cache-Control", "no-store")
	_, _ = w.Write(image)
}
