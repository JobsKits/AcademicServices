package platform

import (
	"strings"
	"time"
	"unicode/utf8"
)

const (
	mentoringTrialFee        int64 = 990
	courseAwaitingAssignment       = "awaiting_assignment"
	courseTrialPayment             = "trial_payment"
	courseTrial                    = "trial"
	courseTrialDecision            = "trial_decision"
	coursePayment                  = "course_payment"
	courseConfirmed                = "course_confirmed"
	courseDeclined                 = "declined"
)

type ShopCourse struct {
	Workflow        string `json:"workflow,omitempty"`
	TeacherID       string `json:"teacher_id,omitempty"`
	JobsIMNumber    string `json:"jobsim_number,omitempty"`
	VoiceEnabled    bool   `json:"voice_enabled"`
	TrialReceived   string `json:"trial_received_at,omitempty"`
	Sent            string `json:"sent_at,omitempty"`
	FeedbackDue     string `json:"feedback_due_at,omitempty"`
	Replacements    int    `json:"replacements"`
	LessonMinutes   int    `json:"lesson_minutes,omitempty"`
	SettlementDue   string `json:"settlement_due_at,omitempty"`
	Settlement      int64  `json:"settlement_minor,omitempty"`
	SettlementRef   string `json:"settlement_reference,omitempty"`
	DispatchPending bool   `json:"dispatch_pending,omitempty"`
	Stage           string `json:"stage"`
	Teacher         string `json:"teacher,omitempty"`
	Schedule        string `json:"schedule,omitempty"`
	TrialAmount     int64  `json:"trial_amount_minor"`
	TrialMinutes    int    `json:"trial_minutes"`
	FollowedUp      string `json:"followed_up_at,omitempty"`
	TeacherSettled  string `json:"teacher_settled_at,omitempty"`
}

func newShopCourse() *ShopCourse {
	return &ShopCourse{Workflow: "mentoring", Stage: courseTrialPayment, TrialAmount: mentoringTrialFee, TrialMinutes: 15}
}

func isShopCourseAction(action string) bool {
	switch action {
	case "assign_teacher", "complete_trial", "accept_trial", "decline_trial",
		"schedule_course", "record_follow_up", "record_teacher_settlement",
		"set_trial_voice", "confirm_duration", "quote_course":
		return true
	default:
		return false
	}
}

func shopCoursePaymentScope(o *ShopOrder) (string, error) {
	if o.Course == nil {
		return "", nil
	}
	switch o.Course.Stage {
	case courseTrialPayment:
		return "trial", nil
	case coursePayment:
		return "course", nil
	default:
		return "", conflict("当前课程阶段没有待确认的付款")
	}
}

// Only the second receipt opens the normal fulfillment actions for course orders.
func acceptShopCourseReceipt(o *ShopOrder) bool {
	if o.Course == nil {
		return true
	}
	switch o.Course.Stage {
	case courseTrialPayment:
		if isMentoring(o) {
			o.Course.TrialReceived = o.Received
			o.Course.Stage = courseAwaitingAssignment
			return true
		}
		o.Course.Stage = courseTrial
		return false
	case coursePayment:
		o.Course.Stage = courseConfirmed
		return true
	default:
		return false
	}
}

func shopCourseReadyToStart(o *ShopOrder) bool {
	return o.Course == nil || (o.Course.Stage == courseConfirmed && (isMentoring(o) || o.Course.Schedule != ""))
}

func (e *Engine) applyShopCourseAction(u User, o *ShopOrder, in ShopAction, now time.Time) (bool, error) {
	if !isShopCourseAction(in.Action) {
		return false, nil
	}
	if o.Course == nil || o.Status == "cancelled" {
		return true, conflict("订单当前不能操作课程流程")
	}
	if isMentoring(o) {
		return true, e.applyMentoringAction(u, o, in, now)
	}
	// 已有旧合同沿用原试听与排课约定，新订单只使用上面的独立流程。
	course := o.Course
	isPayer := u.Role == "customer" && u.ID == o.OwnerID
	isCoordinator := u.ID != "" && u.ID == e.shopOrderCoordinator(o)
	if in.Action == "accept_trial" || in.Action == "decline_trial" {
		if !isPayer {
			return true, denied()
		}
	} else if !isCoordinator {
		return true, denied()
	}

	switch in.Action {
	case "assign_teacher":
		if course.Stage != courseAwaitingAssignment {
			return true, conflict("当前课程不能分配老师")
		}
		teacher := strings.TrimSpace(in.Teacher)
		if teacher == "" || utf8.RuneCountInString(teacher) > 120 {
			return true, invalid("请填写分配的老师，最多 120 字")
		}
		course.Teacher = teacher
		course.Stage = courseTrialPayment
	case "complete_trial":
		if course.Stage != courseTrial {
			return true, conflict("请先确认试听费到账")
		}
		course.Stage = courseTrialDecision
	case "accept_trial":
		if course.Stage != courseTrialDecision {
			return true, conflict("试听尚未进入选择阶段")
		}
		course.Stage = coursePayment
		o.PaymentStatus = "pending_payment"
		o.PaymentProof = nil
		o.Paid = ""
		o.Received = ""
	case "decline_trial":
		if course.Stage != courseTrialDecision {
			return true, conflict("试听尚未进入选择阶段")
		}
		course.Stage = courseDeclined
		o.Status = "cancelled"
	case "schedule_course":
		if (course.Stage != coursePayment && course.Stage != courseConfirmed) || o.Fulfillment != "pending" {
			return true, conflict("当前课程不能安排上课时间")
		}
		schedule := strings.TrimSpace(in.Schedule)
		if schedule == "" || utf8.RuneCountInString(schedule) > 200 {
			return true, invalid("请填写双方确认的正式上课时间，最多 200 字")
		}
		course.Schedule = schedule
	case "record_follow_up":
		if course.Stage != courseConfirmed || course.FollowedUp != "" {
			return true, conflict("当前课程不能登记回访")
		}
		course.FollowedUp = timestamp(now)
	case "record_teacher_settlement":
		if course.Stage != courseConfirmed || course.TeacherSettled != "" {
			return true, conflict("当前课程不能登记教师结算")
		}
		course.TeacherSettled = timestamp(now)
	default:
		return true, conflict("旧课程不支持此操作")
	}
	return true, nil
}
