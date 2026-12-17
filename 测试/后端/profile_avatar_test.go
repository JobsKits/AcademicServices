// Created by Jobs on 2026年12月15日，星期二.
package platform

import (
	"bytes"
	"context"
	"encoding/base64"
	"image"
	"image/color"
	"image/png"
	"net/http/httptest"
	"strings"
	"testing"
)

const avatarListRoute = "/api/v1/auth/profile/avatars"
const avatarProfileRoute = "/api/v1/auth/profile"

func avatarFixture(t *testing.T, tone byte) string {
	t.Helper()
	img := image.NewRGBA(image.Rect(0, 0, 2, 2))
	img.Set(0, 0, color.RGBA{tone, 55, 32, 255})
	var buf bytes.Buffer
	if err := png.Encode(&buf, img); err != nil {
		t.Fatal(err)
	}
	return "data:image/png;base64," + base64.StdEncoding.EncodeToString(buf.Bytes())
}

func checkAvatarList(t *testing.T, server *httptest.Server, token string, urls ...string) []string {
	t.Helper()
	status, out := request(t, server, "GET", avatarListRoute, token, "", nil)
	rows, ok := out["avatars"].([]any)
	if status != 200 || !ok || len(rows) != len(urls) {
		t.Fatalf("avatars got status %d with %d rows, expected %d", status, len(rows), len(urls))
	}
	ids := []string{}
	for i, value := range rows {
		row := value.(map[string]any)
		id := row["id"].(string)
		if id == "" || row["avatar_url"] != urls[i] || row["current"] != (i == 0) {
			t.Fatalf("unexpected avatar position %d", i)
		}
		ids = append(ids, id)
	}
	if len(rows) != 0 && out["user"].(map[string]any)["avatar_url"] != urls[0] {
		t.Fatal("gallery did not reflect current avatar")
	}
	return ids
}

func TestProfileAvatarHistoryAndActiveSessions(t *testing.T) {
	_, server := apiSetup(t)
	owner := loginToken(t, server, "admin")
	otherSession := loginToken(t, server, "admin")
	checkAvatarList(t, server, owner)
	first, second, third := avatarFixture(t, 1), avatarFixture(t, 2), avatarFixture(t, 3)
	update := func(field, value, expected string) {
		t.Helper()
		status, out := request(t, server, "PUT", avatarProfileRoute, owner, "", map[string]string{field: value})
		if status != 200 || out["user"].(map[string]any)["avatar_url"] != expected {
			t.Fatalf("bad %s response %d", field, status)
		}
		status, out = request(t, server, "GET", avatarProfileRoute, otherSession, "", nil)
		user := out["user"].(map[string]any)
		if status != 200 || user["avatar_url"] != expected || user["avatars"] != nil || out["avatars"] != nil {
			t.Fatal("stale session or exposed private data")
		}
	}
	update("avatar", first, first)
	id1 := checkAvatarList(t, server, owner, first)[0]
	update("avatar", second, second)
	update("avatar", second, second)
	id2 := checkAvatarList(t, server, owner, second, first)[0]
	update("avatar", third, third)
	id3 := checkAvatarList(t, server, owner, third, second, first)[0]
	update("avatar_id", id1, first)
	update("avatar_id", id1, first)
	checkAvatarList(t, server, owner, first, third, second)
	update("avatar", second, second)
	ids := checkAvatarList(t, server, owner, second, first, third)
	if ids[0] != id2 || ids[1] != id1 || ids[2] != id3 {
		t.Fatal("re-upload created duplicates")
	}
	update("delete_avatar_id", id1, second)
	update("delete_avatar_id", id2, third)
	checkAvatarList(t, server, owner, third)
	status, out := request(t, server, "PUT", avatarProfileRoute, owner, "", map[string]string{"delete_avatar_id": id3})
	if status != 200 || !assignedAvatar(out["user"].(map[string]any)["avatar_url"].(string)) {
		t.Fatal("expected generated fallback")
	}
	checkAvatarList(t, server, owner)
	update("avatar", first, first)
	status, out = request(t, server, "PUT", avatarProfileRoute, owner, "", map[string]string{"delete_avatar_id": id1})
	if status != 404 || out["error"].(map[string]any)["code"] != "avatar_not_found" {
		t.Fatal("stale delete removed new upload")
	}
	checkAvatarList(t, server, owner, first)
}

