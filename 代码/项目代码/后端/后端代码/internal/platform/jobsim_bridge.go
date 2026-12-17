// Created by Jobs on 2026年11月27日，星期五.
package platform

import (
	"bytes"
	"context"
	"crypto/sha256"
	"crypto/tls"
	"crypto/x509"
	"encoding/hex"
	"encoding/json"
	"errors"
	"io"
	"mime"
	"net/http"
	"net/url"
	"os"
	"strings"
	"time"
)

const jobsIMUploadLimit = 12 << 20
const jobsIMWidgetLimit = 512 << 10

type JobsIMBridge struct {
	baseURL      string
	token        string
	client       *http.Client
	widgetSource []byte
}

type jobsIMChatInput struct {
	TeacherID      string `json:"teacher_id,omitempty"`
	CallID         string `json:"call_id,omitempty"`
	SDP            string `json:"sdp,omitempty"`
	Action         string `json:"action"`
	OrderID        string `json:"order_id,omitempty"`
	ConversationID string `json:"conversation_id,omitempty"`
	MessageID      string `json:"message_id,omitempty"`
	ClientID       string `json:"client_id,omitempty"`
	Text           string `json:"text,omitempty"`
	ContentType    string `json:"content_type,omitempty"`
	Data           string `json:"data_base64,omitempty"`
	Filename       string `json:"filename,omitempty"`
}

type jobsIMChatMessage struct {
	ID         string `json:"id"`
	Own        bool   `json:"own"`
	SenderName string `json:"senderName"`
	Text       string `json:"text,omitempty"`
	Image      bool   `json:"image,omitempty"`
	CreatedAt  string `json:"createdAt,omitempty"`
}

type jobsIMChatRequest struct {
	jobsIMChatInput
	Username     string `json:"username,omitempty"`
	Password     string `json:"password,omitempty"`
	AssignedPair bool   `json:"assigned_pair,omitempty"`
	VoiceScope   string `json:"voice_scope,omitempty"`
	VoiceSeconds int    `json:"voice_seconds,omitempty"`
	ActorID      string `json:"actor_id"`
	PeerID       string `json:"peer_id"`
}

func validateJobsIMConfig(environment, baseURL, token string) error {
	if baseURL == "" && token == "" {
		return nil
	}
	parsed, err := url.Parse(baseURL)
	if err != nil || parsed.Hostname() == "" || parsed.User != nil || parsed.ForceQuery ||
		parsed.RawQuery != "" || strings.Contains(baseURL, "#") || (parsed.Path != "" && parsed.Path != "/") {
		return errors.New("JOBS_IM_BASE_URL must be an origin")
	}
	if parsed.Scheme != "https" {
		return errors.New("JOBS_IM_BASE_URL requires HTTPS")
	}
	if environment == "debug" && !isLoopbackHost(parsed.Hostname()) {
		return errors.New("debug JobsIM must use its separately started loopback service")
	}
	if len(token) < 32 || strings.ContainsAny(token, " \t\r\n\x00") {
		return errors.New("JOBS_IM_HOST_CHAT_TOKEN requires at least 32 non-whitespace characters")
	}
	return nil
}

func loadJobsIMDebugRoots(environment, baseURL, path string) (*x509.CertPool, error) {
	if environment != "debug" || !strings.HasPrefix(baseURL, "https://") {
		return nil, errors.New("JOBS_IM_CA_FILE is only supported for the debug JobsIM HTTPS service")
	}
	file, err := os.Open(path)
	if err != nil {
		return nil, errors.New("unable to open JobsIM debug CA")
	}
	defer file.Close()
	const limit = 1 << 20
	pem, err := io.ReadAll(io.LimitReader(file, limit+1))
	roots := x509.NewCertPool()
	if err != nil || len(pem) > limit || !roots.AppendCertsFromPEM(pem) {
		return nil, errors.New("invalid JobsIM debug CA")
	}
	return roots, nil
}

