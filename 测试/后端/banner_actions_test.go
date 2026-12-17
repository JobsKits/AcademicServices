// Created by Jobs on 2026年12月14日，星期一.
package platform

import (
	"slices"
	"sync"
	"testing"
)

func TestBannerActionsAuthorizationOrderAndReceipts(t *testing.T) {
	_, server := apiSetup(t)
	admin := loginToken(t, server, "admin")
	customer := loginToken(t, server, "customer")
	const path = "/api/v1/admin/banners/seed-journal/actions"
	verify := func(rows map[string]any, expected ...string) {
		t.Helper()
		items, ok := rows["banners"].([]any)
		if !ok || len(items) != len(expected) {
			t.Fatalf("invalid banner response: expected %d, got %d", len(expected), len(items))
		}
		for i, item := range items {
			if item.(map[string]any)["id"] != "seed-"+expected[i] {
				t.Fatalf("wrong order at index %d", i)
			}
		}
	}
	post := func(user, key string, action BannerAction, status int) map[string]any {
		t.Helper()
		code, result := request(t, server, "POST", path, user, key, action)
		if code != status {
			t.Fatalf("%s: got %d, want %d", action.Action, code, status)
		}
		return result
	}
	up := BannerAction{Action: "move_up", ExpectedVersion: 1, NeighborID: "seed-graduation", NeighborVersion: 1}
	post(customer, uuid(), up, 403)
	post(admin, uuid(), BannerAction{Action: "bad", ExpectedVersion: 1}, 422)
	post(admin, uuid(), BannerAction{Action: "move_up", ExpectedVersion: 1, NeighborID: "seed-editing", NeighborVersion: 1}, 409)
	for range 2 {
		verify(post(admin, "first-banner-up", up, 200), "journal", "graduation", "editing")
	}
	_, public := request(t, server, "GET", "/api/v1/banners", "", "", nil)
	verify(public, "journal", "graduation", "editing")
	post(admin, uuid(), up, 409)
	down := BannerAction{Action: "move_down", ExpectedVersion: 2, NeighborID: "seed-graduation", NeighborVersion: 1}
	post(admin, uuid(), down, 409)
	down.NeighborVersion = 2
	verify(post(admin, uuid(), down, 200), "graduation", "journal", "editing")
	verify(post(admin, uuid(), BannerAction{Action: "deactivate", ExpectedVersion: 3}, 200), "graduation", "journal", "editing")
	_, public = request(t, server, "GET", "/api/v1/banners", "", "", nil)
	verify(public, "graduation", "editing")
	verify(post(admin, uuid(), BannerAction{Action: "activate", ExpectedVersion: 4}, 200), "graduation", "journal", "editing")
	remove := BannerAction{Action: "delete", ExpectedVersion: 5}
	post(admin, "first-banner-up", remove, 409)
	for range 2 {
		verify(post(admin, "delete-banner-key", remove, 200), "graduation", "editing")
	}
	_, result := request(t, server, "GET", "/api/v1/shop-operations/delete-banner-key", admin, "", nil)
	verify(result, "graduation", "editing")
	if status, _ := request(t, server, "GET", "/api/v1/shop-operations/delete-banner-key", customer, "", nil); status != 404 {
		t.Fatal("leaked admin operation")
	}
}

func TestBannerClearedListSurvivesRestart(t *testing.T) {
	dir := t.TempDir()
	file, err := OpenFileStore(dir)
	if err != nil {
		t.Fatal(err)
	}
	e := NewEngine(file)
	all := func() []*Banner {
		rows, err := e.Banners(testCtx, true)
		if err != nil {
			t.Fatal(err)
		}
		return rows
	}
	rows := all()
	for i := len(rows) - 1; i >= 0; i-- {
		if err = e.ActBanner(testCtx, testAdmin, rows[i].ID, uuid(), BannerAction{Action: "delete", ExpectedVersion: rows[i].Version}); err != nil {
			t.Fatal(err)
		}
	}
	empty := func() {
		t.Helper()
		if rows, err := e.Banners(testCtx, false); err != nil || rows == nil || len(rows) != 0 || len(all()) != 0 {
			t.Fatal("deleting the last banner must not restore the defaults", err)
		}
	}
	empty()
	file.Close()
	reopened, err := OpenFileStore(dir)
	if err != nil {
		t.Fatal(err)
	}
	defer reopened.Close()
	e = NewEngine(reopened)
	empty()
	if _, err = e.SaveBanner(testCtx, testAdmin, "", uuid(), bannerFixture(t)); err != nil || len(all()) != 1 {
		t.Fatal("new banner missing", err)
	}
}

func TestBannerConcurrentMoveAndStorageFailure(t *testing.T) {
	store := NewMemoryStore()
	e := NewEngine(store)
	if err := store.Update(testCtx, func(s *State) error {
		for _, row := range s.Banners {
			row.SortOrder = 7
		}
		return nil
	}); err != nil {
		t.Fatal(err)
	}
	move := func() error {
		return e.ActBanner(testCtx, testAdmin, "seed-editing", uuid(), BannerAction{
			Action: "move_down", ExpectedVersion: 1, NeighborID: "seed-graduation", NeighborVersion: 1,
		})
	}
	store.FailWrites = true
	if err := move(); err == nil {
		t.Fatal("failed writes must not commit")
	}
	store.FailWrites = false
	var group sync.WaitGroup
	errs := make([]error, 2)
	for i := range errs {
		group.Go(func() { errs[i] = move() })
	}
	group.Wait()
	if (errs[0] == nil) == (errs[1] == nil) {
		t.Fatal("exactly one change should commit", errs)
	}
	for _, err := range errs {
		if err != nil && ProblemOf(err).Status != 409 {
			t.Fatal(err)
		}
	}
	ordered, err := e.Banners(testCtx, false)
	if err != nil || len(ordered) != 3 || ordered[0].ID != "seed-graduation" || !slices.Equal([]int{ordered[0].SortOrder, ordered[1].SortOrder, ordered[2].SortOrder}, []int{0, 1, 2}) {
		t.Fatal("failed to normalize equal ranks", err)
	}
}
