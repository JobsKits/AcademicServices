// Created by Jobs on 2026年12月17日，星期四.
package platform

import (
	"context"
	"encoding/json"
	"io"
	"net/http"
	"strings"
)

// 只在本次 HTTP 响应中携带初始密码，收据和商店账号都不接收密码字段。
type teacherRegistration struct {
	Teacher         ShopTeacher `json:"teacher"`
	Account         string      `json:"account"`
	InitialPassword string      `json:"initial_password,omitempty"`
}

func (a *API) registerTeacher(ctx context.Context, u User, key, nickname string) (teacherRegistration, error) {
	var out teacherRegistration
	e := a.engine
	if u.Role != "admin" || u.ID != e.shopDefaultCoordinator() || e.shopIsolatedDemo {
		return out, denied()
	}
	if err := checkKey(key); err != nil {
		return out, err
	}
	if !validTeacherNickname(nickname) {
		return out, invalid("老师昵称限 1 至 60 字")
	}
	// 先持久化宿主 ID。下游超时后即使重启，重试仍指向同一老师和同一注册请求。
	digest := hash([]string{"register_teacher", nickname})
	entry := receiptName(u, key)
	var id string
	err := e.Store.Update(ctx, func(s *State) error {
		if r, repeated, err := shopRepeat(s, u, key, digest); repeated {
			if err != nil {
				return err
			}
			id = r.ResourceID
			if r.ResourceType == "teacher" {
				out.Teacher = s.ShopTeachers[id]
				if !out.Teacher.Temporary {
					return missing()
				}
				out.Account = out.Teacher.JobsIMNumber
			}
			return nil
		}
		if e.JobsIM == nil {
			return jobsIMUnavailable()
		}
		id = uuid()
		s.ShopReceipts[entry] = ShopReceipt{digest, "teacher_registration", id, "register_teacher", u.ID, timestamp(e.Now())}
		return nil
	})
	if err == nil && out.Account != "" {
		e.refreshTeacher(ctx, &out.Teacher)
	}
	if err != nil || out.Account != "" {
		return out, err
	}
	result, err := e.JobsIM.teacherRequest(ctx, jobsIMChatRequest{
		jobsIMChatInput: jobsIMChatInput{Action: "register_teacher", ClientID: id},
		ActorID:         u.ID, PeerID: id,
	})
	if err != nil {
		return out, err
	}
	name, imID := result["peer_username"], result["peer_user_id"]
	required := result["initial_password_required"]
	if !validUsername(name) || !validShopIMID(imID) || required != "true" && required != "false" ||
		result["initial_password"] != "" && required != "true" {
		return out, jobsIMUnavailable()
	}
	err = e.Store.Update(ctx, func(s *State) error {
		r, ok := s.ShopReceipts[entry]
		if !ok || r.ResourceID != id || r.Hash != digest {
			return conflict("注册状态已改变，请刷新老师列表")
		}
		if r.ResourceType == "teacher" {
			out.Teacher = s.ShopTeachers[id]
			if !out.Teacher.Temporary || out.Teacher.JobsIMNumber != name || s.Accounts[id].JobsIMUserID != imID {
				return conflict("无法确认老师身份")
			}
			return nil
		}
		for _, c := range a.allAccounts(s) {
			if c.User.ID == id || strings.EqualFold(c.User.Username, name) || c.JobsIMUserID == imID {
				return conflict("老师账号已被绑定，请核对账号资料")
			}
		}
		if s.Accounts == nil {
			s.Accounts = map[string]Account{}
		}
		if s.ShopTeachers == nil {
			s.ShopTeachers = map[string]ShopTeacher{}
		}
		out.Teacher = ShopTeacher{ID: id, Nickname: nickname, JobsIMNumber: name, Version: 1, Temporary: true}
		s.ShopTeachers[id] = out.Teacher
		noEmail := ""
		s.Accounts[id] = Account{User: User{ID: id, Role: "customer", Username: name, Name: nickname, AvatarURL: randomAvatar()}, JobsIMUserID: imID, AuthEmail: &noEmail}
		r.ResourceType = "teacher"
		s.ShopReceipts[entry] = r
		return nil
	})
	if err != nil {
		return teacherRegistration{}, err
	}
	out.Teacher.InitialPasswordRequired = required == "true"
	out.Account = name
	out.InitialPassword = result["initial_password"]
	return out, nil
}

func (e *Engine) verifyTeacherLogin(ctx context.Context, c credential, password string) error {
	invalidLogin := &Problem{401, "unauthorized", "账号或密码不正确"}
	if e.shopIsolatedDemo || c.user.Role != "customer" || password == "" {
		return invalidLogin
	}
	response, err := e.JobsIM.request(ctx, jobsIMChatRequest{
		jobsIMChatInput: jobsIMChatInput{Action: "verify_teacher"}, ActorID: e.shopDefaultCoordinator(), PeerID: c.user.ID,
		Username: c.user.Username, Password: password,
	})
	if err != nil {
		return err
	}
	defer response.Body.Close()
	switch response.StatusCode {
	case http.StatusUnauthorized, http.StatusNotFound:
		return invalidLogin
	case http.StatusTooManyRequests:
		return &Problem{429, "rate_limit", "尝试过于频繁，请稍后再试"}
	case http.StatusForbidden:
		return &Problem{403, "jobsim_password_change_required", "请先登录 JobsIM 修改初始密码，再用新密码登录"}
	case http.StatusOK:
		var result map[string]string
		if json.NewDecoder(io.LimitReader(response.Body, 65536)).Decode(&result) != nil ||
			result["peer_user_id"] != c.jobsIMUserID || result["peer_username"] != c.user.Username ||
			result["initial_password_required"] != "false" {
			return invalidLogin
		}
		return nil
	default:
		return jobsIMUnavailable()
	}
}
