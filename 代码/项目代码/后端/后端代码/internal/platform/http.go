package platform

import (
	"context"
	"crypto/pbkdf2"
	"crypto/rand"
	"crypto/sha256"
	"crypto/subtle"
	"crypto/x509"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"log/slog"
	"mime"
	"net"
	"net/http"
	"net/mail"
	"net/url"
	"os"
	"path/filepath"
	"strconv"
	"strings"
	"sync"
	"time"
	"unicode/utf8"
)

type Config struct {
	Environment            string
	Listen                 string
	DataDir                string
	DatabaseURL            string
	DeploymentStorage      string
	DebugPostgresRoot      string
	DebugAdminPrefillKey   string
	DeploymentAdminPrefill bool
	AdminStaticDir         string
	ClientStaticDir        string
	Origins                []string
	AdminPassword          string
	CustomerPassword       string
	PaymentMode            string
	ShopPaymentQR          string
	JobsIMBaseURL          string
	JobsIMHostToken        string
	JobsIMDebugRoots       *x509.CertPool
	JobsIMWidget           []byte
	DemoMode               bool
	LANDebugHTTPS          bool
	LocalTLSCert           string
	LocalTLSKey            string
	SMTPHost               string
	SMTPPort               string
	SMTPUsername           string
	SMTPPassword           string
	SMTPFrom               string
	SMTPTLSMode            string
}

