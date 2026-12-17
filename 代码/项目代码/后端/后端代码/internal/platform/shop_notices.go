// Created by Jobs on 2026年12月17日，星期四.
package platform

import (
	"context"
	"fmt"
	"log/slog"
	"time"
)

// 发给 JobsIM 的消息与工单同事务入队。超时或重启沿用同一消息 ID，避免重复发送。
type shopNotice struct {
	OrderID     string `json:"order_id"`
	Actor       User   `json:"actor"`
	PeerID      string `json:"peer_id"`
	Text        string `json:"text"`
	Receipt     string `json:"receipt,omitempty"`
	Stage       string `json:"stage,omitempty"`
	TeacherID   string `json:"teacher_id,omitempty"`
	TeacherName string `json:"teacher_name,omitempty"`
	Number      string `json:"number,omitempty"`
	Minutes     int    `json:"minutes,omitempty"`
	Voice       bool   `json:"voice,omitempty"`
}

func queueNotice(s *State, n shopNotice) string {
	if s.ShopNotices == nil {
		s.ShopNotices = map[string]shopNotice{}
	}
	id := uuid()
	s.ShopNotices[id] = n
	return id
}

// 工单推进即作废前一步的提醒，避免断网恢复后再次要求老师填时长或客服核款。
func dropObsoleteShopNotices(s *State, o *ShopOrder) {
	for id, n := range s.ShopNotices {
		if n.OrderID == o.ID && n.Receipt == "" && (o.Course == nil || n.Stage != o.Course.Stage || o.Fulfillment == "delivered") {
			delete(s.ShopNotices, id)
		}
	}
}

func queueLessonNotice(s *State, o *ShopOrder, action string) string {
	dropObsoleteShopNotices(s, o)
	c := o.Course
	n := shopNotice{OrderID: o.ID, Stage: c.Stage, Actor: User{ID: o.CoordinatorID, Role: "admin"}, PeerID: c.TeacherID}
	switch {
	case action == "accept_trial":
		n.Text = fmt.Sprintf("已收到授课申请，请进入教师工单填写授课时长。套餐 %s，订单 %s。", o.Product.Name, o.ID)
	case action == "confirm_duration":
		n.Actor = User{ID: c.TeacherID, Role: "customer"}
		n.PeerID = o.CoordinatorID
		n.Text = fmt.Sprintf("老师已确认授课时长 %d 分钟，请在订单中报价并收款。订单 %s。", c.LessonMinutes, o.ID)
	case action == "confirm_received" && c.Stage == courseConfirmed:
		n.Text = fmt.Sprintf("正式课费已收款，可安排授课。课时 %d 分钟，订单 %s。", c.LessonMinutes, o.ID)
	default:
		return ""
	}
	return queueNotice(s, n)
}

func pendingTeacherDelivery() error {
	return &Problem{503, "teacher_delivery_pending", "联系方式正在发送，系统将自动重试。请刷新订单核对送达状态"}
}

func (e *Engine) sendTeacher(ctx context.Context, u User, orderID, key string, in ShopAction) (*ShopOrder, error) {
	if u.Role != "admin" || e.shopIsolatedDemo {
		return nil, denied()
	}
	if in.TrialMinutes == 0 {
		in.TrialMinutes = 15
	}
	if in.TrialMinutes < 15 || in.TrialMinutes > 1440 || !validShopIMID(in.TeacherID) {
		return nil, invalid("请选择老师并填写 15 至 1440 的整数分钟")
	}
	digest := hash(struct {
		ID    string
		Input ShopAction
	}{orderID, in})
	receipt := receiptName(u, key)
	var noticeID string
	var replay bool
	var teacher ShopTeacher
	var linkedID string
	check := func(s *State) error {
		o := s.ShopOrders[orderID]
		if o == nil || !e.shopCanSee(u, o) || u.ID != e.shopOrderCoordinator(o) {
			return missing()
		}
		if r, ok, err := shopRepeat(s, u, key, digest); ok {
			replay = true
			if r.ResourceType == "teacher_delivery" {
				noticeID = r.ResourceID
			}
			return err
		}
		if o.Version != in.ExpectedVersion {
			return &Problem{409, "version_conflict", "订单已变化，请刷新后核对"}
		}
		if !canDispatchTeacher(o) {
			return conflict("仅可向已核收试讲费且正在等待老师的订单发送")
		}
		t, ok := e.teacherByID(s, in.TeacherID)
		if !ok || t.ID == o.OwnerID || t.ID == o.Course.TeacherID {
			return invalid("请从老师列表选择一位不同的老师")
		}
		if t.Temporary {
			uid := s.Accounts[t.ID].JobsIMUserID
			if uid == "" || linkedID != "" && uid != linkedID {
				return conflict("老师的 JobsIM 身份已变化，请重新核对")
			}
			linkedID = uid
		}
		teacher = t
		return nil
	}
	if err := e.Store.View(ctx, check); err != nil {
		return nil, err
	}
	if !replay {
		number, err := e.JobsIM.teacherNumber(ctx, u.ID, teacher.ID, linkedID)
		if err != nil {
			return nil, err
		}
		if teacher.Temporary && teacher.JobsIMNumber != number {
			return nil, conflict("JobsIM 号码与已绑定老师不一致，请核对账号")
		}
		err = e.Store.Update(ctx, func(s *State) error {
			if err := check(s); err != nil || replay {
				return err
			}
			o := s.ShopOrders[orderID]
			n := shopNotice{
				OrderID: o.ID, Actor: User{ID: u.ID, Role: u.Role}, PeerID: o.OwnerID, Receipt: receipt,
				TeacherID: teacher.ID, TeacherName: teacher.Nickname, Number: number, Minutes: in.TrialMinutes,
				Voice: in.VoiceEnabled == nil || *in.VoiceEnabled,
			}
			n.Text = fmt.Sprintf("订单 %s 已安排 %s（JobsIM 号码 %s）。请从订单进入会话，在 3 个工作日内反馈。", o.ID, n.TeacherName, n.Number)
			if n.Voice {
				n.Text += fmt.Sprintf("试讲语音时长 %d 分钟。", n.Minutes)
			}
			noticeID = queueNotice(s, n)
			o.Course.DispatchPending = true
			s.ShopReceipts[receipt] = ShopReceipt{digest, "teacher_delivery", noticeID, in.Action, u.ID, timestamp(e.Now())}
			return nil
		})
		if err != nil {
			return nil, err
		}
	}
	if noticeID != "" {
		if err := e.deliverShopNotice(ctx, noticeID); err != nil {
			return nil, pendingTeacherDelivery()
		}
	}
	return e.ShopOrder(ctx, u, orderID)
}