func loadJobsIMWidget(path, expectedHash string) ([]byte, error) {
	info, err := os.Lstat(path)
	if err != nil || !info.Mode().IsRegular() || info.Size() == 0 || info.Size() > jobsIMWidgetLimit {
		return nil, errors.New("invalid local JobsIMKits browser asset")
	}
	file, err := os.Open(path)
	if err != nil {
		return nil, errors.New("unable to open local JobsIMKits browser asset")
	}
	defer file.Close()
	payload, err := io.ReadAll(io.LimitReader(file, jobsIMWidgetLimit+1))
	if err != nil || len(payload) == 0 || len(payload) > jobsIMWidgetLimit {
		return nil, errors.New("invalid local JobsIMKits browser asset")
	}
	hash := sha256.Sum256(payload)
	if hex.EncodeToString(hash[:]) != expectedHash {
		return nil, errors.New("local JobsIMKits browser asset did not match its selected SHA-256")
	}
	return payload, nil
}

func newJobsIMBridge(baseURL, token string) *JobsIMBridge {
	return &JobsIMBridge{
		baseURL: strings.TrimSuffix(baseURL, "/"),
		token:   token,
		client: &http.Client{
			Timeout: 12 * time.Second,
			CheckRedirect: func(*http.Request, []*http.Request) error {
				return http.ErrUseLastResponse
			},
		},
	}
}

func (bridge *JobsIMBridge) trustDebugCA(roots *x509.CertPool) {
	transport := http.DefaultTransport.(*http.Transport).Clone()
	transport.Proxy = nil
	transport.TLSClientConfig = &tls.Config{MinVersion: tls.VersionTLS12, RootCAs: roots}
	bridge.client.Transport = transport
}

func (bridge *JobsIMBridge) request(ctx context.Context, request jobsIMChatRequest) (*http.Response, error) {
	if bridge == nil {
		return nil, jobsIMUnavailable()
	}
	body, err := json.Marshal(request)
	if err != nil {
		return nil, jobsIMUnavailable()
	}
	outbound, err := http.NewRequestWithContext(ctx, http.MethodPost, bridge.baseURL+"/api/host-chat", bytes.NewReader(body))
	if err != nil {
		return nil, jobsIMUnavailable()
	}
	outbound.Header.Set("Content-Type", "application/json")
	outbound.Header.Set("Authorization", "Bearer "+bridge.token)
	response, err := bridge.client.Do(outbound)
	if err != nil {
		return nil, jobsIMUnavailable()
	}
	return response, nil
}

func (bridge *JobsIMBridge) verifyImage(ctx context.Context, actorID, peerID, conversationID, messageID string) error {
	response, err := bridge.request(ctx, jobsIMChatRequest{
		jobsIMChatInput: jobsIMChatInput{Action: "verify", ConversationID: conversationID, MessageID: messageID},
		ActorID:         actorID,
		PeerID:          peerID,
	})
	if err != nil {
		return err
	}
	defer response.Body.Close()
	switch response.StatusCode {
	case http.StatusNoContent:
		return nil
	case http.StatusNotFound, http.StatusBadRequest, http.StatusForbidden, http.StatusUnprocessableEntity:
		return invalid("无法核对订单对话中由付款人发送的图片")
	default:
		return jobsIMUnavailable()
	}
}

func (bridge *JobsIMBridge) widget(ctx context.Context, w http.ResponseWriter) error {
	if bridge == nil {
		return jobsIMUnavailable()
	}
	if len(bridge.widgetSource) > 0 {
		writeJobsIMWidget(w, bridge.widgetSource)
		return nil
	}
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, bridge.baseURL+"/JobsIMHostChat.js", nil)
	if err != nil {
		return jobsIMUnavailable()
	}
	response, err := bridge.client.Do(req)
	if err != nil {
		return jobsIMUnavailable()
	}
	defer response.Body.Close()
	contentType, _, _ := mime.ParseMediaType(response.Header.Get("Content-Type"))
	if response.StatusCode != http.StatusOK || (contentType != "application/javascript" && contentType != "text/javascript" && contentType != "application/ecmascript") {
		return jobsIMUnavailable()
	}
	payload, err := io.ReadAll(io.LimitReader(response.Body, jobsIMWidgetLimit+1))
	if err != nil || len(payload) == 0 || len(payload) > jobsIMWidgetLimit {
		return jobsIMUnavailable()
	}
	writeJobsIMWidget(w, payload)
	return nil
}

