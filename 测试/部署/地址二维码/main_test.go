package main

import (
	"bytes"
	"net/url"
	"os"
	"path/filepath"
	"strconv"
	"strings"
	"testing"
)

func TestURLRoundTripAndCredentialRejection(t *testing.T) {
	original := "https://example.com/%E4%B8%AD%E6%96%87/client/?view=mobile&ref=a%26b#section"
	c, err := parseCard("用户端|" + original)
	if err != nil || c.URL != original {
		t.Fatalf("URL changed: %q %v", c.URL, err)
	}
	for _, raw := range []string{"https://user:pass@example.com/", "https://example.com/?token=secret", "http://example.com/", "https://0.0.0.0:8080/", "https://[::]:8080/", "javascript:alert(1)", "https://example.com/\n"} {
		if _, err := parseCard("入口|" + raw); err == nil {
			t.Errorf("accepted invalid or secret-bearing address")
		}
	}
}

func TestPlainAndNarrowTerminalsHaveNoANSI(t *testing.T) {
	c, _ := parseCard("用户端|https://example.com/client/")
	t.Setenv("NO_COLOR", "")
	var b bytes.Buffer
	terminalCard(&b, c, 200, true, true)
	if strings.Contains(b.String(), "\x1b") || !strings.Contains(b.String(), c.URL) {
		t.Fatal("NO_COLOR presence must produce plain output")
	}
	b.Reset()
	terminalCard(&b, c, 1, true, false)
	if strings.Contains(b.String(), "\x1b") {
		t.Fatal("narrow terminal emitted a clipped QR")
	}
}

func TestMacAccessCardsShowLinkToLocalPage(t *testing.T) {
	for _, mode := range []struct {
		name    string
		noColor bool
	}{{"color", false}, {"no color", true}} {
		t.Run(mode.name, func(t *testing.T) {
			if mode.noColor {
				t.Setenv("NO_COLOR", "")
			} else if previous, set := os.LookupEnv("NO_COLOR"); set {
				if err := os.Unsetenv("NO_COLOR"); err != nil {
					t.Fatal(err)
				}
				t.Cleanup(func() { _ = os.Setenv("NO_COLOR", previous) })
			}
			dir := filepath.Join(t.TempDir(), "学术服务平台", "后端代码 空格 #%")
			var out bytes.Buffer
			err := run([]string{"--output-dir", dir, "--entry", "用户端|https://example.com/client/", "--access-cards", "--ansi"}, &out)
			if err != nil {
				t.Fatal(err)
			}
			label, line, ok := strings.Cut(strings.TrimSpace(out.String()), "本地二维码页面（⌘+双击链接打开）：\n")
			if !ok || label == "" {
				t.Fatal("missing local page hint")
			}
			if mode.noColor {
				if strings.Contains(out.String(), "\x1b") {
					t.Fatal("plain output emitted terminal control codes")
				}
			} else {
				if !strings.HasPrefix(line, "\x1b[32;4m") || !strings.HasSuffix(line, "\x1b[0m") {
					t.Fatal("local link must be green and underlined")
				}
				line = strings.TrimSuffix(strings.TrimPrefix(line, "\x1b[32;4m"), "\x1b[0m")
			}
			if !strings.HasSuffix(line, "/学术服务平台/后端代码%20空格%20%23%25/index.html") {
				t.Fatalf("expected readable Chinese and escaped URL delimiters: %q", line)
			}
			link, err := url.Parse(line)
			localPath := "/" + strings.TrimPrefix(filepath.ToSlash(filepath.Join(dir, "index.html")), "/")
			if err != nil || !strings.HasPrefix(line, "file:///") || link.Path != localPath || link.RawQuery != "" || link.Fragment != "" {
				t.Fatalf("link does not open the local page: %q, %v", line, err)
			}
			if _, err = os.Stat(filepath.Join(dir, "index.html")); err != nil {
				t.Fatal(err)
			}
		})
	}
}