func TestProfileAvatarOwnerAndWriteGuards(t *testing.T) {
	api, server := apiSetup(t)
	owner := loginToken(t, server, "admin")
	customer := loginToken(t, server, "customer")
	url := avatarFixture(t, 4)
	status, _ := request(t, server, "PUT", avatarProfileRoute, owner, "", map[string]string{"avatar": url})
	if status != 200 {
		t.Fatal(status)
	}
	id := checkAvatarList(t, server, owner, url)[0]
	for token, want := range map[string]int{"": 401, customer: 403} {
		status, _ = request(t, server, "GET", avatarListRoute, token, "", nil)
		if status != want {
			t.Fatal(status)
		}
		for _, field := range []string{"avatar_id", "delete_avatar_id"} {
			status, _ = request(t, server, "PUT", avatarProfileRoute, token, "", map[string]string{field: id})
			if status != want {
				t.Fatalf("%s got status %d", field, status)
			}
		}
	}
	for i := 1; i <= 2; i++ {
		status, _ = request(t, server, "PUT", avatarProfileRoute, customer, "", map[string]string{"avatar": avatarFixture(t, byte(i))})
		if status != 200 {
			t.Fatalf("ordinary profile update failed (%d)", status)
		}
	}
	if err := api.engine.Store.View(context.Background(), func(s *State) error {
		if s.Accounts["customer"].Avatars != nil {
			t.Error("customer upload unexpectedly retained a history")
		}
		return nil
	}); err != nil {
		t.Fatal(err)
	}
	secondURL := avatarFixture(t, 5)
	other := newAccount(User{ID: uuid(), Username: "other-admin", Role: "admin", AvatarURL: secondURL}, "test-pass")
	if err := api.engine.Store.Update(context.Background(), func(s *State) error { s.Accounts[other.User.ID] = other; return nil }); err != nil {
		t.Fatal(err)
	}
	otherToken, _ := accountToken(t, server, "other-admin", "test-pass")
	checkAvatarList(t, server, otherToken, secondURL)
	for _, field := range []string{"avatar_id", "delete_avatar_id"} {
		status, _ = request(t, server, "PUT", avatarProfileRoute, otherToken, "", map[string]string{field: id})
		if status != 404 {
			t.Fatalf("changed another admin's avatar, got %d", status)
		}
	}
	for _, body := range []map[string]string{
		{"avatar": url, "avatar_id": id}, {"avatar": "", "delete_avatar_id": id}, {"avatar_id": id, "delete_avatar_id": id},
		{"avatar": "data:image/gif;base64,R0lGODlh"}, {"avatar": "data:image/png;base64,iVBORw0KGgo="},
		{"avatar": "https://example.test/a.png"}, {"avatar": strings.Replace(url, "image/png", "image/jpeg", 1)},
	} {
		status, _ = request(t, server, "PUT", avatarProfileRoute, owner, "", body)
		if status != 422 {
			t.Fatalf("invalid write returned %d", status)
		}
	}
	api.engine.Store.(*MemoryStore).FailWrites = true
	status, _ = request(t, server, "PUT", avatarProfileRoute, owner, "", map[string]string{"delete_avatar_id": id})
	if status < 500 {
		t.Fatal("write failed without server error")
	}
	checkAvatarList(t, server, owner, url)
	status, out := request(t, server, "GET", avatarProfileRoute, owner, "", nil)
	if status != 200 || out["user"].(map[string]any)["avatar_url"] != url {
		t.Fatal("uncommitted avatar became visible")
	}
}

