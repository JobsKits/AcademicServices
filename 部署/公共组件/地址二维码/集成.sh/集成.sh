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
# 两端共用一次离线编码。仅保存页面链接和按入口编号标记的像素行。
qr_generate() {
  [ "${QR_READY:-0}" = 1 ] || return 1
  local qr_base="${1%/}" qr_host qr_width=0 qr_page
  case "$qr_base" in https://?*) ;; *) return 1 ;; esac
  qr_host="${qr_base#*://}"
  qr_host="${qr_host%%/*}"
  case "$qr_host" in 127.*|localhost|localhost:*|\[::1\]|\[::1\]:*|0.0.0.0|0.0.0.0:*) return 1 ;; esac
  local lan="${3:-}"
  set -- --output-dir "$QR_OUTPUT" --title "$2" --terminal-parts --entry "用户端|$qr_base/client/"
  if [ -f "${ADMIN_STATIC_DIR:-}/index.html" ]; then
    set -- "$@" --entry "管理端|$qr_base/admin/"
  fi
  if [ -n "$lan" ]; then set -- "$@" --lan-browser; fi
  if [ -t 1 ] && jobs_prompt_color_ready; then
    qr_width="${COLUMNS:-}"
    case "$qr_width" in ''|*[!0-9]*) qr_width="$(stty size 2>/dev/null | awk '{print $2}')" ;; esac
    case "$qr_width" in ''|*[!0-9]*) qr_width=0 ;; esac
    set -- "$@" --terminal-width "$qr_width" --ansi
  fi
  if [ -f "$QR_OUTPUT/index.html" ]; then qr_expire; fi
  if (clear_deployment_browser_environment; exec "$QR_BIN" "$@") > "$QR_OUTPUT/display.log" 2>&1 &&
     IFS= read -r qr_page < "$QR_OUTPUT/display.log"; then
    case "$qr_page" in file:///*) return 0 ;; esac
  fi
  qr_expire
  log '警告：二维码未生成，仍可使用各端的访问地址。'
  return 1
}
# 像素只进入终端。纯文本和窄窗口也有本组可直接定位的扫码链接。
qr_print_entry() {
  local qr_page hint='浏览器打开'
  IFS= read -r qr_page < "$QR_OUTPUT/display.log" || return 1
  if [ "${TARGET_OS:-}" = darwin ]; then hint='⌘+双击打开'; fi
  log "手机扫码｜$2"
  LC_ALL=C awk -F '\t' -v entry="$1" 'NR > 1 && $1 == entry { print $2 }' "$QR_OUTPUT/display.log"
  log "本地二维码页面（$hint）"
  log "$qr_page#entry-$1"
}
# 仅失效本次创建的页面；已另存的图片无法撤销。
qr_expire() {
  if [ "${QR_READY:-0}" = 1 ] && [ -n "${QR_OUTPUT:-}" ]; then
    (clear_deployment_browser_environment; exec "$QR_BIN" --expire --output-dir "$QR_OUTPUT") >> "$LOG_FILE" 2>&1 || log '警告：本轮二维码页面未能标记失效，请丢弃旧码。'
  fi
  return 0
}