func LoadConfig() (Config, error) {
	c := Config{Environment: env("APP_ENV", "development"), Listen: env("LISTEN_ADDR", "127.0.0.1:8080"), DataDir: env("DATA_DIR", "./data"), DatabaseURL: os.Getenv("DATABASE_URL"), AdminStaticDir: env("ADMIN_STATIC_DIR", "./admin-web"), ClientStaticDir: env("CLIENT_STATIC_DIR", defaultClientStaticDir()), AdminPassword: env("ADMIN_PASSWORD", "demo-admin-change-me"), CustomerPassword: env("DEMO_CUSTOMER_PASSWORD", "demo-customer")}
	c.DeploymentStorage = os.Getenv("ACADEMIC_DEPLOYMENT_STORAGE")
	c.DebugPostgresRoot = os.Getenv("ACADEMIC_DEBUG_POSTGRES_ROOT")
	c.DebugAdminPrefillKey = os.Getenv("ACADEMIC_DEBUG_ADMIN_PREFILL_KEY")
	c.DeploymentAdminPrefill = os.Getenv("ACADEMIC_DEPLOYMENT_ADMIN_PREFILL") == "1"
	defaultPaymentMode := "mock"
	if c.Environment == "production" || c.Environment == "debug" {
		defaultPaymentMode = "manual"
	}
	c.PaymentMode = env("PAYMENT_MODE", defaultPaymentMode)
	switch env("DEMO_MODE", "0") {
	case "0":
	case "1":
		c.DemoMode = true
		c.PaymentMode = "mock"
	default:
		return c, errors.New("DEMO_MODE must be 0 or 1")
	}
	if c.PaymentMode != "mock" && c.PaymentMode != "manual" && c.PaymentMode != "real" {
		return c, errors.New("PAYMENT_MODE must be mock, manual or real")
	}
	c.ShopPaymentQR = os.Getenv("SHOP_PAYMENT_QR")
	c.JobsIMBaseURL, c.JobsIMHostToken = os.Getenv("JOBS_IM_BASE_URL"), os.Getenv("JOBS_IM_HOST_CHAT_TOKEN")
	if err := validateJobsIMConfig(c.Environment, c.JobsIMBaseURL, c.JobsIMHostToken); err != nil {
		return c, err
	}
	widgetPath := os.Getenv("JOBS_IM_WIDGET_FILE")
	widgetHash := os.Getenv("JOBS_IM_WIDGET_SHA256")
	if widgetPath != "" || widgetHash != "" {
		var err error
		c.JobsIMWidget, err = loadJobsIMWidget(widgetPath, widgetHash)
		if err != nil {
			return c, err
		}
	}
	if path := os.Getenv("JOBS_IM_CA_FILE"); path != "" {
		var err error
		c.JobsIMDebugRoots, err = loadJobsIMDebugRoots(c.Environment, c.JobsIMBaseURL, path)
		if err != nil {
			return c, err
		}
	}
	if c.DemoMode {
		c.AdminPassword = "1234"
	}
	c.SMTPHost = strings.TrimSpace(os.Getenv("SMTP_HOST"))
	c.SMTPUsername, c.SMTPPassword = os.Getenv("SMTP_USERNAME"), os.Getenv("SMTP_PASSWORD")
	c.SMTPFrom, c.SMTPTLSMode = strings.TrimSpace(os.Getenv("SMTP_FROM")), env("SMTP_TLS_MODE", "starttls")
	if c.SMTPTLSMode != "starttls" && c.SMTPTLSMode != "implicit" {
		return c, errors.New("SMTP_TLS_MODE must be starttls or implicit")
	}
	smtpPort := "587"
	if c.SMTPTLSMode == "implicit" {
		smtpPort = "465"
	}
	c.SMTPPort = env("SMTP_PORT", smtpPort)
	for _, s := range strings.Split(os.Getenv("CORS_ORIGINS"), ",") {
		if strings.TrimSpace(s) != "" {
			c.Origins = append(c.Origins, strings.TrimSpace(s))
		}
	}
	if c.Environment != "development" && c.Environment != "test" && c.Environment != "debug" && c.Environment != "production" {
		return c, errors.New("APP_ENV must be development, test, debug or production")
	}
	host, _, err := net.SplitHostPort(c.Listen)
	if err != nil {
		return c, fmt.Errorf("LISTEN_ADDR: %w", err)
	}
	c.LocalTLSCert, c.LocalTLSKey = os.Getenv("LOCAL_TLS_CERT"), os.Getenv("LOCAL_TLS_KEY")
	if (c.LocalTLSCert == "") != (c.LocalTLSKey == "") {
		return c, errors.New("LOCAL_TLS_CERT and LOCAL_TLS_KEY must be supplied together")
	}
	if env("LAN_DEBUG_HTTP", "0") != "0" {
		return c, errors.New("LAN debugging requires HTTPS; use LAN_DEBUG_HTTPS and the local certificate pair")
	}
	switch env("LAN_DEBUG_HTTPS", "0") {
	case "0":
	case "1":
		ip := net.ParseIP(host)
		if (c.Environment != "production" && c.Environment != "debug") || c.DemoMode || strings.Contains(host, ":") || ip.To4() == nil || !ip.IsPrivate() {
			return c, errors.New("LAN_DEBUG_HTTPS requires a non-demo production or debug listener on a private IPv4 address")
		}
		c.LANDebugHTTPS = true
	default:
		return c, errors.New("LAN_DEBUG_HTTPS must be 0 or 1")
	}
	if c.LocalTLSCert == "" && (c.Environment != "test" || !isLoopbackHost(host)) {
		return c, errors.New("an HTTPS certificate and key are required; supply LOCAL_TLS_CERT and LOCAL_TLS_KEY")
	}
	for _, origin := range c.Origins {
		if _, ok := parseCORSOrigin(origin, c.Environment == "test" && c.LocalTLSCert == ""); !ok {
			return c, errors.New("CORS_ORIGINS must contain explicit HTTPS origins")
		}
	}
	if c.Environment == "debug" {
		if c.DemoMode || c.PaymentMode != "manual" || !filepath.IsAbs(c.DataDir) || c.ShopPaymentQR != "" {
			return c, errors.New("debug requires a dedicated absolute DATA_DIR, manual payment and the synthetic payment QR")
		}
		if c.DeploymentStorage == "registered-isolated" {
			if !filepath.IsAbs(c.DebugPostgresRoot) {
				return c, errors.New("debug requires the absolute Academic deployment root for registered PostgreSQL")
			}
		} else if c.DeploymentStorage != "isolated" || strings.TrimSpace(c.DatabaseURL) == "" {
			return c, errors.New("debug requires registered Academic PostgreSQL or a dedicated debug DATABASE_URL")
		}
		if !isLoopbackHost(host) && !c.LANDebugHTTPS {
			return c, errors.New("debug listener must be loopback or an explicitly selected private IPv4 address")
		}
		if c.JobsIMBaseURL == "" {
			return c, errors.New("debug requires the independently started JobsIM loopback service")
		}
		if !validDebugCredentials(c.AdminPassword, c.CustomerPassword) || len(c.Origins) != 0 {
			return c, errors.New("debug requires distinct temporary passwords of at least 12 characters and same-origin browser access")
		}
		// Joint debug isolates email delivery unless explicitly opted in for this run.
		if os.Getenv("ACADEMIC_DEBUG_SMTP") != "1" {
			c.SMTPHost = ""
		}
	}
	if c.SMTPHost != "" {
		if err := validateSMTPConfig(c); err != nil {
			return c, err
		}
	}
	if c.Environment == "production" {
		minimumPasswordLength := 12
		if os.Getenv("LOCAL_DEBUG_PASSWORDS") == "1" && net.ParseIP(host).IsLoopback() {
			minimumPasswordLength = 4
		}
		if (!c.DemoMode && (utf8.RuneCountInString(c.AdminPassword) < minimumPasswordLength || c.AdminPassword == "demo-admin-change-me")) || utf8.RuneCountInString(c.CustomerPassword) < minimumPasswordLength || c.CustomerPassword == "demo-customer" || c.AdminPassword == c.CustomerPassword {
			return c, fmt.Errorf("production requires distinct ADMIN_PASSWORD and DEMO_CUSTOMER_PASSWORD, at least %d characters, and no demo defaults", minimumPasswordLength)
		}
	}
	return c, nil
}

