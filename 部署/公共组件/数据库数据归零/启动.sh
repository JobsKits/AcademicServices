#!/bin/sh
# 脚本自述：显示学术服务数据库归零的目标和交互选项，复用后端的数据实现。

# 配色只发往交互终端，重定向及纯文本模式保留原文。
reset_color_supported() {
  [ -t 0 ] && [ -t "$1" ] && [ "${TERM:-dumb}" != dumb ] && [ -z "${NO_COLOR+x}" ] &&
    [ "${PLAIN_OUTPUT:-0}" != 1 ] && [ "${IS_SOURCETREE_RUNTIME:-0}" != 1 ] &&
    ! env | LC_ALL=C grep -iE '^(SOURCETREE|SOURCE_TREE)' >/dev/null
}
# 部署和反部署共用此选择，但空行含义相反。
request_reset() {
  local answer prompt back=0 result
  case "$1" in
    --ask-deploy|--ask-deploy-back) prompt='部署前数据库归零：回车跳过；输入任意内容后回车进入归零。' ;;
    --ask-undeploy|--ask-undeploy-back) prompt='反部署数据库归零：回车进入归零；输入任意内容后回车跳过。' ;;
  esac
  case "$1" in *-back) back=1 ;; esac
  if [ "$back" = 1 ]; then
    . "$(dirname -- "$0")/../配置导航.sh" || return $?
  fi
  while :; do
    if [ "$back" = 1 ]; then
      answer="$(academic_config_read "$prompt")" || return $?
    else
      reset_prompt "$prompt"
      IFS= read -r answer || return 130
    fi
    case "$1" in
      --ask-undeploy*) [ -z "$answer" ] && return 0; return 3 ;;
    esac
    [ -n "$answer" ] || return 3
    result=0
    confirm_reset_stop "$back" || result=$?
    [ "$result" = 10 ] || return "$result"
  done
}

reset_prompt() {
  if reset_color_supported 2; then printf '\033[1;31m%s\033[0m' "$1" >&2
  else printf '%s' "$1" >&2
  fi
}

confirm_reset_stop() {
  local prompt='按回车确认停机并继续；输入任意字符取消：' answer
  printf '%s\n' '将核验本项目的部署会话。如有受管后端正在运行，脚本会停止该会话，等待退出后再进入归零菜单。' \
    '会话启动的隧道及 JobsIM 随会话退出。归零仍需在菜单内另行确认。' >&2
  if [ "$(uname -s)" = Darwin ]; then
    printf '%s\n' '归零前会检查数据库。能核验归属的本机 PostgreSQL 19 若已停止，脚本会启动原实例并复核连接。' >&2
  fi
  if [ "$1" = 1 ]; then
    answer="$(academic_config_read "$prompt")" || return $?
  else
    reset_prompt "$prompt"
    IFS= read -r answer || return 130
  fi
  [ -z "$answer" ] || return 130
}

