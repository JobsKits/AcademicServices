#!/bin/sh
# 脚本自述：仅供部署入口加载；复用当前Go构建本地二维码，不联网编码地址、不启动服务。
# 使用独立本轮目录，辅助功能失败时保留原URL和健康服务。
qr_prepare() {
  QR_READY=0
  QR_OUTPUT=''
  QR_BIN="$SERVER_ROOT/.runtime/bin/deployqr"
  log "来源｜二维码编码依赖｜github.com/skip2/go-qrcode｜固定 da1b6568686e + go.sum｜缓存 $GOMODCACHE"
  if build_locked_module "$DEPLOY_ROOT/公共组件/地址二维码" "$QR_BIN.next" . 二维码工具 && mv "$QR_BIN.next" "$QR_BIN"; then
    QR_OUTPUT="$(mktemp -d "$SERVER_ROOT/.runtime/access-qr.XXXXXX")" || { log '警告：二维码目录未创建，继续显示URL。'; return 0; }
    QR_READY=1
  else
    log '警告：二维码辅助工具构建失败，继续部署并显示URL；详情见本次日志。'
  fi
}
# 同源用户端与管理端分别编码；纯文本日志不包含ANSI。
qr_display() {
  local qr_card_mode="${3:-}" qr_skipped=0
  if [ "$qr_card_mode" = access-cards ]; then qr_skipped=1; fi
  [ "${QR_READY:-0}" = 1 ] || return "$qr_skipped"
  qr_base="${1%/}"
  case "$qr_base" in https://?*) ;; *) return "$qr_skipped" ;; esac
  qr_host="${qr_base#*://}"
  qr_host="${qr_host%%/*}"
  case "$qr_host" in 127.*|localhost|localhost:*|\[::1\]|\[::1\]:*|0.0.0.0|0.0.0.0:*) return "$qr_skipped" ;; esac
  qr_width=0
  set -- --output-dir "$QR_OUTPUT" --title "$2" --entry "用户端|$qr_base/client/"
  if [ -f "${ADMIN_STATIC_DIR:-}/index.html" ]; then
    set -- "$@" --entry "管理端|$qr_base/admin/"
  fi
  if [ "$qr_card_mode" = access-cards ]; then set -- "$@" --access-cards; fi
  if [ -t 1 ] && [ "${TERM:-dumb}" != dumb ] && [ -z "${NO_COLOR+x}" ] &&
    { [ "$qr_card_mode" != access-cards ] || jobs_prompt_color_ready; }; then
    qr_width="${COLUMNS:-}"
    case "$qr_width" in ''|*[!0-9]*) qr_width="$(stty size 2>/dev/null | awk '{print $2}')" ;; esac
    case "$qr_width" in ''|*[!0-9]*) qr_width=0 ;; esac
    set -- "$@" --terminal-width "$qr_width" --ansi
  fi
  if [ -f "$QR_OUTPUT/index.html" ]; then qr_expire; fi
  if "$QR_BIN" "$@" > "$QR_OUTPUT/display.log" 2>&1; then
    cat "$QR_OUTPUT/display.log"
    sed "$(printf 's/\033\\[[0-9;]*m//g')" "$QR_OUTPUT/display.log" >> "$LOG_FILE"
  else
    qr_expire
    log '警告：二维码未生成（请核对无凭据的完整 HTTPS 地址）；原 URL 仍可复制，服务继续运行。'
    return "$qr_skipped"
  fi
}
# 仅失效本次创建的页面；已另存的图片无法撤销。
qr_expire() {
  if [ "${QR_READY:-0}" = 1 ] && [ -n "${QR_OUTPUT:-}" ]; then
    "$QR_BIN" --expire --output-dir "$QR_OUTPUT" >> "$LOG_FILE" 2>&1 || log '警告：本轮二维码页面未能标记失效，请丢弃旧码。'
  fi
  return 0
}
# 仅在调用方验证公开 HTTPS 成功后，显示服务器访问地址。
qr_server_access() {
  case "${PUBLIC_BASE_URL:-}" in https://?*) ;; *) return 0 ;; esac
  case "$PUBLIC_BASE_URL" in *[[:space:][:cntrl:]]*|*'@'*|*'?'*|*'#'*|*'\'*) return 0 ;; esac
  local qr_server_base="${PUBLIC_BASE_URL%/}"
  log_access_url '服务器 HTTPS｜用户端' "$qr_server_base/client/"
  log_admin_url '服务器 HTTPS｜管理端' "$qr_server_base/admin/"
  qr_display "$qr_server_base" '知序｜服务器 HTTPS 访问'
}