func isLoopbackHost(host string) bool {
	return strings.EqualFold(host, "localhost") || net.ParseIP(host).IsLoopback()
}

func parseCORSOrigin(origin string, allowTestHTTP bool) (*url.URL, bool) {
	parsed, err := url.Parse(origin)
	if err != nil || parsed.Hostname() == "" || parsed.User != nil || parsed.Path != "" ||
		parsed.ForceQuery || parsed.RawQuery != "" || strings.ContainsAny(origin, "#*") {
		return nil, false
	}
	return parsed, parsed.Scheme == "https" ||
		allowTestHTTP && parsed.Scheme == "http" && isLoopbackHost(parsed.Hostname())
}

func validateSMTPConfig(c Config) error {
	if strings.ContainsAny(c.SMTPHost, " \t\r\n/") || strings.Contains(c.SMTPHost, ":") && net.ParseIP(c.SMTPHost) == nil {
		return errors.New("SMTP_HOST must be a host name or IP address without a port")
	}
	port, err := strconv.Atoi(c.SMTPPort)
	if err != nil || port < 1 || port > 65535 {
		return errors.New("SMTP_PORT must be between 1 and 65535")
	}
	if _, err := mail.ParseAddress(c.SMTPFrom); err != nil || strings.ContainsAny(c.SMTPFrom, "\r\n") {
		return errors.New("SMTP_FROM must contain a valid sender address")
	}
	if (c.SMTPUsername == "") != (c.SMTPPassword == "") {
		return errors.New("SMTP_USERNAME and SMTP_PASSWORD must be supplied together")
	}
	return nil
}

func validDebugCredentials(adminPassword, buyerPassword string) bool {
	return utf8.RuneCountInString(adminPassword) >= 12 && utf8.RuneCountInString(buyerPassword) >= 12 &&
		adminPassword != "demo-admin-change-me" && buyerPassword != "demo-customer" && adminPassword != buyerPassword
}
func env(k, d string) string {
	if v := os.Getenv(k); v != "" {
		return v
	}
	return d
}