func TestLocalPageLinkEscapesControlsAndDelimiters(t *testing.T) {
	const path = "/代码/测试?#%20\n\x1b/index.html"
	if link := localPageLink(path); link != "file:///代码/测试%3F%23%2520%0A%1B/index.html" {
		t.Fatalf("unsafe file link: %q", link)
	}
}

func TestOfflineFilesAndExpiry(t *testing.T) {
	dir := filepath.Join(t.TempDir(), "中文 空格")
	var b bytes.Buffer
	args := []string{"--output-dir", dir, "--entry", "用户端|https://example.com/client/", "--entry", "管理端|https://example.com/admin/"}
	if err := run(args, &b); err != nil {
		t.Fatal(err)
	}
	for _, name := range []string{"index.html", "01.svg", "02.svg", "01.png", "02.png"} {
		if st, err := os.Stat(filepath.Join(dir, name)); err != nil || st.Size() == 0 {
			t.Fatalf("missing output %s", name)
		}
	}
	html, _ := os.ReadFile(filepath.Join(dir, "index.html"))
	if !bytes.Contains(html, []byte("https://example.com/admin/")) || !bytes.Contains(html, []byte("<svg")) {
		t.Fatal("page missing inline code or exact URL")
	}
	if err := run([]string{"--expire", "--output-dir", dir}, &b); err != nil {
		t.Fatal(err)
	}
	html, _ = os.ReadFile(filepath.Join(dir, "index.html"))
	if !bytes.Contains(html, []byte("本次部署已结束")) || bytes.Contains(html, []byte("<svg")) {
		t.Fatal("expired page still presents QR")
	}
}

func TestInvalidAddressDoesNotPublishFilesOrSecrets(t *testing.T) {
	dir := filepath.Join(t.TempDir(), "invalid")
	var b bytes.Buffer
	err := run([]string{"--output-dir", dir, "--entry", "管理端|https://admin:secret@example.com/admin/"}, &b)
	if err == nil || strings.Contains(b.String(), "secret") {
		t.Fatal("invalid entry was published")
	}
	if _, err := os.Stat(dir); !os.IsNotExist(err) {
		t.Fatal("validation failure wrote output")
	}
}

func TestSymlinkOutputIsPreserved(t *testing.T) {
	target := t.TempDir()
	link := filepath.Join(t.TempDir(), "link")
	if err := os.Symlink(target, link); err != nil {
		t.Skip(err)
	}
	var b bytes.Buffer
	if err := run([]string{"--output-dir", link, "--entry", "入口|https://example.com/"}, &b); err == nil {
		t.Fatal("followed symlink")
	}
	if files, _ := os.ReadDir(target); len(files) != 0 {
		t.Fatal("changed symlink target")
	}
}

func TestLANCardsKeepPhoneQRCodeAndUseLoopbackForDesktop(t *testing.T) {
	dir := t.TempDir()
	var log bytes.Buffer
	args := []string{"--output-dir", dir, "--lan-browser", "--access-cards"}
	mobile := "https://192.168.77.42:8180"
	for _, route := range []string{"/client/", "/admin/"} {
		args = append(args, "--entry", "测试|"+mobile+route)
	}
	if err := run(args, &log); err != nil {
		t.Fatal(err)
	}
	data, err := os.ReadFile(filepath.Join(dir, "index.html"))
	if err != nil {
		t.Fatal(err)
	}
	for _, route := range []string{"/client/", "/admin/"} {
		original, err := parseCard("测试|" + mobile + route)
		if err != nil || !bytes.Contains(data, []byte(svgFor(original))) ||
			!strings.Contains(string(data), ">"+mobile+route+"</textarea>") ||
			!strings.Contains(string(data), "href=\"https://127.0.0.1:8180"+route+"\"") ||
			strings.Contains(string(data), "href=\""+mobile) || strings.Contains(log.String(), mobile) {
			t.Fatalf("手机二维码、复制框或本机按钮地址错误 %s", route)
		}
	}
	for _, target := range []string{"https://example.com:8180/client/", mobile + "/client/?next=foo", mobile + "/extra/"} {
		if err := run([]string{"--output-dir", dir, "--lan-browser", "--entry", "测试|" + target}, &log); err == nil {
			t.Fatal("错误接受非本轮局域网入口")
		}
	}
}