# 静态核对已部署程序包含当前的归零菜单、确认提示与本机恢复能力。
find_reset_program() {
  printf '%s\n' '正在检查当前部署的归零入口。' >&2
  ACADEMIC_RESET_COLOR=0
  if reset_color_supported 1; then ACADEMIC_RESET_COLOR=1; fi
  ACADEMIC_RECOVER_LOCAL_POSTGRES=0
  reset_recovery_marker=''
  if [ "$(uname -s)" = Darwin ]; then
    ACADEMIC_RECOVER_LOCAL_POSTGRES=1
    reset_recovery_marker='已核验本机 PostgreSQL 19，正在启动原实例。'
  fi
  export ACADEMIC_RESET_COLOR ACADEMIC_RECOVER_LOCAL_POSTGRES
  reset_binary="$backend/.runtime/bin/server"
  if [ -f "$reset_binary" ] && [ -x "$reset_binary" ] && [ ! -L "$reset_binary" ] &&
    LC_ALL=C grep -aqF '交互式归零当前部署的业务数据库 [fzf menu]' "$reset_binary" &&
    LC_ALL=C grep -aqF '归零后恢复项目默认数据。在归零菜单用 ↑/↓、回车，按 Esc 或 Ctrl+C 可取消。' "$reset_binary" &&
    LC_ALL=C grep -aqF '请输入全大写 YES 确认（区分大小写，Ctrl+C 取消）：' "$reset_binary" &&
    { [ -z "$reset_recovery_marker" ] || LC_ALL=C grep -aqF "$reset_recovery_marker" "$reset_binary"; }; then
    exec "$reset_binary" -reset-deployed-database
  fi

  case "$(uname -s)" in
    Darwin)
      reset_cache_base="$HOME/Library/Caches"
      reset_os=darwin
      ;;
    FreeBSD)
      reset_cache_base="${XDG_CACHE_HOME:-$HOME/.cache}"
      reset_os=freebsd
      ;;
    *)
      reset_cache_base="${XDG_CACHE_HOME:-$HOME/.cache}"
      reset_os=linux
      ;;
  esac
  case "$(uname -m)" in
    arm64|aarch64) reset_arch=arm64 ;;
    x86_64|amd64) reset_arch=amd64 ;;
    *) reset_arch='' ;;
  esac
  reset_cache_key="$backend"
  case "$reset_cache_key" in
    */代码/项目代码/后端/后端代码) reset_cache_key="${reset_cache_key%/项目代码/后端/后端代码}/后端/后端代码" ;;
  esac
  if command -v shasum >/dev/null 2>&1; then
    reset_cache_id="$(printf '%s' "$reset_cache_key" | shasum -a 256 | awk '{print $1}')"
  elif command -v sha256sum >/dev/null 2>&1; then
    reset_cache_id="$(printf '%s' "$reset_cache_key" | sha256sum | awk '{print $1}')"
  elif command -v sha256 >/dev/null 2>&1; then
    reset_cache_id="$(printf '%s' "$reset_cache_key" | sha256 -q)"
  else
    reset_cache_id=''
  fi
  reset_tools="$backend/.tools"
  if [ -n "$reset_cache_id" ]; then
    reset_cache="$reset_cache_base/AcademicServices/deployment/project-$reset_cache_id/.tools"
    if [ -d "$reset_cache/gomodcache" ]; then
      reset_tools="$reset_cache"
    fi
  fi
  reset_go="${GO_BIN:-}"
  if [ -z "$reset_go" ]; then
    for candidate in "$reset_tools"/go/"$reset_os-$reset_arch"/*/bin/go "$backend"/.tools/go*/bin/go; do
      if [ -x "$candidate" ]; then
        reset_go="$candidate"
        break
      fi
    done
  fi
  if [ -z "$reset_go" ]; then
    reset_go="$(command -v go 2>/dev/null)" || {
      printf '%s\n' '未找到此项目部署后的程序或 Go SDK。请先完成本项目部署。' >&2
      return 1
    }
  fi
  reset_modules="${GOMODCACHE:-}"
  if [ -z "$reset_modules" ]; then
    if [ -d "$reset_tools/gomodcache" ]; then
      reset_modules="$reset_tools/gomodcache"
    else
      reset_modules="$(GOTOOLCHAIN=local GOTELEMETRY=off "$reset_go" env GOMODCACHE)" || return $?
    fi
  fi
  build_reset_program
}

# 编译仍占用前台，单独报告等待时间。
report_reset_build_progress() {
  trap - EXIT
  trap '[ -z "${delay_pid:-}" ] || kill "$delay_pid" 2>/dev/null; exit 0' HUP TERM
  frame=0
  while kill -0 "$$" 2>/dev/null; do
    case "$frame" in 0) mark='|' ;; 1) mark='/' ;; 2) mark='-' ;; *) mark='\' ;; esac
    frame=$(((frame+1)%4))
    elapsed=$(($(date +%s) - build_started))
    width="$(stty size <&2 2>/dev/null)" || width=''
    width="${width##* }"
    case "$width" in ''|0|*[!0-9]*) width=80 ;; esac
    if [ "$width" -ge 48 ]; then line="离线编译归零程序，已用 ${elapsed}s "
    elif [ "$width" -ge 12 ]; then line="${elapsed}s "
    else line=''; fi
    printf '\r\033[2K%s%s' "$line" "$mark" >&2
    sleep 0.2 &
    delay_pid=$!
    wait "$delay_pid" 2>/dev/null || return 0
    delay_pid=''
  done
}
# 先收回进度进程，再结束或进入交互菜单。
stop_reset_build_progress() {
  [ -n "${progress_pid:-}" ] || return 0
  kill "$progress_pid" 2>/dev/null || :
  wait "$progress_pid" 2>/dev/null || :
  progress_pid=''
  printf '\r\033[2K' >&2 || :
}
# 只清理本轮创建且身份未变的私有目录。
cleanup_reset_work() {
  stop_reset_build_progress
  if [ -d "$work" ] && [ ! -L "$work" ] &&
    [ "$(ls -di -- "$work" 2>/dev/null | awk '{print $1}')" = "$work_inode" ]; then
    rm -rf -- "$work"
  fi
}
# 只复制本地下载缓存，避免临时编译在受管缓存落锁或改写摘要。
build_reset_program() (
  umask 077
  printf '%s\n' '正在准备本地依赖，随后离线编译归零程序。' >&2
  work_base="$(CDPATH= cd -- "${TMPDIR:-/tmp}" && pwd -P)" || return 1
  work="$(mktemp -d "$work_base/academic-database-reset.XXXXXXXX")" || return 1
  work_inode="$(ls -di -- "$work" | awk '{print $1}')"
  [ -n "$work_inode" ] || return 1
  progress_pid=''
  trap cleanup_reset_work EXIT
  trap 'exit 130' INT TERM HUP
  mkdir -p -- "$work/modules/cache" || return 1
  if [ -n "$reset_modules" ] && [ -d "$reset_modules/cache/download" ]; then
    cp -R -P -- "$reset_modules/cache/download" "$work/modules/cache/" || return 1
    unsafe="$(find "$work/modules/cache/download" ! -type f ! -type d -print)" || return 1
    [ -z "$unsafe" ] || {
      printf '%s\n' '归零的本地模块缓存包含链接或特殊文件，未进入归零。' >&2
      return 1
    }
    chmod -R u+rwX "$work/modules/cache/download" || return 1
  fi
  cp -- go.mod "$work/reset.mod" || return 1
  if [ -f go.sum ]; then
    cp -- go.sum "$work/reset.sum" || return 1
  fi
  printf '%s\n' '正在离线编译归零程序，请稍候。' >&2
  build_started="$(date +%s)"
  if reset_color_supported 2; then
    report_reset_build_progress &
    progress_pid=$!
  fi
  build_status=0
  GOENV=off GOFLAGS='' GOTOOLCHAIN=local GOTELEMETRY=off CGO_ENABLED=0 GOWORK=off \
    GOPROXY=off GONOPROXY=none GOSUMDB=off GOVCS='*:off' GOTMPDIR="$work" \
    GOMODCACHE="$work/modules" GOCACHE="$work/build" \
    "$reset_go" build -buildvcs=false -mod=readonly -modcacherw -modfile="$work/reset.mod" \
      -o "$work/server" ./cmd/server 2>"$work/build.log" || build_status=$?
  stop_reset_build_progress
  if [ -s "$work/build.log" ]; then cat "$work/build.log" >&2; fi
  elapsed=$(($(date +%s) - build_started))
  if [ "$build_status" -ne 0 ]; then
    printf '归零程序编译失败，耗时 %s 秒（退出码 %s）。\n' "$elapsed" "$build_status" >&2
    return "$build_status"
  fi
  if ! cmp -s go.mod "$work/reset.mod" ||
    { { [ -f go.sum ] || [ -e "$work/reset.sum" ]; } && ! cmp -s go.sum "$work/reset.sum"; }; then
    printf '%s\n' '归零临时编译的模块锁或摘要与项目不一致，未进入归零。' >&2
    return 1
  fi
  if reset_color_supported 2; then
    printf '\033[1;32m归零程序编译完成，耗时 %s 秒。\033[0m\n' "$elapsed" >&2
  else
    printf '归零程序编译完成，耗时 %s 秒。\n' "$elapsed" >&2
  fi
  "$work/server" -reset-deployed-database
)