// A relocated source tree or executable keeps the standard Web as its default.
// Deployment still supplies its explicit static root through CLIENT_STATIC_DIR.
func defaultClientStaticDir() string {
	var starts []string
	if executable, err := os.Executable(); err == nil {
		starts = append(starts, filepath.Dir(executable))
	}
	if working, err := os.Getwd(); err == nil {
		starts = append(starts, working)
	}
	for _, start := range starts {
		for directory := start; ; directory = filepath.Dir(directory) {
			for _, relative := range []string{"代码/项目代码/前端/PC端/Web", "前端/PC端/Web"} {
				candidate := filepath.Join(directory, filepath.FromSlash(relative))
				if info, err := os.Stat(filepath.Join(candidate, "index.html")); err == nil && !info.IsDir() {
					return candidate
				}
			}
			if filepath.Dir(directory) == directory {
				break
			}
		}
	}
	return "./client-web"
}

type credential struct {
	user         User
	jobsIMUserID string
	salt         []byte
	hash         []byte
}
type session struct {
	user    User
	expires time.Time
}
type loginRate struct {
	count int
	since time.Time
}
type API struct {
	engine          *Engine
	config          Config
	credentials     map[string]credential
	mu              sync.Mutex
	sessions        map[string]session
	rates           map[string]loginRate
	static          http.Handler
	clientStatic    http.Handler
	adminPrefill    *deploymentPrefill
	customerPrefill *deploymentPrefill
	emailCodes      map[string]emailChallenge
	emailRates      map[string]loginRate
	sendEmail       func(context.Context, string, string, string) error
}

func NewAPI(engine *Engine, c Config) *API {
	if c.DemoMode {
		c.PaymentMode = "mock"
		c.AdminPassword = "1234"
	}
	if c.PaymentMode != "" {
		engine.PaymentMode = c.PaymentMode
	} else if c.Environment == "production" || c.Environment == "debug" {
		engine.PaymentMode = "manual"
	}
	engine.shopIsolatedDemo = c.DemoMode || c.LANDebugHTTPS && c.Environment != "debug"
	engine.shopDebugTeachers = c.Environment != "production" && !engine.shopIsolatedDemo && engine.PaymentMode == "manual"
	if engine.shopIsolatedDemo {
		engine.JobsIM = nil
	} else if c.JobsIMBaseURL != "" || c.JobsIMHostToken != "" {
		engine.JobsIM = nil
		if validateJobsIMConfig(c.Environment, c.JobsIMBaseURL, c.JobsIMHostToken) == nil {
			engine.JobsIM = newJobsIMBridge(c.JobsIMBaseURL, c.JobsIMHostToken)
			engine.JobsIM.widgetSource = c.JobsIMWidget
		}
		if engine.JobsIM != nil && c.JobsIMDebugRoots != nil {
			engine.JobsIM.trustDebugCA(c.JobsIMDebugRoots)
		}
	}
	a := &API{engine: engine, config: c, credentials: map[string]credential{}, sessions: map[string]session{}, rates: map[string]loginRate{}, emailCodes: map[string]emailChallenge{}, emailRates: map[string]loginRate{}}
	a.sendEmail = a.deliverEmail
	a.adminPrefill = newDeploymentPrefill(c, "admin", "/admin/", c.AdminPassword)
	a.customerPrefill = newDeploymentPrefill(c, "customer", "/client/", c.CustomerPassword)
	a.addUser("admin", c.AdminPassword, User{ID: "admin", Name: "运营管理员", Role: "admin"})
	a.addUser("customer", c.CustomerPassword, User{ID: "customer", Name: "客户", Role: "customer"})
	if c.Environment != "production" {
		a.addUser("customer2", c.CustomerPassword, User{ID: "customer2", Name: "第二位客户", Role: "customer"})
		if engine.shopDebugTeachers {
			a.addUser("customer3", c.CustomerPassword, User{ID: "customer3", Name: "第三位客户", Role: "customer"})
		}
	}
	if c.AdminStaticDir != "" {
		a.static = shopSPA(c.AdminStaticDir, "/admin/", a.adminPrefill, false)
	}
	if c.ClientStaticDir != "" {
		a.clientStatic = shopSPA(c.ClientStaticDir, "/client/", a.customerPrefill, c.Environment == "debug")
	}
	return a
}

// Serve only files under the configured root, with index fallback for extensionless routes.
func spa(dir, prefix string) http.Handler {
	return shopSPA(dir, prefix, nil, false)
}

