// Created by Jobs on 2026年12月17日，星期四.
package platform

import (
	"context"
	"encoding/base64"
	"net/http"
	"slices"
	"strings"
	"unicode"
	"unicode/utf8"
)

// ID 是商城已认证账号，IM 号码由 JobsIM 返回，不能由客户端声明。
type ShopTeacher struct {
	ID                      string `json:"id"`
	Nickname                string `json:"nickname"`
	AvatarURL               string `json:"avatar_url"`
	JobsIMNumber            string `json:"jobsim_number"`
	Temporary               bool   `json:"temporary,omitempty"`
	InitialPasswordRequired bool   `json:"initial_password_required,omitempty"`
	Version                 int    `json:"version"`
}

type teacherInput struct {
	ID              string  `json:"id"`
	Nickname        *string `json:"nickname"`
	AvatarURL       *string `json:"avatar_url"`
	ExpectedVersion int     `json:"expected_version"`
}

func (e *Engine) teacherByID(s *State, id string) (ShopTeacher, bool) {
	if e.shopIsolatedDemo {
		return ShopTeacher{}, false
	}
	if t, ok := s.ShopTeachers[id]; ok {
		return t, true
	}
	if e.shopDebugTeachers {
		switch id {
		case "customer2":
			return ShopTeacher{ID: id, Nickname: "林老师", Version: 1}, true
		case "customer3":
			return ShopTeacher{ID: id, Nickname: "周老师", Version: 1}, true
		}
	}
	return ShopTeacher{}, false
}

func (e *Engine) teacher(ctx context.Context, id string) (*ShopTeacher, error) {
	var teacher *ShopTeacher
	err := e.Store.View(ctx, func(s *State) error {
		if t, ok := e.teacherByID(s, id); ok {
			teacher = &t
		}
		return nil
	})
	if err == nil && teacher != nil {
		e.refreshTeacher(ctx, teacher)
	}
	return teacher, err
}

func (e *Engine) teachers(ctx context.Context) ([]ShopTeacher, error) {
	out := []ShopTeacher{}
	err := e.Store.View(ctx, func(s *State) error {
		for _, teacher := range s.ShopTeachers {
			out = append(out, teacher)
		}
		if e.shopDebugTeachers {
			for _, id := range []string{"customer2", "customer3"} {
				if _, saved := s.ShopTeachers[id]; !saved {
					t, _ := e.teacherByID(s, id)
					out = append(out, t)
				}
			}
		}
		return nil
	})
	if err != nil {
		return nil, err
	}
	for i := range out {
		e.refreshTeacher(ctx, &out[i])
	}
	slices.SortFunc(out, func(a, b ShopTeacher) int { return strings.Compare(a.ID, b.ID) })
	return out, nil
}

func validTeacherNickname(nick string) bool {
	return nick != "" && utf8.RuneCountInString(nick) <= 60 && strings.IndexFunc(nick, unicode.IsControl) < 0
}

func (a *API) saveTeacher(ctx context.Context, u User, id, key string, in teacherInput) (*ShopTeacher, error) {
	if err := checkKey(key); err != nil {
		return nil, err
	}
	if in.Nickname == nil && in.AvatarURL == nil || id == "" && in.Nickname == nil {
		return nil, invalid("请填写老师昵称")
	}
	if in.Nickname != nil {
		nick := strings.TrimSpace(*in.Nickname)
		if !validTeacherNickname(nick) {
			return nil, invalid("老师昵称限 1 至 60 字")
		}
		in.Nickname = &nick
	}
	if in.AvatarURL != nil && *in.AvatarURL != "" {
		_, data, _ := strings.Cut(*in.AvatarURL, ",")
		padding := len(data) - len(strings.TrimRight(data, "="))
		if padding > 2 || base64.StdEncoding.DecodedLen(len(data))-padding > 2<<20 {
			return nil, invalid("老师头像最大 2 MiB")
		}
		if err := validProfileAvatar(*in.AvatarURL); err != nil {
			return nil, err
		}
	}
	digest := hash(struct {
		Path  string
		Input teacherInput
	}{"teachers/" + id, in})
	e := a.engine
	create := id == ""
	var repeated bool
	err := e.Store.View(ctx, func(s *State) error {
		if r, ok, err := shopRepeat(s, u, key, digest); ok {
			repeated, id = true, r.ResourceID
			return err
		}
		if create {
			account := strings.TrimSpace(in.ID)
			for _, c := range a.allAccounts(s) {
				if c.User.Role == "customer" && (c.User.ID == account || strings.EqualFold(c.User.Username, account)) {
					if id != "" && id != c.User.ID {
						return invalid("该名称匹配多个账号，请使用 UID")
					}
					id = c.User.ID
				}
			}
			if id == "" {
				return invalid("找不到已注册用户，请核对用户名或 UID")
			}
		}
		return nil
	})
	if err != nil {
		return nil, err
	}
	if repeated {
		return e.teacher(ctx, id)
	}
	number := ""
	if create {
		number, err = e.JobsIM.teacherNumber(ctx, u.ID, id, "")
		if err != nil {
			return nil, err
		}
	}
	err = e.Store.Update(ctx, func(s *State) error {
		if r, ok, err := shopRepeat(s, u, key, digest); ok {
			id = r.ResourceID
			return err
		}
		t, exists := e.teacherByID(s, id)
		if create {
			if exists {
				return conflict("该账号已经在老师列表中")
			}
			t = ShopTeacher{ID: id, JobsIMNumber: number}
		} else if !exists {
			return missing()
		} else if in.ExpectedVersion != t.Version {
			return &Problem{409, "version_conflict", "老师资料已变化，请刷新后核对"}
		}
		if in.Nickname != nil {
			t.Nickname = *in.Nickname
		}
		if in.AvatarURL != nil {
			t.AvatarURL = *in.AvatarURL
		}
		if s.ShopTeachers == nil {
			s.ShopTeachers = map[string]ShopTeacher{}
		}
		t.Version++
		s.ShopTeachers[id] = t
		s.ShopReceipts[receiptName(u, key)] = ShopReceipt{digest, "teacher", id, "save_teacher", u.ID, timestamp(e.Now())}
		return nil
	})
	if err != nil {
		return nil, err
	}
	return e.teacher(ctx, id)
}

