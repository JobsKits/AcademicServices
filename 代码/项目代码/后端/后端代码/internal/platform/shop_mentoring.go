// Created by Jobs on 2026年12月17日，星期四.
package platform

import (
	"context"
	"strings"
	"time"
	"unicode/utf8"
)

const (
	courseReplacing = "awaiting_replacement"
	courseDuration  = "awaiting_duration"
	courseQuote     = "awaiting_quote"
	courseExpired   = "expired"
)

func isMentoring(o *ShopOrder) bool {
	return o != nil && o.Course != nil && o.Course.Workflow == "mentoring"
}

func (e *Engine) isAssignedTeacher(u User, o *ShopOrder) bool {
	return !e.shopIsolatedDemo && isMentoring(o) && u.Role == "customer" &&
		u.ID != "" && u.ID == o.Course.TeacherID && u.ID != o.OwnerID && o.Course.Sent != "" &&
		o.Course.Stage != courseReplacing && o.Course.Stage != courseDeclined && o.Course.Stage != courseExpired
}

func canDispatchTeacher(o *ShopOrder) bool {
	if !isMentoring(o) || o.Status != "pending_completion" || o.PaymentStatus != "received" ||
		o.Currency != "CNY" || o.Amount != mentoringTrialFee || o.Course.TrialAmount != mentoringTrialFee ||
		o.Course.TrialReceived == "" || o.PaymentProof == nil || o.PaymentProof.Stage != "trial" ||
		o.PaymentProof.Received != o.Received || o.Received != o.Course.TrialReceived ||
		o.Course.DispatchPending || o.Course.Replacements != 0 {
		return false
	}
	return (o.Course.Stage == courseAwaitingAssignment && o.Course.TeacherID == "") ||
		(o.Course.Stage == courseReplacing && o.Course.TeacherID != "")
}

func (e *Engine) projectMentoring(o *ShopOrder, u User, role string) {
	received := o.Received
	if len(o.PaymentProofs) > 0 {
		received = o.PaymentProofs[0].Received
	}
	if isMentoring(o) {
		c := o.Course
		received = c.TrialReceived
		if role != "coordinator" {
			c.Settlement, c.SettlementRef = 0, ""
			for i := range o.Events {
				if o.Events[i].Action == "record_teacher_settlement" {
					o.Events[i].Text = ""
				}
			}
		}
		if e.isAssignedTeacher(u, o) {
			// 教师仅查看授课工单，不提供买方联系方式、付款凭证或内部审计记录。
			o.Contact, o.Requirements, o.DeliveryRequirements = "", "", ""
			o.Events, o.Payment, o.Review = nil, nil, nil
			o.DeliveryText = ""
		}
	}
	o.CanSendTeacher = role == "coordinator" && canDispatchTeacher(o)
	if t, err := time.Parse(time.RFC3339Nano, received); err == nil {
		age := e.Now().Sub(t)
		o.IsNewPaid = role == "coordinator" && !o.ReturningBuyer && age >= 0 && age < 30*time.Minute
	}
	o.ReturningBuyer = false
}

// 以中国当地时间为基准，保留发送时分秒，逐个跳过周六和周日。
func addWorkdays(start time.Time, days int) time.Time {
	t := start.In(time.FixedZone("CST", 8*3600))
	for days > 0 {
		t = t.AddDate(0, 0, 1)
		if t.Weekday() != time.Saturday && t.Weekday() != time.Sunday {
			days--
		}
	}
	return t
}

func trialExpired(o *ShopOrder, now time.Time) bool {
	if !isMentoring(o) || o.Course.Stage != courseTrial {
		return false
	}
	due, err := time.Parse(time.RFC3339Nano, o.Course.FeedbackDue)
	return err == nil && now.After(due)
}