# 从脚本自身位置找到本项目，并以调用目录解析手输的相对路径。
main() {
  if [ ! -t 0 ]; then
    printf '%s\n' '请在交互式终端运行数据库数据归零。' >&2
    return 1
  fi
  case "${1:-}" in
    --ask-deploy|--ask-deploy-back|--ask-undeploy|--ask-undeploy-back)
      [ "$#" -eq 1 ] || return 2
      request_reset "$1"
      return $?
      ;;
    --confirm-stop)
      [ "$#" -eq 1 ] || return 2
      confirm_reset_stop 0
      return $?
      ;;
    --embedded|--standalone) [ "$#" -eq 2 ] || return 2 ;;
    '') printf '%s\n' '请运行部署目录中当前操作系统的数据库数据归零入口。' >&2; return 2 ;;
    *) return 2 ;;
  esac
  ACADEMIC_RESET_PATH_BASE="$(pwd -P)" || return 1
  script_root="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd -P)" || return 1
  backend="$(CDPATH= cd -- "$script_root/../../../代码/项目代码/后端/后端代码" && pwd -P)" || return 1
  [ "$backend" = "$2" ] || {
    printf '%s\n' '归零目标与当前部署工程不一致，已停止。' >&2
    return 1
  }
  ACADEMIC_RESET_ALLOW_MISSING_DATA=0
  if [ "$1" = --embedded ]; then
    if [ ! -e "$backend/.runtime/config.env" ] && [ ! -L "$backend/.runtime/config.env" ] &&
      [ ! -e "$backend/data/state.json" ] && [ ! -L "$backend/data/state.json" ]; then
      printf '%s\n' '当前工程尚无已配置的业务数据，继续主流程。'
      return 0
    fi
    ACADEMIC_RESET_ALLOW_MISSING_DATA=1
  fi
  ACADEMIC_RESET_DESKTOP=''
  if [ "$(uname -s)" != Darwin ] && command -v xdg-user-dir >/dev/null 2>&1; then
    ACADEMIC_RESET_DESKTOP="$(xdg-user-dir DESKTOP 2>/dev/null)" || ACADEMIC_RESET_DESKTOP=''
  fi
  if [ "$ACADEMIC_RESET_DESKTOP" = "$HOME" ]; then
    ACADEMIC_RESET_DESKTOP=''
  fi
  export ACADEMIC_RESET_PATH_BASE ACADEMIC_RESET_DESKTOP ACADEMIC_RESET_ALLOW_MISSING_DATA
  cd -- "$backend" || return 1
  find_reset_program
}

main "$@"
