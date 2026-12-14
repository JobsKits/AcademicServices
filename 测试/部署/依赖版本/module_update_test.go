package main

import (
	"bytes"
	"fmt"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"testing"
)

func runFakeUpdateSDK(args []string, caseName string) int {
	if len(args) == 0 || os.Getenv("GOSUMDB") != "sum.golang.org" ||
		os.Getenv("GOWORK") != "off" || os.Getenv("GOTOOLCHAIN") != "local" || os.Getenv("GOPROXY") != "https://fixture.invalid" ||
		!filepath.IsAbs(os.Getenv("PWD")) || !strings.EqualFold(filepath.Base(os.Getenv("PWD")), "Module") {
		return 60
	}
	for _, key := range []string{"APP_ENV", "LAN_DEBUG_HTTPS", "LISTEN_ADDR", "DATA_DIR", "ACADEMIC_DEPLOYMENT_STORAGE",
		"ADMIN_PASSWORD", "ACADEMIC_DEBUG_ADMIN_PREFILL_KEY", "SMTP_HOST", "LOCAL_TLS_CERT", "TEST_DATABASE_URL", "FUTURE_RUNTIME_SETTING"} {
		if _, present := os.LookupEnv(key); present {
			return 69
		}
	}
	var candidate, overlay string
	for _, arg := range args {
		if value, ok := strings.CutPrefix(arg, "-modfile="); ok {
			candidate = value
		}
		if value, ok := strings.CutPrefix(arg, "-overlay="); ok {
			overlay = value
		}
	}
	if candidate == "" || filepath.Base(candidate) != "candidate.mod" {
		return 61
	}
	switch args[0] {
	case "get":
		if !slices.Contains(args, "example.com/required@v1.2.0") {
			return 62
		}
		if err := os.WriteFile(candidate, []byte("updated go.mod"), 0600); err != nil {
			return 63
		}
		if err := os.WriteFile(strings.TrimSuffix(candidate, ".mod")+".sum", []byte("updated go.sum"), 0600); err != nil {
			return 64
		}
	case "list":
		if slices.Contains(args, "./internal/platform") {
			if overlay == "" {
				return 65
			}
			if caseName != "no discovered regression" {
				fmt.Println("yes")
			}
		} else if caseName == "pin mismatch" {
			fmt.Println("example.com/required v1.1.0")
		} else {
			fmt.Println("example.com/required v1.2.0")
		}
	case "test":
		payload, err := os.ReadFile(overlay)
		if err != nil || !bytes.Contains(payload, []byte("business_test.go")) || !slices.Contains(args, "-mod=readonly") {
			return 65
		}
		if caseName == "regression fails" {
			return 66
		}
		if caseName == "simultaneous edit" && os.WriteFile("go.sum", []byte("operator edit"), 0600) != nil {
			return 67
		}
	default:
		return 68
	}
	return 0
}

func TestModuleUpdatePublishesOnlySuccessfulCandidate(t *testing.T) {
	for _, check := range []struct {
		name string
		code int
	}{
		{"success", 0},
		{"pin mismatch", 3},
		{"no discovered regression", 3},
		{"regression fails", 3},
		{"simultaneous edit", 2},
		{"pending transaction", 2},
	} {
		t.Run(check.name, func(t *testing.T) {
			sdk, module, baseline := reportFixture(t)
			fixture := t.TempDir()
			report := filepath.Join(fixture, "updates.tsv")
			files := map[string]string{
				report: "example.com/required\tv1.1.0\tv1.2.0\n",
				filepath.Join(fixture, "business_test.go"):     "package platform\n",
				filepath.Join(module, ".update-test-scenario"): check.name,
			}
			for path, content := range files {
				if err := os.WriteFile(path, []byte(content), 0600); err != nil {
					t.Fatal(err)
				}
			}
			guard := filepath.Join(module, moduleUpdateGuard)
			if check.name == "pending transaction" {
				if err := os.Mkdir(guard, 0700); err != nil {
					t.Fatal(err)
				}
			}
			originalMod, _ := os.ReadFile(baseline)
			originalSum, _ := os.ReadFile(strings.TrimSuffix(baseline, ".mod") + ".sum")
			for _, key := range []string{"APP_ENV", "LAN_DEBUG_HTTPS", "LISTEN_ADDR", "DATA_DIR", "ACADEMIC_DEPLOYMENT_STORAGE",
				"ADMIN_PASSWORD", "ACADEMIC_DEBUG_ADMIN_PREFILL_KEY", "SMTP_HOST", "LOCAL_TLS_CERT", "TEST_DATABASE_URL", "FUTURE_RUNTIME_SETTING"} {
				t.Setenv(key, "isolated-fixture-must-not-inherit")
			}
			t.Setenv("GOSUMDB", "off")
			t.Setenv("GOPROXY", "https://fixture.invalid")
			t.Setenv("PWD", "not-the-source-directory")
			var out, stderr bytes.Buffer
			code := run([]string{"--apply-module-update", "--go-bin", sdk, "--module-dir", module,
				"--modfile", baseline, "--update-report", report, "--tests-dir", fixture}, &out, &stderr, nil)
			if code != check.code {
				t.Fatalf("exit %d, want %d: %s%s", code, check.code, &out, &stderr)
			}
			expectedMod, expectedSum := originalMod, originalSum
			if code == 0 {
				expectedMod, expectedSum = []byte("updated go.mod"), []byte("updated go.sum")
			} else if check.name == "simultaneous edit" {
				expectedSum = []byte("operator edit")
			}
			for name, expected := range map[string][]byte{"go.mod": expectedMod, "go.sum": expectedSum} {
				raw, err := os.ReadFile(filepath.Join(module, name))
				if err != nil || !bytes.Equal(raw, expected) {
					t.Fatalf("unwanted change to %s: %q, %v", name, raw, err)
				}
			}
			_, guardErr := os.Stat(guard)
			if (check.name == "pending transaction" && guardErr != nil) ||
				(check.name != "pending transaction" && !os.IsNotExist(guardErr)) {
				t.Fatalf("unexpected transaction guard state: %v", guardErr)
			}
		})
	}
}