func (e *Engine) expireTrials(ctx context.Context) error {
	if e.shopIsolatedDemo {
		return nil
	}
	now := e.Now()
	found := false
	err := e.Store.View(ctx, func(s *State) error {
		for _, o := range s.ShopOrders {
			if trialExpired(o, now) {
				found = true
				break
			}
		}
		return nil
	})
	if err != nil || !found {
		return err
	}
	return e.Store.Update(ctx, func(s *State) error {
		for _, o := range s.ShopOrders {
			if !trialExpired(o, now) {
				continue
			}
			o.Events = append(o.Events, shopEvent(s, User{ID: "system"}, o.ID, "expire_trial", "", o.Status, "completed", now))
			finishTrial(o, courseExpired, now)
			o.Version++
			o.Updated = timestamp(now)
		}
		return nil
	})
}

func finishTrial(o *ShopOrder, stage string, now time.Time) {
	o.Course.Stage = stage
	o.Course.VoiceEnabled = false
	o.Status = "completed"
	o.Completed = timestamp(now)
}

func (e *Engine) applyMentoringAction(u User, o *ShopOrder, in ShopAction, now time.Time) error {
	c := o.Course
	role := shopParticipantRole(u, o, e.shopOrderCoordinator(o))
	switch in.Action {
	case "accept_trial", "decline_trial":
		if role != "payer" {
			return denied()
		}
	case "confirm_duration":
		if !e.isAssignedTeacher(u, o) {
			return denied()
		}
	default:
		if role != "coordinator" {
			return denied()
		}
	}
	if trialExpired(o, now) {
		return conflict("已超过三个工作日，试讲已结束")
	}
	switch in.Action {
	case "set_trial_voice":
		if c.Stage != courseTrial || in.VoiceEnabled == nil {
			return conflict("仅试讲期间可设置语音权限")
		}
		c.VoiceEnabled = *in.VoiceEnabled
	case "accept_trial", "decline_trial":
		if c.Stage != courseTrial {
			return conflict("请在收到老师联系方式后三个工作日内反馈")
		}
		c.VoiceEnabled = false
		if in.Action == "accept_trial" {
			c.Stage = courseDuration
		} else if c.Replacements == 0 {
			c.Stage = courseReplacing
		} else {
			finishTrial(o, courseDeclined, now)
		}
	case "confirm_duration":
		if c.Stage != courseDuration {
			return conflict("当前没有待确认的授课申请")
		}
		if in.LessonMinutes <= 0 || in.LessonMinutes > 525600 {
			return invalid("授课时长请输入 1 至 525600 的整数分钟")
		}
		c.LessonMinutes, c.Stage = in.LessonMinutes, courseQuote
	case "quote_course":
		if c.Stage != courseQuote || c.LessonMinutes <= 0 {
			return conflict("请先等待老师确认时长")
		}
		if in.Amount <= 0 || !moneyOK(in.Amount) {
			return invalid("请填写有效的正式课费，单位为分")
		}
		c.Stage, o.Amount = coursePayment, in.Amount
		o.Status, o.PaymentStatus = "pending_payment", "pending_payment"
		o.PaymentProof, o.Paid, o.Received = nil, "", ""
	case "schedule_course":
		if (c.Stage != coursePayment && c.Stage != courseConfirmed) || o.Fulfillment != "pending" {
			return conflict("当前不能安排上课时间")
		}
		value := strings.TrimSpace(in.Schedule)
		if value == "" || utf8.RuneCountInString(value) > 200 {
			return invalid("请填写不超过 200 字的上课时间")
		}
		c.Schedule = value
	case "record_follow_up", "record_teacher_settlement":
		if c.Stage != courseConfirmed || o.Fulfillment != "delivered" {
			return conflict("请先完成课时交付")
		}
		if in.Action == "record_follow_up" {
			if c.FollowedUp != "" {
				return conflict("已经登记过回访")
			}
			c.FollowedUp = timestamp(now)
			break
		}
		if c.TeacherSettled != "" {
			return conflict("已经登记过教师结算")
		}
		ref := strings.TrimSpace(in.Text)
		if in.Amount <= 0 || in.Amount > o.Amount || ref == "" || utf8.RuneCountInString(ref) > 200 || strings.ContainsRune(ref, 0) {
			return invalid("请填写不超过正式课费的实付提成和转账凭证号（最多 200 字）")
		}
		c.Settlement, c.SettlementRef, c.TeacherSettled = in.Amount, ref, timestamp(now)
	default:
		return conflict("此动作不适用于当前一对一订单")
	}
	return nil
}