func TestProfileAvatarLegacyAndRestart(t *testing.T) {
	dir := t.TempDir()
	legacy, uploaded := avatarFixture(t, 7), avatarFixture(t, 8)
	var id string
	for round := 0; round < 3; round++ {
		store, err := OpenFileStore(dir)
		if err != nil {
			t.Fatal(err)
		}
		if round == 0 {
			account := newAccount(User{ID: "admin", Username: "admin", Name: "admin", Role: "admin", AvatarURL: legacy}, "test-pass")
			if err = store.Update(context.Background(), func(s *State) error { s.Accounts = map[string]Account{"admin": account}; return nil }); err != nil {
				t.Fatal(err)
			}
		}
		server := httptest.NewServer(NewAPI(NewEngine(store), Config{Environment: "test", AdminPassword: "demo-admin-change-me"}))
		token := loginToken(t, server, "admin")
		switch round {
		case 0:
			id = checkAvatarList(t, server, token, legacy)[0]
			status, _ := request(t, server, "PUT", avatarProfileRoute, token, "", map[string]string{"avatar": uploaded})
			if status != 200 {
				t.Fatal(status)
			}
		case 1:
			if checkAvatarList(t, server, token, uploaded, legacy)[1] != id {
				t.Fatal("lost legacy ID")
			}
			status, _ := request(t, server, "PUT", avatarProfileRoute, token, "", map[string]string{"delete_avatar_id": id})
			if status != 200 {
				t.Fatal(status)
			}
		case 2:
			checkAvatarList(t, server, token, uploaded)
		}
		server.Close()
		store.Close()
	}
}

func TestProfileAvatarLimitAndReset(t *testing.T) {
	a := Account{User: User{Role: "admin", AvatarURL: randomAvatar()}}
	for i := 0; i < maxAvatarCount; i++ {
		url := avatarFixture(t, byte(i))
		if err := a.editAvatar(&url, nil, nil); err != nil {
			t.Fatal(err)
		}
	}
	previous := a.User.AvatarURL
	url := avatarFixture(t, 99)
	if err := a.editAvatar(&url, nil, nil); err == nil || ProblemOf(err).Code != "avatar_library_full" || a.User.AvatarURL != previous {
		t.Fatal("implicit eviction at history limit")
	}
	empty := ""
	if err := a.editAvatar(&empty, nil, nil); err != nil || !assignedAvatar(a.User.AvatarURL) || len(a.Avatars.Previous) != maxAvatarCount {
		t.Fatal("reset lost saved images")
	}
	id := a.Avatars.Previous[0].ID
	if err := a.editAvatar(nil, &id, nil); err != nil || a.User.AvatarURL != previous {
		t.Fatal("could not restore after reset")
	}
	for i := 1; i <= 4; i++ {
		raw := bytes.Repeat([]byte{3}, i)
		if avatarSize("data:image/png;base64,"+base64.StdEncoding.EncodeToString(raw)) != i {
			t.Fatal("wrong byte budget")
		}
	}
}

func TestProfileAvatarByteBudget(t *testing.T) {
	// The HTTP parser enforces the per-image limit before the aggregate check.
	prefix := "data:image/png;base64,"
	maxEncoded := base64.StdEncoding.EncodedLen(maxAvatarBytes)
	large := prefix + strings.Repeat("A", maxEncoded-1) + "="
	if avatarSize(large) != maxAvatarBytes {
		t.Fatal("incorrect padded length")
	}
	if err := validProfileAvatar(large + "AAAA"); err == nil {
		t.Fatal("excessive image length accepted")
	}
	account := Account{User: User{Role: "admin", AvatarURL: large}, Avatars: &avatarLibrary{CurrentID: "one", Previous: []profileAvatar{{ID: "two", URL: large}}}}
	next := avatarFixture(t, 2)
	if err := account.editAvatar(&next, nil, nil); err == nil || ProblemOf(err).Code != "avatar_library_full" {
		t.Fatal("aggregate byte budget not enforced")
	}
	if account.Avatars.CurrentID != "one" || len(account.Avatars.Previous) != 1 {
		t.Fatal("failed upload changed history")
	}
}
