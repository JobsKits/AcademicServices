// Created by Jobs on 2026年12月14日，星期一.
package platform

import (
	"net/http/httptest"
	"os"
	"path/filepath"
	"testing"
)

func TestShopDatabaseAssetsOnlyInDebug(t *testing.T) {
	dir := t.TempDir()
	for _, name := range []string{"index.html", "databases.html", "databases.js", "databases.css"} {
		if err := os.WriteFile(filepath.Join(dir, name), []byte("fixture"), 0600); err != nil {
			t.Fatal(err)
		}
	}
	paths := []string{"databases.html", "databases.js", "databases.css", "%64atabases.html?test=1", "sub/../databases.html"}
	if os.Symlink("databases.html", filepath.Join(dir, "alias.html")) == nil {
		paths = append(paths, "alias.html")
	}
	for _, environment := range []string{"debug", "production", "development", "test"} {
		api := NewAPI(NewEngine(NewMemoryStore()), Config{Environment: environment, ClientStaticDir: dir, DemoMode: environment == "development"})
		for _, name := range append(paths, "") {
			req := httptest.NewRequest("GET", "https://shop.test/client/"+name, nil)
			out := httptest.NewRecorder()
			api.ServeHTTP(out, req)
			want := 404
			if name == "" || environment == "debug" {
				want = 200
			}
			if out.Code != want {
				t.Errorf("%s %q: got %d, want %d", environment, name, out.Code, want)
			}
		}
	}
}