func writeJobsIMWidget(w http.ResponseWriter, payload []byte) {
	w.Header().Set("Cache-Control", "no-store")
	w.Header().Set("Content-Type", "text/javascript; charset=utf-8")
	w.Header().Set("X-Content-Type-Options", "nosniff")
	_, _ = w.Write(payload)
}

type shopChatParticipants struct {
	PeerID       string
	CustomerName string
	TeacherName  string
	VoiceScope   string
	VoiceSeconds int
}

func (e *Engine) jobsIMPeer(ctx context.Context, user User, input jobsIMChatInput) (shopChatParticipants, error) {
	orderID := input.OrderID
	if input.TeacherID != "" {
		return e.teacherPeer(ctx, user, input)
	}
	if orderID == "" {
		if user.Role == "admin" && input.Action != "open" {
			return e.shopInboxPeer(ctx, user, input.ConversationID)
		}
		if user.Role != "customer" || user.ID == "" {
			return shopChatParticipants{}, denied()
		}
		return shopChatParticipants{PeerID: e.shopDefaultCoordinator(), CustomerName: shopChatCustomerName(user)}, nil
	}
	var participants shopChatParticipants
	err := e.Store.View(ctx, func(state *State) error {
		order := state.ShopOrders[orderID]
		if order == nil || !e.shopCanSee(user, order) {
			return missing()
		}
		coordinator := e.shopOrderCoordinator(order)
		if coordinator == "" {
			coordinator = e.shopDefaultCoordinator()
		}
		switch shopParticipantRole(user, order, coordinator) {
		case "payer":
			participants = shopChatParticipants{PeerID: coordinator, CustomerName: shopChatCustomerName(user)}
		case "coordinator":
			participants = shopChatParticipants{PeerID: order.OwnerID, CustomerName: shopChatCustomerNameByID(state, order.OwnerID)}
		default:
			return denied()
		}
		return nil
	})
	return participants, err
}

