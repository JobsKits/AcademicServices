// Created by Jobs on 2026年12月17日，星期四.
package platform

import (
	"context"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"strings"
)

// Billing policy is derived only from a live host assignment, never from the client.
func (e *Engine) teacherPeer(ctx context.Context, u User, in jobsIMChatInput) (shopChatParticipants, error) {
	var p shopChatParticipants
	err := e.Store.View(ctx, func(s *State) error {
		t, ok := e.teacherByID(s, in.TeacherID)
		if !ok {
			return missing()
		}
		if in.OrderID == "" {
			if u.Role != "admin" || u.ID != e.shopDefaultCoordinator() {
				return denied()
			}
			p.PeerID, p.CustomerName = t.ID, t.Nickname
			return nil
		}
		o := s.ShopOrders[in.OrderID]
		if u.Role != "customer" || !isMentoring(o) || o.Course.TeacherID != t.ID || !e.isAssignedTeacher(User{Role: "customer", ID: t.ID}, o) ||
			trialExpired(o, e.Now()) || o.Status == "completed" || o.Status == "cancelled" {
			return missing()
		}
		switch u.ID {
		case o.OwnerID:
			p.PeerID = t.ID
		case t.ID:
			p.PeerID = o.OwnerID
		default:
			return denied()
		}
		p.TeacherName, p.CustomerName = t.Nickname, shopChatCustomerNameByID(s, o.OwnerID)
		c := o.Course
		if c.Stage == courseTrial && c.VoiceEnabled && c.TrialReceived != "" && o.PaymentStatus == "received" {
			p.VoiceScope = fmt.Sprintf("%s-%d", o.ID, c.Replacements)
			p.VoiceSeconds = c.TrialMinutes * 60
		}
		return nil
	})
	return p, err
}

func (b *JobsIMBridge) teacherRequest(ctx context.Context, req jobsIMChatRequest) (map[string]string, error) {
	response, err := b.request(ctx, req)
	if err != nil {
		return nil, err
	}
	defer response.Body.Close()
	if response.StatusCode == http.StatusConflict {
		return nil, conflict("JobsIM 账号已被绑定，请核对老师资料")
	}
	if response.StatusCode == http.StatusTooManyRequests {
		return nil, &Problem{429, "rate_limit", "请求过于频繁，请稍后再试"}
	}
	if response.StatusCode == http.StatusForbidden || response.StatusCode == http.StatusNotFound {
		return nil, conflict("请核对双方的 JobsIM 账号绑定与好友关系")
	}
	if response.StatusCode != http.StatusOK {
		return nil, jobsIMUnavailable()
	}
	var out map[string]string
	if json.NewDecoder(io.LimitReader(response.Body, 65536)).Decode(&out) != nil {
		return nil, jobsIMUnavailable()
	}
	return out, nil
}

func (b *JobsIMBridge) teacherLookup(ctx context.Context, adminID, id, linkedID string) (string, bool, error) {
	out, err := b.teacherRequest(ctx, jobsIMChatRequest{
		jobsIMChatInput: jobsIMChatInput{Action: "lookup"},
		ActorID:         adminID, PeerID: id,
	})
	if err != nil {
		return "", false, err
	}
	num := strings.TrimSpace(out["peer_username"])
	if num == "" || len(num) > 254 || strings.ContainsAny(num, "\r\n\x00") {
		return "", false, jobsIMUnavailable()
	}
	activation := out["initial_password_required"]
	if linkedID != "" && (linkedID != out["peer_user_id"] || activation != "true" && activation != "false") {
		return "", false, conflict("无法确认老师的 JobsIM 身份，请重新核对")
	}
	return num, activation == "true", nil
}

func (b *JobsIMBridge) teacherNumber(ctx context.Context, adminID, id, linkedID string) (string, error) {
	number, required, err := b.teacherLookup(ctx, adminID, id, linkedID)
	if required {
		return "", conflict("老师须先登录 JobsIM 修改初始密码")
	}
	return number, err
}

func (e *Engine) refreshTeacher(ctx context.Context, t *ShopTeacher) {
	if t.JobsIMNumber != "" && !t.Temporary {
		return
	}
	num, required, err := e.JobsIM.teacherLookup(ctx, e.shopDefaultCoordinator(), t.ID, "")
	if err == nil && (t.JobsIMNumber == "" || num == t.JobsIMNumber) {
		t.JobsIMNumber, t.InitialPasswordRequired = num, required
	} else if t.Temporary {
		t.InitialPasswordRequired = true
	}
}