func shopSPA(dir, prefix string, prefill *deploymentPrefill, debug bool) http.Handler {
	root, err := filepath.Abs(dir)
	if err != nil {
		return http.NotFoundHandler()
	}
	if resolved, err := filepath.EvalSymlinks(root); err == nil {
		root = resolved
	}
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		name := strings.TrimPrefix(r.URL.Path, prefix)
		candidate := filepath.Join(root, filepath.FromSlash(name))
		rel, err := filepath.Rel(root, candidate)
		if err != nil || rel == ".." || strings.HasPrefix(rel, ".."+string(filepath.Separator)) {
			http.NotFound(w, r)
			return
		}
		info, statErr := os.Stat(candidate)
		if statErr == nil && info.IsDir() {
			candidate = filepath.Join(candidate, "index.html")
		}
		if os.IsNotExist(statErr) && filepath.Ext(name) == "" {
			candidate = filepath.Join(root, "index.html")
		}
		resolved, err := filepath.EvalSymlinks(candidate)
		if err != nil {
			http.NotFound(w, r)
			return
		}
		rel, err = filepath.Rel(root, resolved)
		if err != nil || rel == ".." || strings.HasPrefix(rel, ".."+string(filepath.Separator)) {
			http.NotFound(w, r)
			return
		}
		// 在解析真实路径后限制调试说明，避免文件别名绕过页脚的显示条件。
		if !debug && prefix == "/client/" {
			switch strings.ToLower(filepath.Base(resolved)) {
			case "databases.html", "databases.js", "databases.css":
				http.NotFound(w, r)
				return
			}
		}
		f, err := os.Open(resolved)
		if err != nil {
			http.NotFound(w, r)
			return
		}
		defer f.Close()
		info, err = f.Stat()
		if err != nil || info.IsDir() {
			http.NotFound(w, r)
			return
		}
		if prefill != nil && name == "" && prefill.serveLoginPage(w, r, f, info.Size()) {
			return
		}
		http.ServeContent(w, r, filepath.Base(resolved), info.ModTime(), f)
	})
}
func (a *API) addUser(name, password string, user User) {
	user.Username = name
	user.AvatarURL = randomAvatar()
	salt := make([]byte, 16)
	if _, err := rand.Read(salt); err != nil {
		panic(err)
	}
	h, err := pbkdf2.Key(sha256.New, password, salt, 210000, 32)
	if err != nil {
		panic(err)
	}
	a.credentials[name] = credential{user: user, salt: salt, hash: h}
}
func respond(w http.ResponseWriter, status int, v any) {
	w.Header().Set("Content-Type", "application/json; charset=utf-8")
	w.WriteHeader(status)
	_ = json.NewEncoder(w).Encode(v)
}
func fail(w http.ResponseWriter, err error) {
	p := ProblemOf(err)
	if p.Status >= 500 {
		slog.Error("request storage failure", "error", err)
	}
	respond(w, p.Status, map[string]any{"error": map[string]string{"code": p.Code, "message": p.Message}})
}
func decode(w http.ResponseWriter, r *http.Request, out any) error {
	return decodeLimit(w, r, out, 256<<10)
}
func decodeLimit(w http.ResponseWriter, r *http.Request, out any, limit int64) error {
	r.Body = http.MaxBytesReader(w, r.Body, limit)
	d := json.NewDecoder(r.Body)
	d.DisallowUnknownFields()
	if err := d.Decode(out); err != nil {
		return invalid("请求正文无效或含未知字段")
	}
	var extra any
	if err := d.Decode(&extra); err != io.EOF {
		return invalid("请求应只包含一个JSON对象")
	}
	return nil
}
func (a *API) authenticate(r *http.Request) (User, error) {
	token := strings.TrimPrefix(r.Header.Get("Authorization"), "Bearer ")
	if token == "" || token == r.Header.Get("Authorization") {
		return User{}, &Problem{401, "unauthorized", "请先登录"}
	}
	a.mu.Lock()
	defer a.mu.Unlock()
	s, ok := a.sessions[token]
	if !ok || !a.engine.Now().Before(s.expires) {
		delete(a.sessions, token)
		return User{}, &Problem{401, "unauthorized", "登录已失效，请重新登录"}
	}
	return s.user, nil
}
func (a *API) login(w http.ResponseWriter, r *http.Request) {
	var in struct {
		Account  string `json:"account"`
		Password string `json:"password"`
	}
	if err := decode(w, r, &in); err != nil {
		fail(w, err)
		return
	}
	if len(in.Password) > 512 || len(in.Account) > 254 {
		fail(w, invalid("账号或密码长度无效"))
		return
	}
	now := a.engine.Now()
	host, _, _ := net.SplitHostPort(r.RemoteAddr)
	rateKey := host
	a.mu.Lock()
	rate := a.rates[rateKey]
	if now.Sub(rate.since) > time.Minute {
		rate = loginRate{since: now}
	}
	rate.count++
	a.rates[rateKey] = rate
	for k, v := range a.rates {
		if now.Sub(v.since) > 2*time.Minute {
			delete(a.rates, k)
		}
	}
	a.mu.Unlock()
	if rate.count > 10 {
		fail(w, &Problem{429, "rate_limit", "尝试过于频繁，请稍后再试"})
		return
	}
	c, ok, err := a.findCredential(r.Context(), in.Account)
	if err != nil {
		fail(w, err)
		return
	}
	if !ok {
		c = a.credentials["customer"]
	}
	if c.jobsIMUserID != "" {
		if err := a.engine.verifyTeacherLogin(r.Context(), c, in.Password); err != nil {
			fail(w, err)
			return
		}
	} else {
		h, _ := pbkdf2.Key(sha256.New, in.Password, c.salt, 210000, 32)
		if !ok || subtle.ConstantTimeCompare(h, c.hash) != 1 {
			fail(w, &Problem{401, "unauthorized", "账号或密码不正确"})
			return
		}
	}
	b := make([]byte, 32)
	if _, err := rand.Read(b); err != nil {
		fail(w, err)
		return
	}
	token := hex.EncodeToString(b)
	a.mu.Lock()
	// A concurrent reset must not publish a new session from the old password.
	current, stillValid, lookupErr := a.findCredential(r.Context(), in.Account)
	if lookupErr != nil || !stillValid || current.user.ID != c.user.ID || current.jobsIMUserID != c.jobsIMUserID || subtle.ConstantTimeCompare(current.hash, c.hash) != 1 {
		a.mu.Unlock()
		if lookupErr != nil {
			fail(w, lookupErr)
		} else {
			fail(w, &Problem{401, "unauthorized", "账号或密码已变化，请重新登录"})
		}
		return
	}
	c.user = current.user
	for k, s := range a.sessions {
		if !now.Before(s.expires) {
			delete(a.sessions, k)
		}
	}
	if len(a.sessions) >= 1000 {
		a.mu.Unlock()
		fail(w, &Problem{429, "session_limit", "在线会话过多，请稍后重试"})
		return
	}
	a.sessions[token] = session{c.user, now.Add(8 * time.Hour)}
	a.mu.Unlock()
	respond(w, 200, map[string]any{"token": token, "user": c.user, "expires_at": timestamp(now.Add(8 * time.Hour))})
}
func (a *API) ServeHTTP(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("X-Content-Type-Options", "nosniff")
	w.Header().Set("Referrer-Policy", "no-referrer")
	w.Header().Set("Cache-Control", "no-store")
	allowTestHTTP := a.config.Environment == "test" && a.config.LocalTLSCert == "" && r.TLS == nil
	if r.TLS == nil && !allowTestHTTP {
		fail(w, &Problem{http.StatusUpgradeRequired, "https_required", "请通过 HTTPS 访问"})
		return
	}
	origin := r.Header.Get("Origin")
	if origin != "" {
		parsed, valid := parseCORSOrigin(origin, allowTestHTTP)
		allowed := valid && parsed.Host == r.Host
		if valid && !allowed {
			for _, o := range a.config.Origins {
				if o == origin {
					allowed = true
					break
				}
			}
		}
		if !allowed {
			fail(w, denied())
			return
		}
		w.Header().Set("Access-Control-Allow-Origin", origin)
		w.Header().Add("Vary", "Origin")
		w.Header().Set("Access-Control-Allow-Headers", "Authorization, Content-Type, Idempotency-Key")
		w.Header().Set("Access-Control-Allow-Methods", "GET, POST, PUT, OPTIONS")
	}
	if r.Method == "OPTIONS" {
		w.WriteHeader(204)
		return
	}
	if (r.URL.Path == "/healthz" || r.URL.Path == "/api/v1/health") && r.Method == "GET" {
		ctx, cancel := context.WithTimeout(r.Context(), 2*time.Second)
		defer cancel()
		if err := a.engine.Store.View(ctx, func(s *State) error { return nil }); err != nil {
			fail(w, err)
			return
		}
		respond(w, 200, map[string]any{"status": "ok", "version": shopRuntimeVersion, "environment": a.config.Environment, "payment_mode": a.engine.PaymentMode, "demo_mode": a.config.DemoMode, "debug_mode": a.config.Environment == "debug"})
		return
	}
	if r.URL.Path == "/" && r.Method == "GET" {
		http.Redirect(w, r, "/admin/", http.StatusTemporaryRedirect)
		return
	}
	if r.URL.Path == "/admin" {
		http.Redirect(w, r, "/admin/", http.StatusTemporaryRedirect)
		return
	}
	if r.URL.Path == "/client" {
		http.Redirect(w, r, "/client/", http.StatusTemporaryRedirect)
		return
	}
	if strings.HasPrefix(r.URL.Path, "/client/") && r.Method == "GET" {
		if a.clientStatic == nil {
			http.NotFound(w, r)
			return
		}
		a.clientStatic.ServeHTTP(w, r)
		return
	}
	if strings.HasPrefix(r.URL.Path, "/admin/") && r.Method == "GET" {
		if a.static == nil {
			http.NotFound(w, r)
			return
		}
		a.static.ServeHTTP(w, r)
		return
	}
	if r.URL.Path == "/api/v1/auth/login" && r.Method == "POST" {
		a.login(w, r)
		return
	}
	switch r.URL.Path {
	case debugAdminPrefillRoute, debugAdminPrefillRoute + "/issue":
		a.adminPrefill.serve(w, r)
		return
	case debugCustomerPrefillRoute, debugCustomerPrefillRoute + "/issue":
		a.customerPrefill.serve(w, r)
		return
	}
	if a.publicAuth(w, r) {
		return
	}
	if r.URL.Path == "/api/v1/services" && r.Method == "GET" {
		s, err := a.engine.Services(r.Context())
		if err != nil {
			fail(w, err)
			return
		}
		respond(w, 200, map[string]any{"services": s})
		return
	}
	if a.publicShop(w, r) {
		return
	}
	u, err := a.authenticate(r)
	if err != nil {
		fail(w, err)
		return
	}
	ctx, cancel := context.WithTimeout(r.Context(), 15*time.Second)
	defer cancel()
	if a.privateAuth(w, r, ctx, u) {
		return
	}
	if a.privateShop(w, r, ctx, u) {
		return
	}
	if r.URL.Path == "/api/v1/auth/logout" && r.Method == "POST" {
		a.mu.Lock()
		delete(a.sessions, strings.TrimPrefix(r.Header.Get("Authorization"), "Bearer "))
		a.mu.Unlock()
		respond(w, 200, map[string]bool{"ok": true})
		return
	}
	if r.URL.Path == "/api/v1/workspace" && r.Method == "GET" {
		cases, err := a.engine.Cases(ctx, u)
		if err != nil {
			fail(w, err)
			return
		}
		services, err := a.engine.Services(ctx)
		if err != nil {
			fail(w, err)
			return
		}
		respond(w, 200, map[string]any{"user": u, "services": services, "cases": cases})
		return
	}
	if r.URL.Path == "/api/v1/cases" && r.Method == "POST" {
		var in CreateInput
		if err := decode(w, r, &in); err != nil {
			fail(w, err)
			return
		}
		c, err := a.engine.Create(ctx, u, r.Header.Get("Idempotency-Key"), in)
		if err != nil {
			fail(w, err)
			return
		}
		respond(w, 201, map[string]any{"case": c})
		return
	}
	if strings.HasPrefix(r.URL.Path, "/api/v1/operations/") && r.Method == "GET" {
		key := strings.TrimPrefix(r.URL.Path, "/api/v1/operations/")
		c, receipt, err := a.engine.Operation(ctx, u, key)
		if err != nil {
			fail(w, err)
			return
		}
		respond(w, 200, map[string]any{"operation": map[string]any{"status": "succeeded", "case_id": receipt.CaseID, "action": receipt.Action, "created_at": receipt.Created}, "case": c})
		return
	}
	parts := strings.Split(strings.TrimPrefix(r.URL.Path, "/api/v1/cases/"), "/")
	if strings.HasPrefix(r.URL.Path, "/api/v1/cases/") && len(parts) >= 1 {
		id := parts[0]
		if len(parts) == 1 && r.Method == "GET" {
			c, err := a.engine.Get(ctx, u, id)
			if err != nil {
				fail(w, err)
				return
			}
			respond(w, 200, map[string]any{"case": c})
			return
		}
		if len(parts) == 2 && parts[1] == "actions" && r.Method == "POST" {
			var in Action
			if err := decode(w, r, &in); err != nil {
				fail(w, err)
				return
			}
			c, err := a.engine.Act(ctx, u, id, r.Header.Get("Idempotency-Key"), in)
			if err != nil {
				fail(w, err)
				return
			}
			respond(w, 200, map[string]any{"case": c})
			return
		}
		if len(parts) == 2 && parts[1] == "attachments" && r.Method == "POST" {
			a.upload(w, r, ctx, u, id)
			return
		}
		if len(parts) == 3 && parts[1] == "attachments" && r.Method == "GET" {
			file, err := a.engine.Download(ctx, u, id, parts[2])
			if err != nil {
				fail(w, err)
				return
			}
			w.Header().Set("Content-Type", "application/octet-stream")
			w.Header().Set("Content-Disposition", mime.FormatMediaType("attachment", map[string]string{"filename": file.Name}))
			w.Header().Set("Content-Length", strconv.Itoa(file.Size))
			w.Header().Set("Content-Security-Policy", "sandbox")
			w.WriteHeader(200)
			_, _ = w.Write(file.Data)
			return
		}
	}
	if r.URL.Path == "/api/v1/admin/outbox" && r.Method == "GET" {
		if u.Role != "admin" {
			fail(w, denied())
			return
		}
		var out []Notice
		err := a.engine.Store.View(ctx, func(s *State) error { out = append([]Notice{}, s.Outbox...); return nil })
		if err != nil {
			fail(w, err)
			return
		}
		respond(w, 200, map[string]any{"notifications": out, "delivery_enabled": false})
		return
	}
	fail(w, missing())
}
func (a *API) upload(w http.ResponseWriter, r *http.Request, ctx context.Context, u User, id string) {
	r.Body = http.MaxBytesReader(w, r.Body, 9<<20)
	if err := r.ParseMultipartForm(1 << 20); err != nil {
		fail(w, invalid("上传表单无效或超过8MB"))
		return
	}
	if r.MultipartForm != nil {
		defer r.MultipartForm.RemoveAll()
	}
	f, fh, err := r.FormFile("file")
	if err != nil {
		fail(w, invalid("缺少file文件"))
		return
	}
	defer f.Close()
	if len(r.MultipartForm.File["file"]) != 1 {
		fail(w, invalid("每次只上传一个文件"))
		return
	}
	v, err := strconv.Atoi(r.FormValue("expected_version"))
	if err != nil {
		fail(w, invalid("缺少有效expected_version"))
		return
	}
	b, err := io.ReadAll(io.LimitReader(f, 8<<20+1))
	if err != nil {
		fail(w, err)
		return
	}
	name := filepath.Base(fh.Filename)
	c, err := a.engine.Upload(ctx, u, id, r.Header.Get("Idempotency-Key"), v, name, http.DetectContentType(b), b)
	if err != nil {
		fail(w, err)
		return
	}
	respond(w, 201, map[string]any{"case": c})
}