// 事务内只登记回执，IM 网络请求不占用商城存储锁。
func (e *Engine) deliverShopNotice(ctx context.Context, id string) error {
	var n shopNotice
	var exists bool
	err := e.Store.View(ctx, func(s *State) error {
		n, exists = s.ShopNotices[id]
		return nil
	})
	if err != nil || !exists {
		return err
	}
	req := jobsIMChatRequest{ActorID: n.Actor.ID, PeerID: n.PeerID, jobsIMChatInput: jobsIMChatInput{Action: "open"}}
	open, err := e.JobsIM.teacherRequest(ctx, req)
	if err != nil {
		return err
	}
	conv := open["conversation_id"]
	if !validShopIMID(conv) {
		return jobsIMUnavailable()
	}
	// 打开会话可能耗时，发送前复核待投递项是否仍然有效。
	if n.Receipt == "" {
		err = e.Store.View(ctx, func(s *State) error {
			_, exists = s.ShopNotices[id]
			return nil
		})
		if err != nil || !exists {
			return err
		}
	}
	req.jobsIMChatInput = jobsIMChatInput{Action: "send_text", ConversationID: conv, ClientID: id, Text: n.Text}
	sent, err := e.JobsIM.teacherRequest(ctx, req)
	if err != nil {
		return err
	}
	if !validShopIMID(sent["id"]) {
		return jobsIMUnavailable()
	}
	return e.Store.Update(ctx, func(s *State) error {
		if _, ok := s.ShopNotices[id]; !ok {
			return nil
		}
		orderID := ""
		if n.Receipt != "" {
			orderID = n.OrderID
			o := s.ShopOrders[orderID]
			if !isMentoring(o) || !o.Course.DispatchPending || o.OwnerID != n.PeerID {
				return conflict("待发送订单已变化")
			}
			c := o.Course
			if c.Stage == courseReplacing {
				c.Replacements++
			}
			now := e.Now()
			o.Events = append(o.Events, shopEvent(s, n.Actor, orderID, "send_teacher", "", c.Stage, courseTrial, now))
			c.DispatchPending = false
			c.TeacherID, c.Teacher, c.JobsIMNumber = n.TeacherID, n.TeacherName, n.Number
			c.TrialMinutes, c.VoiceEnabled = n.Minutes, n.Voice
			c.Stage, c.Sent, c.FeedbackDue = courseTrial, timestamp(now), timestamp(addWorkdays(now, 3))
			o.Updated = timestamp(now)
			o.Version++
			r := s.ShopReceipts[n.Receipt]
			r.ResourceType, r.ResourceID, r.Created = "order", o.ID, o.Updated
			s.ShopReceipts[n.Receipt] = r
		}
		if err := e.rememberShopChat(s, n.Actor, n.PeerID, orderID, conv, sent["id"]); err != nil {
			return err
		}
		delete(s.ShopNotices, id)
		return nil
	})
}

// 读写订单时另有精确的截止检查，后台任务负责无人在线期间的结单和积压通知。
func (e *Engine) RunShopMaintenance(ctx context.Context) {
	if e.shopIsolatedDemo {
		return
	}
	ticker := time.NewTicker(30 * time.Second)
	defer ticker.Stop()
	for {
		if err := e.expireTrials(ctx); err != nil && ctx.Err() == nil {
			slog.Warn("unable to expire trial orders")
		}
		var ids []string
		if e.JobsIM != nil {
			err := e.Store.View(ctx, func(s *State) error {
				for id := range s.ShopNotices {
					ids = append(ids, id)
				}
				return nil
			})
			if err != nil && ctx.Err() == nil {
				slog.Warn("unable to load shop notifications")
			}
		}
		for _, id := range ids {
			if err := e.deliverShopNotice(ctx, id); err != nil && ctx.Err() == nil {
				slog.Warn("shop notification awaiting retry")
			}
		}
		select {
		case <-ctx.Done():
			return
		case <-ticker.C:
		}
	}
}