func (a *API) jobsIMChat(w http.ResponseWriter, r *http.Request, ctx context.Context, user User) error {
	var input jobsIMChatInput
	if err := decodeLimit(w, r, &input, jobsIMUploadLimit); err != nil {
		return err
	}
	switch input.Action {
	case "inbox":
		rows, err := a.engine.shopInbox(ctx, user)
		if err != nil {
			return err
		}
		respond(w, http.StatusOK, map[string]any{"conversations": rows})
		return nil
	case "open":
	case "messages", "send_text", "send_image", "image", "voice_poll", "voice_offer", "voice_accept", "voice_answer", "voice_end":
		if !validShopIMID(input.ConversationID) {
			return invalid("请先打开对话")
		}
	default:
		return invalid("未知会话操作")
	}
	participants, err := a.engine.jobsIMPeer(ctx, user, input)
	if err != nil {
		return err
	}
	peerID := participants.PeerID
	voice := strings.HasPrefix(input.Action, "voice_")
	if voice && participants.VoiceSeconds <= 0 {
		return denied()
	}
	teacherID := input.TeacherID
	pair := teacherID != "" && input.OrderID != ""
	if a.engine.JobsIM == nil {
		return jobsIMUnavailable()
	}
	if input.Action == "send_image" && !pair {
		messageID, err := a.engine.reserveShopImageSend(ctx, user, peerID, input)
		if err != nil {
			return err
		}
		if messageID != "" {
			respond(w, http.StatusOK, map[string]string{"id": messageID})
			return nil
		}
	}
	orderID := input.OrderID
	input.OrderID, input.TeacherID = "", ""
	outbound := jobsIMChatRequest{jobsIMChatInput: input, ActorID: user.ID, PeerID: peerID, AssignedPair: pair && input.Action == "open"}
	if voice {
		outbound.VoiceScope, outbound.VoiceSeconds = participants.VoiceScope, participants.VoiceSeconds
	}
	response, err := a.engine.JobsIM.request(ctx, outbound)
	if err != nil {
		return err
	}
	defer response.Body.Close()
	if response.StatusCode < 200 || response.StatusCode >= 300 {
		switch response.StatusCode {
		case http.StatusNotFound, http.StatusForbidden:
			return &Problem{http.StatusNotFound, "jobsim_chat_missing", "会话不存在或尚未开通，请联系协调人员"}
		case http.StatusBadRequest, http.StatusConflict, http.StatusUnprocessableEntity:
			return invalid("JobsIM 无法处理这次会话操作，请核对图片、消息或会话")
		case http.StatusRequestEntityTooLarge:
			return &Problem{http.StatusRequestEntityTooLarge, "jobsim_image_limit", "图片超过会话服务上传体积限制"}
		default:
			return jobsIMUnavailable()
		}
	}
	if input.Action == "image" {
		return writeJobsIMImage(w, response.Body)
	}
	const jsonLimit = 1 << 20
	body, err := io.ReadAll(io.LimitReader(response.Body, jsonLimit+1))
	if err != nil || len(body) > jsonLimit {
		return jobsIMUnavailable()
	}
	if voice {
		if !json.Valid(body) {
			return jobsIMUnavailable()
		}
		respond(w, http.StatusOK, json.RawMessage(body))
		return nil
	}
	if input.Action == "messages" {
		var list struct {
			Items []jobsIMChatMessage `json:"items"`
		}
		if json.Unmarshal(body, &list) != nil {
			return jobsIMUnavailable()
		}
		if list.Items == nil {
			list.Items = []jobsIMChatMessage{}
		}
		// 宿主的专用账号仅用于路由，展示名始终取自已授权的商城参与者。
		for i, message := range list.Items {
			if pair && message.Own == (user.ID == teacherID) {
				list.Items[i].SenderName = participants.TeacherName
			} else if pair || message.Own == (user.Role == "customer") {
				list.Items[i].SenderName = participants.CustomerName
			} else {
				list.Items[i].SenderName = "客服"
			}
		}
		respond(w, http.StatusOK, map[string]any{"messages": list.Items})
		return nil
	}
	field := "id"
	if input.Action == "open" {
		field = "conversation_id"
	}
	var result map[string]string
	if json.Unmarshal(body, &result) != nil || !validShopIMID(result[field]) {
		return jobsIMUnavailable()
	}
	if pair {
		// 师生会话不能进入客服收件箱或成为支付凭证。
		respond(w, http.StatusOK, map[string]string{field: result[field]})
		return nil
	}
	if input.Action == "send_image" {
		if err := a.engine.finishShopImageSend(ctx, user, input.ClientID, result[field]); err != nil {
			return err
		}
	} else {
		conversationID, messageID := input.ConversationID, result[field]
		if input.Action == "open" {
			conversationID, messageID = result[field], ""
		}
		if err := a.engine.Store.Update(ctx, func(state *State) error {
			return a.engine.rememberShopChat(state, user, peerID, orderID, conversationID, messageID)
		}); err != nil {
			return err
		}
	}
	respond(w, http.StatusOK, map[string]string{field: result[field]})
	return nil
}

func writeJobsIMImage(w http.ResponseWriter, body io.Reader) error {
	const imageLimit = 10 << 20
	image, err := io.ReadAll(io.LimitReader(body, imageLimit+1))
	if err != nil || len(image) == 0 || len(image) > imageLimit {
		return jobsIMUnavailable()
	}
	contentType := http.DetectContentType(image)
	switch contentType {
	case "image/jpeg", "image/png", "image/gif", "image/webp":
	default:
		return jobsIMUnavailable()
	}
	w.Header().Set("Content-Type", contentType)
	w.Header().Set("X-Content-Type-Options", "nosniff")
	w.Header().Set("Cache-Control", "no-store")
	_, _ = w.Write(image)
	return nil
}