func TestTerminalPartsMatchEachCard(t *testing.T) {
	t.Setenv("NO_COLOR", "")
	if err := os.Unsetenv("NO_COLOR"); err != nil {
		t.Fatal(err)
	}
	dir := filepath.Join(t.TempDir(), "学术服务平台 #1")
	args := []string{"--output-dir", dir, "--terminal-parts", "--lan-browser", "--ansi", "--terminal-width", "120"}
	entries := []string{"用户端|https://192.168.77.42:8180/client/", "管理端|https://192.168.77.42:8180/admin/"}
	for _, entry := range entries {
		args = append(args, "--entry", entry)
	}
	var output bytes.Buffer
	if err := run(args, &output); err != nil {
		t.Fatal(err)
	}
	doc, err := os.ReadFile(filepath.Join(dir, "index.html"))
	if err != nil {
		t.Fatal(err)
	}
	page, pixels, ok := strings.Cut(output.String(), "\n")
	if !ok || page != localPageLink(filepath.Join(dir, "index.html")) || !strings.HasSuffix(page, "/学术服务平台%20%231/index.html") {
		t.Fatal("首行应仅包含可直接打开的中文页面链接")
	}
	var expected strings.Builder
	for i, entry := range entries {
		c, err := parseCard(entry)
		if err != nil {
			t.Fatal(err)
		}
		id := strconv.Itoa(i + 1)
		if !bytes.Contains(doc, []byte("id=\"entry-"+id+"\" tabindex=\"-1\"><h2>"+c.Label+"</h2>")) {
			t.Fatalf("入口 %s 卡片定位错误", id)
		}
		var original bytes.Buffer
		terminalCard(&original, c, 120, true, true)
		rows := 0
		for _, row := range strings.Split(original.String(), "\n") {
			if strings.HasPrefix(row, "\x1b[30;47m") {
				expected.WriteString(id + "\t" + row + "\n")
				rows++
			}
		}
		if rows != (len(c.Bitmap)+1)/2 {
			t.Fatalf("入口 %s 输出不完整", id)
		}
	}
	if pixels != expected.String() {
		t.Fatal("二维码行与原始入口的画面、顺序或分组不符")
	}
	if files, err := os.ReadDir(dir); err != nil || len(files) != 5 {
		t.Fatal("分组展示不应增加二维码目录的文件")
	}
}

func TestTerminalPartsPlainNarrowOrExpired(t *testing.T) {
	dir := filepath.Join(t.TempDir(), "测试")
	t.Setenv("NO_COLOR", "")
	if err := os.Unsetenv("NO_COLOR"); err != nil {
		t.Fatal(err)
	}
	args := []string{"--output-dir", dir, "--terminal-parts", "--entry", "用户端|https://example.com/client/"}
	checkLinkOnly := func(flags ...string) {
		t.Helper()
		var output bytes.Buffer
		if err := run(append(args, flags...), &output); err != nil {
			t.Fatal(err)
		}
		if output.String() != localPageLink(filepath.Join(dir, "index.html"))+"\n" {
			t.Fatalf("纯文本或窄屏仅应返回本地链接，参数 %v", flags)
		}
	}
	checkLinkOnly("--terminal-width", "120")
	checkLinkOnly("--ansi", "--terminal-width", "10")
	t.Setenv("NO_COLOR", "")
	checkLinkOnly("--ansi", "--terminal-width", "120")
	doc, err := os.ReadFile(filepath.Join(dir, "index.html"))
	if err != nil || !bytes.Contains(doc, []byte("id=\"entry-1\"")) || bytes.Contains(doc, []byte("id=\"entry-2\"")) {
		t.Fatal("单入口不应生成多余的卡片")
	}
	var output bytes.Buffer
	if err := run([]string{"--output-dir", dir, "--terminal-parts", "--expire"}, &output); err != nil || output.Len() != 0 {
		t.Fatal("失效操作不应再向终端公布入口")
	}
}