func (e *Engine) teacherOrders(ctx context.Context, u User) ([]*ShopOrder, error) {
	if err := e.expireTrials(ctx); err != nil {
		return nil, err
	}
	out := []*ShopOrder{}
	err := e.Store.View(ctx, func(s *State) error {
		for _, o := range s.ShopOrders {
			if e.isAssignedTeacher(u, o) {
				out = append(out, e.publicShopOrder(o, u))
			}
		}
		return nil
	})
	slices.SortFunc(out, func(a, b *ShopOrder) int { return strings.Compare(b.Updated, a.Updated) })
	return out, err
}

func (a *API) teacherRoutes(w http.ResponseWriter, r *http.Request, ctx context.Context, u User) bool {
	const path = "/api/v1/admin/teachers"
	if r.URL.Path == "/api/v1/teacher-orders" && r.Method == "GET" {
		if u.Role != "customer" || a.engine.shopIsolatedDemo {
			fail(w, denied())
			return true
		}
		t, err := a.engine.teacher(ctx, u.ID)
		orders := []*ShopOrder{}
		if err == nil && t != nil {
			orders, err = a.engine.teacherOrders(ctx, u)
		}
		if err != nil {
			fail(w, err)
		} else {
			respond(w, 200, map[string]any{"teacher": t, "orders": orders})
		}
		return true
	}
	if r.URL.Path != path && !strings.HasPrefix(r.URL.Path, path+"/") {
		return false
	}
	if u.Role != "admin" || u.ID != a.engine.shopDefaultCoordinator() || a.engine.shopIsolatedDemo {
		fail(w, denied())
		return true
	}
	if r.URL.Path == path+"/register" && r.Method == "POST" {
		var in struct {
			Nickname string `json:"nickname"`
		}
		if err := decode(w, r, &in); err != nil {
			fail(w, err)
			return true
		}
		result, err := a.registerTeacher(ctx, u, r.Header.Get("Idempotency-Key"), strings.TrimSpace(in.Nickname))
		if err != nil {
			fail(w, err)
		} else {
			respond(w, http.StatusOK, result)
		}
		return true
	}
	if r.Method == "GET" && r.URL.Path == path {
		teachers, err := a.engine.teachers(ctx)
		if err != nil {
			fail(w, err)
		} else {
			respond(w, 200, map[string]any{"teachers": teachers})
		}
		return true
	}
	id, isUpdate := strings.CutPrefix(r.URL.Path, path+"/")
	if isUpdate {
		if r.Method != "PUT" || !validShopIMID(id) {
			fail(w, missing())
			return true
		}
	} else {
		if r.Method != "POST" {
			fail(w, missing())
			return true
		}
		id = ""
	}
	var in teacherInput
	if err := decodeLimit(w, r, &in, 3<<20); err != nil {
		fail(w, err)
		return true
	}
	teacher, err := a.saveTeacher(ctx, u, id, r.Header.Get("Idempotency-Key"), in)
	if err != nil {
		fail(w, err)
	} else {
		respond(w, 200, map[string]any{"teacher": teacher})
	}
	return true
}
