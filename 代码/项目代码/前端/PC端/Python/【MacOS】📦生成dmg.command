#!/bin/zsh
# 脚本自述：准备知序工程私有运行环境并执行build；构建会清理本应用Dist旧包。
# 仅写工程内目录，不改全局PATH；先自述回车，Ctrl+C或非空输入取消。
# >>> Jobs terminal style protection v1 >>>
# 临时保护当前终端配色，业务进程自行管理原有退出清理。
jobs_terminal_style_run() {
    # 无法可靠保存原色时，沿用脚本已有的纯文本约定。
    jobs_terminal_style_plain() {
        PLAIN_OUTPUT=1
        NO_COLOR=1
        FORCE_COLOR=0
        CLICOLOR=0
        ANSI_COLORS_DISABLED=1
        npm_config_color=false
        export PLAIN_OUTPUT NO_COLOR FORCE_COLOR CLICOLOR ANSI_COLORS_DISABLED npm_config_color
        if "$@"; then
            jobs_style_exit_status=0
        else
            jobs_style_exit_status=$?
        fi
        exit "$jobs_style_exit_status"
    }
    if [ ! -t 0 ] || [ ! -t 1 ] || [ -z "${TERM:-}" ] ||
       [ "${TERM:-}" = dumb ] || [ "${NO_COLOR+x}" = x ] ||
       [ "${PLAIN_OUTPUT:-0}" = 1 ] || [ "${IS_SOURCETREE_RUNTIME:-0}" = 1 ] ||
       env | LC_ALL=C grep -qiE '^(SOURCETREE|SOURCE_TREE)'; then
        if "$@"; then
            jobs_style_exit_status=0
        else
            jobs_style_exit_status=$?
        fi
        exit "$jobs_style_exit_status"
    fi
    if [ -n "${TMUX:-}${STY:-}" ]; then
        jobs_terminal_style_plain "$@"
    fi
    jobs_style_tty=$(tty 2>/dev/null) || jobs_terminal_style_plain "$@"
    if ! ps -o pgid= -o tpgid= -p "$$" 2>/dev/null |
         LC_ALL=C awk 'NF == 2 && $1 == $2 && $1 > 0 { foreground = 1 } END { exit !foreground }'; then
        jobs_terminal_style_plain "$@"
    fi
    case ${JOBS_TERMINAL_STYLE_OWNER:-} in
        ''|*[!0-9]*) ;;
        *)
            if [ "${JOBS_TERMINAL_STYLE_TTY:-}" = "$jobs_style_tty" ] &&
               kill -0 "$JOBS_TERMINAL_STYLE_OWNER" 2>/dev/null; then
                if "$@"; then
                    jobs_style_exit_status=0
                else
                    jobs_style_exit_status=$?
                fi
                exit "$jobs_style_exit_status"
            fi
            ;;
    esac
    jobs_style_stty=$(stty -g 2>/dev/null < /dev/tty) || jobs_terminal_style_plain "$@"
    jobs_style_saved=''
    jobs_style_saved_rows=''
    jobs_style_applied_rows=''
    jobs_style_changed=0
    jobs_style_applied_complete=0
    jobs_style_query_active=0
    jobs_style_recovery=''
    jobs_style_exit_status=0
    jobs_style_esc=$(printf '\033')
    jobs_style_bel=$(printf '\007')
    # 只接受本次请求对应的 RGB 响应；非协议输入使本次探测失败。
    jobs_terminal_style_query() {
        jobs_style_query_key=$1
        printf '\033]%s;?\007' "$jobs_style_query_key" > /dev/tty || return 1
        jobs_style_reply=''
        for jobs_style_attempt in 1 2 3; do
            jobs_style_piece=$(dd bs=256 count=1 2>/dev/null < /dev/tty)
            jobs_style_reply=$jobs_style_reply$jobs_style_piece
            case $jobs_style_reply in
                *"$jobs_style_bel"|*"$jobs_style_esc\\") break ;;
                '') ;;
                "$jobs_style_esc"*) ;;
                *) break ;;
            esac
        done
        case $jobs_style_reply in
            "$jobs_style_esc]$jobs_style_query_key;rgb:"*"$jobs_style_bel")
                jobs_style_rgb=${jobs_style_reply#"$jobs_style_esc]$jobs_style_query_key;rgb:"}
                jobs_style_rgb=${jobs_style_rgb%"$jobs_style_bel"}
                ;;
            "$jobs_style_esc]$jobs_style_query_key;rgb:"*"$jobs_style_esc\\")
                jobs_style_rgb=${jobs_style_reply#"$jobs_style_esc]$jobs_style_query_key;rgb:"}
                jobs_style_rgb=${jobs_style_rgb%"$jobs_style_esc\\"}
                ;;
            *) return 1 ;;
        esac
        jobs_style_normalized=$(printf '%s\n' "$jobs_style_rgb" | LC_ALL=C awk -F/ '
            NF != 3 { exit 1 }
            {
                for (i = 1; i <= 3; i++) {
                    h = tolower($i)
                    if (length(h) < 1 || length(h) > 4 || h ~ /[^0-9a-f]/) exit 1
                    n = 0
                    for (j = 1; j <= length(h); j++) n = n * 16 + index("0123456789abcdef", substr(h, j, 1)) - 1
                    value[i] = int(n * 65535 / (16 ^ length(h) - 1) + 0.5)
                }
                printf "%d/%d/%d", value[1], value[2], value[3]
            }
        ') || return 1
        [ -n "$jobs_style_normalized" ]
    }
    # 查询可用不代表终端允许改色，按目标值核对实际生效结果。
    jobs_terminal_style_accepts_target() {
        jobs_style_requested_hex=''
        case $1 in
            10|12) jobs_style_requested_hex=ffffff ;;
            11) jobs_style_requested_hex=000000 ;;
            '4;'*)
                jobs_style_requested_index=0
                for jobs_style_requested_color in 000000 ff5f56 5fd787 ffd75f 5fafff d787ff 5fd7ff eeeeee 9e9e9e ff8787 87ffaf ffff87 87bfff ffafff afffff ffffff; do
                    if [ "4;$jobs_style_requested_index" = "$1" ]; then
                        jobs_style_requested_hex=$jobs_style_requested_color
                        break
                    fi
                    jobs_style_requested_index=$((jobs_style_requested_index + 1))
                done
                ;;
        esac
        [ -n "$jobs_style_requested_hex" ] || return 1
        printf '%s|%s\n' "$jobs_style_normalized" "$jobs_style_requested_hex" | LC_ALL=C awk -F'|' '
            function hexbyte(h) {
                return (index("0123456789abcdef", substr(h, 1, 1)) - 1) * 16 + index("0123456789abcdef", substr(h, 2, 1)) - 1
            }
            {
                if (split($1, actual, "/") != 3 || length($2) != 6) exit 1
                for (i = 1; i <= 3; i++) {
                    difference = actual[i] - hexbyte(substr($2, i * 2 - 1, 2)) * 257
                    if (difference < -255 || difference > 255) exit 1
                }
            }
        '
    }
    # 检测到后续改色时只恢复仍由本次保护持有的项，保留独立恢复入口。
    jobs_terminal_style_cleanup() {
        jobs_style_result=$1
        trap '' HUP INT TERM
        if [ "$jobs_style_query_active" = 1 ]; then
            stty "$jobs_style_stty" 2>/dev/null < /dev/tty || :
            jobs_style_query_active=0
        fi
        if [ "$jobs_style_changed" = 1 ]; then
            jobs_style_cleanup_ok=0
            jobs_style_conflicts=''
            jobs_style_restore_safe=''
            if [ "$jobs_style_applied_complete" = 1 ]; then
                jobs_style_stty=$(stty -g 2>/dev/null < /dev/tty) || jobs_style_stty=''
                if [ -n "$jobs_style_stty" ] && stty -echo -icanon min 0 time 1 2>/dev/null < /dev/tty; then
                    jobs_style_query_active=1
                    jobs_style_cleanup_ok=1
                    while IFS='|' read -r jobs_style_key jobs_style_expected jobs_style_original; do
                        [ -n "$jobs_style_key" ] || continue
                        if ! jobs_terminal_style_query "$jobs_style_key"; then
                            jobs_style_cleanup_ok=0
                            break
                        fi
                        if [ "$jobs_style_normalized" = "$jobs_style_expected" ]; then
                            jobs_style_restore_safe=$jobs_style_restore_safe$jobs_style_original
                        else
                            jobs_style_conflicts="$jobs_style_conflicts $jobs_style_key"
                        fi
                    done <<JOBS_STYLE_APPLIED
$jobs_style_applied_rows
JOBS_STYLE_APPLIED
                    stty "$jobs_style_stty" 2>/dev/null < /dev/tty || jobs_style_cleanup_ok=0
                    jobs_style_query_active=0
                fi
            fi
            if [ "$jobs_style_cleanup_ok" = 1 ] && printf '%s\033[0m' "$jobs_style_restore_safe" > /dev/tty; then
                if [ -z "$jobs_style_conflicts" ]; then
                    rm -f "$jobs_style_recovery"
                    rmdir "${jobs_style_recovery%/*}" 2>/dev/null || :
                else
                    printf '检测到运行期间的配色变更，已保留这些项：%s\n' "$jobs_style_conflicts" >&2
                    printf '确认要覆盖后续改色时才使用恢复入口：sh "%s"\n' "$jobs_style_recovery" >&2
                    [ "$jobs_style_result" -ne 0 ] || jobs_style_result=1
                fi
            else
                printf '终端配色未能安全自动恢复；确认覆盖当前配色后可运行：sh "%s"\n' "$jobs_style_recovery" >&2
                [ "$jobs_style_result" -ne 0 ] || jobs_style_result=1
            fi
        fi
        if [ "${2:-}" = continue ]; then
            jobs_style_cleanup_status=$jobs_style_result
            return 0
        fi
        exit "$jobs_style_result"
    }
    trap 'jobs_terminal_style_cleanup "$jobs_style_exit_status"' 0
    trap 'jobs_style_exit_status=129; exit 129' HUP
    trap 'jobs_style_exit_status=130; exit 130' INT
    trap 'jobs_style_exit_status=143; exit 143' TERM
    if ! stty -echo -icanon min 0 time 1 2>/dev/null < /dev/tty; then
        jobs_terminal_style_plain "$@"
    fi
    jobs_style_query_active=1
    jobs_style_probe_ok=1
    for jobs_style_key in 10 11 12 '4;0' '4;1' '4;2' '4;3' '4;4' '4;5' '4;6' '4;7' '4;8' '4;9' '4;10' '4;11' '4;12' '4;13' '4;14' '4;15'; do
        if ! jobs_terminal_style_query "$jobs_style_key"; then
            jobs_style_probe_ok=0
            break
        fi
        jobs_style_saved=$jobs_style_saved$jobs_style_reply
        jobs_style_saved_rows="$jobs_style_saved_rows$jobs_style_key|$jobs_style_reply
"
    done
    stty "$jobs_style_stty" 2>/dev/null < /dev/tty || { jobs_style_exit_status=1; exit 1; }
    jobs_style_query_active=0
    if [ "$jobs_style_probe_ok" != 1 ]; then
        printf '%s\n' '终端不支持完整配色保存，或启动时收到其它输入；保留原配色并使用纯文本。' >&2
        jobs_terminal_style_plain "$@"
    fi
    jobs_style_recovery_dir=$(umask 077; mktemp -d "${TMPDIR:-/tmp}/jobs-terminal-style.XXXXXX") || jobs_terminal_style_plain "$@"
    jobs_style_recovery=$jobs_style_recovery_dir/restore.sh
    if ! (umask 077; {
        printf '#!/bin/sh\n'
        printf '[ -t 0 ] && [ "$(tty)" = '\''%s'\'' ] || { printf '\''请在原终端运行恢复入口。\\n'\'' >&2; exit 1; }\n' "$jobs_style_tty"
        printf 'printf '\''本操作会覆盖此终端当前配色。确认恢复脚本启动前的配色，请输入全大写 YES（区分大小写）：'\'' >&2\n'
        printf 'IFS= read -r jobs_restore_choice\n[ "$jobs_restore_choice" = YES ] || exit 1\n'
        printf 'printf '\''%%s\\033[0m'\'' '\''%s'\'' > /dev/tty\n' "$jobs_style_saved"
    } > "$jobs_style_recovery"); then
        printf '%s\n' '无法保存终端配色恢复入口；保留原配色并使用纯文本。' >&2
        jobs_terminal_style_plain "$@"
    fi
    printf '正在准备本次终端临时配色；强退后恢复入口：sh "%s"\n' "$jobs_style_recovery" >&2
    jobs_style_changed=1
    printf '\033]10;#ffffff\007\033]11;#000000\007\033]12;#ffffff\007' > /dev/tty
    jobs_style_index=0
    for jobs_style_color in 000000 ff5f56 5fd787 ffd75f 5fafff d787ff 5fd7ff eeeeee 9e9e9e ff8787 87ffaf ffff87 87bfff ffafff afffff ffffff; do
        printf '\033]4;%s;#%s\007' "$jobs_style_index" "$jobs_style_color" > /dev/tty
        jobs_style_index=$((jobs_style_index + 1))
    done
    printf '\033[0m' > /dev/tty
    jobs_style_stty=$(stty -g 2>/dev/null < /dev/tty) || { jobs_style_exit_status=1; exit 1; }
    stty -echo -icanon min 0 time 1 2>/dev/null < /dev/tty || { jobs_style_exit_status=1; exit 1; }
    jobs_style_query_active=1
    jobs_style_probe_ok=1
    jobs_style_targets_ok=1
    while IFS='|' read -r jobs_style_key jobs_style_original; do
        [ -n "$jobs_style_key" ] || continue
        if ! jobs_terminal_style_query "$jobs_style_key"; then
            jobs_style_probe_ok=0
            break
        fi
        jobs_style_applied_rows="$jobs_style_applied_rows$jobs_style_key|$jobs_style_normalized|$jobs_style_original
"
        if ! jobs_terminal_style_accepts_target "$jobs_style_key"; then
            jobs_style_targets_ok=0
        fi
    done <<JOBS_STYLE_ORIGINAL
$jobs_style_saved_rows
JOBS_STYLE_ORIGINAL
    stty "$jobs_style_stty" 2>/dev/null < /dev/tty || { jobs_style_exit_status=1; exit 1; }
    jobs_style_query_active=0
    if [ "$jobs_style_probe_ok" != 1 ]; then
        printf '%s\n' '无法核实本次临时配色，已停止启动业务。' >&2
        jobs_style_exit_status=1
        exit 1
    fi
    jobs_style_applied_complete=1
    if [ "$jobs_style_targets_ok" != 1 ]; then
        jobs_terminal_style_cleanup 0 continue
        jobs_style_changed=0
        if [ "$jobs_style_cleanup_status" != 0 ]; then
            jobs_style_exit_status=1
            exit 1
        fi
        trap 'jobs_style_exit_status=129; exit 129' HUP
        trap 'jobs_style_exit_status=130; exit 130' INT
        trap 'jobs_style_exit_status=143; exit 143' TERM
        printf '%s\n' '终端未接受本次配色，已恢复原配色并使用纯文本。' >&2
        jobs_terminal_style_plain "$@"
    fi
    printf '%s\n' '本次终端已临时使用黑底白字。' >&2
    JOBS_TERMINAL_STYLE_TTY=$jobs_style_tty
    JOBS_TERMINAL_STYLE_OWNER=$$
    export JOBS_TERMINAL_STYLE_TTY JOBS_TERMINAL_STYLE_OWNER
    if "$@"; then
        jobs_style_exit_status=0
    else
        jobs_style_exit_status=$?
    fi
    exit "$jobs_style_exit_status"
}
# 仅监督直接执行的入口；被 source 时不切换配色、不重新执行业务。
jobs_terminal_style_bootstrap() {
    jobs_style_bootstrap_script=$1
    shift
    if [ -n "${ZSH_VERSION:-}" ]; then
        case ${ZSH_EVAL_CONTEXT:-} in
            *:file|*:file:*) return 0 ;;
        esac
    elif [ -n "${BASH_VERSION:-}" ] && [ "${BASH_SOURCE:-$jobs_style_bootstrap_script}" != "$jobs_style_bootstrap_script" ]; then
        return 0
    fi
    if [ "${JOBS_TERMINAL_STYLE_REEXEC:-}" = "$jobs_style_bootstrap_script" ]; then
        unset JOBS_TERMINAL_STYLE_REEXEC
        return 0
    fi
    if [ ! -t 0 ] || [ ! -t 1 ] || [ -z "${TERM:-}" ] ||
       [ "${TERM:-}" = dumb ] || [ "${NO_COLOR+x}" = x ] ||
       [ "${PLAIN_OUTPUT:-0}" = 1 ] || [ "${IS_SOURCETREE_RUNTIME:-0}" = 1 ] ||
       [ -n "${TMUX:-}${STY:-}" ] ||
       env | LC_ALL=C grep -qiE '^(SOURCETREE|SOURCE_TREE)'; then
        return 0
    fi
    case ${JOBS_TERMINAL_STYLE_OWNER:-} in
        ''|*[!0-9]*) ;;
        *)
            if kill -0 "$JOBS_TERMINAL_STYLE_OWNER" 2>/dev/null &&
               [ "${JOBS_TERMINAL_STYLE_TTY:-}" = "$(tty 2>/dev/null)" ]; then
                return 0
            fi
            ;;
    esac
    JOBS_TERMINAL_STYLE_REEXEC=$jobs_style_bootstrap_script
    export JOBS_TERMINAL_STYLE_REEXEC
    jobs_terminal_style_run /bin/zsh "$jobs_style_bootstrap_script" "$@"
    jobs_style_bootstrap_result=$?
    exit "$jobs_style_bootstrap_result"
}
jobs_terminal_style_bootstrap "$0" "$@"
# <<< Jobs terminal style protection v1 <<<

# JOBS_INPUT_CHOICE_STYLE_BEGIN
# 只负责显示，不读取答案或改变业务模式。
jobs_prompt_color_ready() {
  [ -z "${NO_COLOR+x}" ] && [ -n "${TERM:-}" ] && [ "${TERM:-}" != dumb ] &&
    [ "${PLAIN_OUTPUT:-0}" != 1 ] && [ "${IS_SOURCETREE_RUNTIME:-0}" != 1 ] &&
    ! env | LC_ALL=C grep -iE '^(SOURCETREE|SOURCE_TREE)' >/dev/null
}
# 仅显式等待输入的提示加粗；普通终端消息保留原有颜色。
jobs_prompt_format() {
  /usr/bin/awk -v mode="${1:-plain}" -v frame="${2:-0}" '
    function render(text) {
      if (mode == "original") return text
      gsub(esc "\\[[0-9;:]*m", "", text)
      if (mode == "prompt" && length(text)) return esc "[1;31m" text esc "[0m"
      return text
    }
    BEGIN { esc = sprintf("%c", 27); first = 1 }
    {
      if (frame == 1) {
        if (!first) printf "%s\n", render(pending)
        pending = $0
      } else {
        if (!first) printf "\n"
        printf "%s", render($0)
      }
      first = 0
    }
    END {
      if (frame == 1 && !first) {
        sub(sprintf("%c", 1) "$", "", pending)
        printf "%s", render(pending)
      }
    }
  '
}
# read 的提示输出到 stderr；命令替换内 stdout 是管道。
jobs_prompt_render() {
  local mode=plain
  if [ -t 0 ] && [ -t 2 ] && jobs_prompt_color_ready; then mode=prompt; fi
  printf '%s' "$1" | jobs_prompt_format "$mode"
}
# 保留原末尾换行，过滤器只消费本轮追加的最后一个结束标记。
jobs_prompt_filter() {
  local mode=plain
  if [ -t 1 ] && jobs_prompt_color_ready; then mode="${1:-prompt}"; fi
  { /bin/cat; printf '\001'; } | jobs_prompt_format "$mode" 1
}
# 仅包装原 printf/echo/print 展示，原参数、尾换行与显示命令退出码保持不变。
jobs_prompt_output() {
  local jobs_prompt_status=0 jobs_prompt_stderr=0 jobs_prompt_arg="" jobs_prompt_previous=""
  local jobs_prompt_mode=plain
  if [ -t 0 ]; then jobs_prompt_mode=prompt; fi
  if [ "${1:-}" = print ]; then
    for jobs_prompt_arg in "$@"; do
      case "$jobs_prompt_arg" in -?*u2*|-u2) jobs_prompt_stderr=1 ;; esac
      if [ "$jobs_prompt_previous" = -u ] && [ "$jobs_prompt_arg" = 2 ]; then jobs_prompt_stderr=1; fi
      jobs_prompt_previous="$jobs_prompt_arg"
      [ "$jobs_prompt_arg" != -- ] || break
    done
  fi
  if [ -n "${ZSH_VERSION:-}" ]; then
    if [ "$jobs_prompt_stderr" = 1 ]; then
      "$@" 2>&1 | jobs_prompt_filter "$jobs_prompt_mode" >&2
      jobs_prompt_status=$(( ${pipestatus[1]} != 0 ? ${pipestatus[1]} : ${pipestatus[2]} ))
    else
      "$@" | jobs_prompt_filter "$jobs_prompt_mode"
      jobs_prompt_status=$(( ${pipestatus[1]} != 0 ? ${pipestatus[1]} : ${pipestatus[2]} ))
    fi
  elif [ -n "${BASH_VERSION:-}" ]; then
    "$@" | jobs_prompt_filter "$jobs_prompt_mode"
    jobs_prompt_status=$(( ${PIPESTATUS[0]} != 0 ? ${PIPESTATUS[0]} : ${PIPESTATUS[1]} ))
  else
    "$@" | jobs_prompt_filter "$jobs_prompt_mode"
    jobs_prompt_status=$?
  fi
  return "$jobs_prompt_status"
}
# 同步保留纯文本日志与终端普通消息颜色。
jobs_prompt_tee() {
  local jobs_prompt_log="$1" jobs_prompt_line="" jobs_prompt_newline=0
  while :; do
    jobs_prompt_line=""
    if IFS= read -r jobs_prompt_line; then jobs_prompt_newline=1; else jobs_prompt_newline=0; [ -n "$jobs_prompt_line" ] || break; fi
    if [ "$jobs_prompt_newline" = 1 ]; then
      { printf '%s\n' "$jobs_prompt_line"; printf '\001'; } | jobs_prompt_format plain 1 >> "$jobs_prompt_log" || return $?
      printf '%s\n' "$jobs_prompt_line" | jobs_prompt_filter original || return $?
    else
      { printf '%s' "$jobs_prompt_line"; printf '\001'; } | jobs_prompt_format plain 1 >> "$jobs_prompt_log" || return $?
      printf '%s' "$jobs_prompt_line" | jobs_prompt_filter original || return $?
    fi
  done
}
# JOBS_INPUT_CHOICE_STYLE_END

SCRIPT_DIR="${0:A:h}"
PROJECT="${SCRIPT_DIR}/Zhixu"
build="build"
PYTHON=""
LOG_FILE="${PROJECT}/.build/session.log"
# 显示影响范围并等待本次操作确认。
show_script_intro_and_wait() {
    if [[ -t 1 && -n "${TERM:-}" && "${TERM:-}" != dumb && -z "${NO_COLOR+x}" ]]; then
        print -P '%B%F{red}知序桌面端 · MacOS%f%b'
        print -P '%F{blue}运行模式：'"${build}"'。仅在工程内准备环境；不修改系统PATH。%f'
    else
        print -r -- "知序桌面端 · MacOS；模式：${build}"
    fi
    print -r -- "构建会清理本应用 Dist 内旧包，生成APP+DMG；成功后定位产物并启动本次软件。"
    print -r -- "缺少兼容 Python 时，解析官方稳定 uv 并校验 SHA256，在工程 .tools 取得项目范围内的稳定 Python。"
    print -r -- "uv 版本与 SHA-256 只取自 GitHub。仅大陆尝试高校镜像，境外及未知地区仅用官方线路。"
    print -r -- "来源：https://github.com/astral-sh/uv/releases/latest；依赖：https://pypi.org/"
    print -r -- "日志：${LOG_FILE}；Ctrl+C取消。"
    local answer=""
    [[ -t 0 ]] || { print -u2 '没有交互输入，请双击入口或在终端中运行。'; exit 1; }
    IFS= read -r "answer?$(jobs_prompt_render '已了解用途与影响，直接回车继续；任意字符取消：')" || exit 1
    [[ -z "$answer" ]] || exit 1
}
# 确认后准备日志与严格失败传播。
initialize_runtime() {
    setopt NO_NOMATCH PIPE_FAIL ERR_EXIT
    export ZHIXU_ENTRY_LOGGING=1
    mkdir -p "${PROJECT}/.build"
}
# 读取项目声明的闭区间下限和排他上限。
load_python_requirement() {
    PYTHON_RANGE="$(/usr/bin/sed -nE 's/^[[:space:]]*requires-python[[:space:]]*=[[:space:]]*"(>=[0-9]+\.[0-9]+,<[0-9]+\.[0-9]+)"[[:space:]]*$/\1/p' "${PROJECT}/pyproject.toml")"
    [[ "$PYTHON_RANGE" =~ '^>=[0-9]+\.[0-9]+,<[0-9]+\.[0-9]+$' ]] || { print -u2 '无法读取唯一有效的 Python 兼容范围。'; return 1; }
    PYTHON_MIN="${${PYTHON_RANGE#>=}%%,*}"
    PYTHON_MAX="${PYTHON_RANGE##*,<}"
}
test_python() {
    [[ -n "$1" && -x "$1" ]] && "$1" -c 'import sys; version = lambda x: tuple(map(int, x.split("."))); assert version(sys.argv[1]) <= sys.version_info[:2] < version(sys.argv[2]) and sys.version_info.releaselevel == "final"' "$PYTHON_MIN" "$PYTHON_MAX" 2>/dev/null
}
# 只在本轮确需取得 uv 归档时判断出口，地区冲突和断网均按未知处理。
zhixu_uv_region() (
  jobs_region=${JOBS_DOWNLOAD_REGION:-}
  if [ -z "$jobs_region" ]; then
    jobs_trace=$(/usr/bin/curl -q -fsS --output - --connect-timeout 2 --max-time 3 --max-filesize 4096 \
      https://www.cloudflare.com/cdn-cgi/trace 2>/dev/null) || {
      jobs_result=$?
      case "$jobs_result" in 129|130|131|137|143) return "$jobs_result" ;; esac
      jobs_trace=''
    }
    jobs_region=$(printf '%s\n' "$jobs_trace" | LC_ALL=C /usr/bin/awk '
      /^loc=/ {n++; if ($0 ~ /^loc=[A-Z][A-Z]$/) code=substr($0,5)}
      END {if (n==1) print code}')
  fi
  case "$jobs_region" in
    CN|cn) printf '%s\n' CN ;;
    ''|XX|T1) printf '%s\n' unknown ;;
    [A-Z][A-Z]|overseas|OVERSEAS) printf '%s\n' overseas ;;
    *) printf '%s\n' unknown ;;
  esac
)
# 官方发布目录和摘要只走 GitHub。网络故障时先换 HTTP 版本，再可中断地退避。
zhixu_uv_official() (
  jobs_delay=2
  while :; do
    for jobs_mode in auto http1; do
      jobs_http=--show-error
      [ "$jobs_mode" = auto ] || jobs_http=--http1.1
      jobs_reply=$(/usr/bin/curl -fsSL --proto '=https' --proto-redir '=https' --tlsv1.2 --connect-timeout 5 \
        --speed-time 8 --speed-limit 1024 --max-time 20 "$jobs_http" "$@") && {
        printf '%s' "$jobs_reply"
        return 0
      }
      jobs_result=$?
      case "$jobs_result" in
        5|6|7|16|18|28|35|52|55|56|92) ;;
        *) return "$jobs_result" ;;
      esac
    done
    printf 'uv 官方请求中断，%s 秒后重试，Ctrl+C 取消。\n' "$jobs_delay" >&2
    /bin/sleep "$jobs_delay" || return $?
    [ "$jobs_delay" -ge 16 ] || jobs_delay=$((jobs_delay * 2))
  done
)
# 镜像只接收无认证的公开文件名。校验范围和 gzip 文件头，避免把首页当成下载样本。
zhixu_uv_probe() (
  jobs_sample="$2/sample"
  jobs_metrics=$(/usr/bin/curl -q -fsSL --proto '=https' --proto-redir '=https' --tlsv1.2 \
    --connect-timeout 3 --max-time 8 --range 0-65535 --max-filesize 65536 \
    --dump-header "$jobs_sample.headers" --output "$jobs_sample" \
    --write-out '%{http_code} %{size_download} %{time_starttransfer} %{speed_download}' "$1") || return $?
  case "$jobs_metrics" in '206 65536 '*) ;; *) return 1 ;; esac
  [ "$(/usr/bin/od -An -N2 -tx1 "$jobs_sample" | /usr/bin/tr -d ' \n')" = 1f8b ] || return 1
  LC_ALL=C /usr/bin/awk '
    /^HTTP\// {ok=0}
    tolower($1)=="content-range:" && $2=="bytes" && $3 ~ /^0-65535\/[0-9]+\r?$/ {
      split($3, limits, "/"); ok=(limits[2]+0 > 65536)
    }
    END {exit !ok}' "$jobs_sample.headers" || return 1
  printf 'uv 样本 64 KiB，%s B/s。\n' "${jobs_metrics##* }" >&2
)
# 摘要已由官方取得。只在本次下载中启用选路，失败文件留在私有临时目录。
zhixu_uv_fetch() (
  jobs_tag=$1
  jobs_file=$2
  jobs_stage=$3
  jobs_sha=$4
  jobs_delay=2
  jobs_origin="https://github.com/astral-sh/uv/releases/download/$jobs_tag/$jobs_file"
  while :; do
    jobs_region=$(zhixu_uv_region) || return $?
    set -- official http1
    if [ "$jobs_region" = CN ] && [ ! -f "${CURL_HOME:-$HOME}/.curlrc" ] &&
       [ ! -f "${XDG_CONFIG_HOME:-$HOME/.config}/curlrc" ] && [ ! -f "$HOME/.curlrc" ]; then
      set -- mirror "$@"
    fi
    for jobs_route in "$@"; do
      jobs_url=$jobs_origin
      case "$jobs_route" in
        mirror) jobs_url="https://mirrors.sdu.edu.cn/github-release/astral-sh_uv/$jobs_tag/$jobs_file"; jobs_option=-q ;;
        official) jobs_option=--show-error ;;
        http1) jobs_option=--http1.1 ;;
      esac
      if [ -t 2 ] && [ "${TERM:-dumb}" != dumb ] && [ -z "${NO_COLOR+x}" ] &&
         [ "${PLAIN_OUTPUT:-}" != 1 ] && [ "${IS_SOURCETREE_RUNTIME:-}" != 1 ]; then
        printf 'uv 下载出口 %s · \033[34;4m%s\033[0m (%s)\n' "$jobs_region" "$jobs_url" "$jobs_route" >&2
      else
        printf 'uv 下载出口 %s · %s (%s)\n' "$jobs_region" "$jobs_url" "$jobs_route" >&2
      fi
      jobs_result=0
      if [ "$jobs_route" = mirror ]; then
        zhixu_uv_probe "$jobs_url" "$jobs_stage" || jobs_result=$?
      fi
      if [ "$jobs_result" -eq 0 ]; then
        /usr/bin/curl "$jobs_option" --fail --show-error --location --proto '=https' --proto-redir '=https' \
          --tlsv1.2 --connect-timeout 5 --speed-limit 65536 --speed-time 20 --max-filesize 134217728 \
          --output "$jobs_stage/$jobs_file" "$jobs_url" || jobs_result=$?
      fi
      if [ "$jobs_result" -eq 0 ]; then
        jobs_actual=$(/usr/bin/shasum -a 256 "$jobs_stage/$jobs_file") || return 1
        jobs_actual=${jobs_actual%% *}
        [ "$jobs_actual" != "$jobs_sha" ] || return 0
        printf 'uv SHA-256 不匹配，未解压或执行。\n' >&2
        [ "$jobs_route" = mirror ] || return 1
        continue
      fi
      printf 'uv %s 线路请求失败（%s）。\n' "$jobs_route" "$jobs_result" >&2
      case "$jobs_result" in
        23|26|27|126|127|129|130|131|137|143) return "$jobs_result" ;;
        5|6|7|16|18|28|35|52|55|56|92) ;;
        *) [ "$jobs_route" = mirror ] || return "$jobs_result" ;;
      esac
    done
    printf 'uv 线路中断或连续 20 秒低于 64 KiB/s，%s 秒后重测，Ctrl+C 取消。\n' "$jobs_delay" >&2
    /bin/sleep "$jobs_delay" || return $?
    [ "$jobs_delay" -ge 16 ] || jobs_delay=$((jobs_delay * 2))
  done
)
# 归档和摘要先写入私有目录，通过官方 SHA-256 才放入对应架构缓存。
download_uv_asset() (
    local tag="$1" asset="$2" cache="$3" stage expected
    stage=$(/usr/bin/mktemp -d "$cache/.uv.XXXXXXXX") || return 1
    trap '/bin/rm -r -- "$stage"' EXIT
    trap 'exit 130' INT
    trap 'exit 143' HUP TERM
    zhixu_uv_official --max-filesize 4096 --output "$stage/$asset.sha256" \
        "https://github.com/astral-sh/uv/releases/download/$tag/$asset.sha256" || return $?
    expected=$(/usr/bin/awk 'NR==1 {print tolower($1)}' "$stage/$asset.sha256") || return 1
    [[ "$expected" =~ '^[a-f0-9]{64}$' ]] || { print -u2 'uv 官方 SHA-256 格式无效。'; return 1; }
    zhixu_uv_fetch "$tag" "$asset" "$stage" "$expected" || return $?
    /bin/mv -f "$stage/$asset" "$stage/$asset.sha256" "$cache/" || return 1
)
resolve_uv_release() {
    local metadata tag
    metadata="$(zhixu_uv_official --max-filesize 1048576 https://api.github.com/repos/astral-sh/uv/releases/latest)" || return $?
    tag="$(printf '%s' "$metadata" | /usr/bin/plutil -extract tag_name raw -o - -)" || return 1
    [[ "$tag" =~ '^[0-9]+\.[0-9]+\.[0-9]+$' ]] || return 1
    print -r -- "$tag"
}
# 优先使用现有兼容 Python，缺少时才按已确认的范围准备项目内运行时。
ensure_python() {
    load_python_requirement
    local candidate
    for candidate in "$(command -v python3 || true)" "${PROJECT}"/.tools/python/*/bin/python3(N); do
        if test_python "$candidate"; then PYTHON="$candidate"; return 0; fi
    done
    local answer=""
    IFS= read -r "answer?$(jobs_prompt_render '缺少可用Python；直接回车下载到本工程，任意字符取消：')" || exit 1
    [[ -z "$answer" ]] || exit 1
    local arch="$(uname -m)"
    [[ "$arch" == arm64 ]] && arch=aarch64
    [[ "$arch" == aarch64 || "$arch" == x86_64 ]] || { print -u2 '不支持该CPU架构'; exit 1; }
    local uv_tag request_result
    uv_tag="$(resolve_uv_release)" || { request_result=$?; print -u2 '无法确认 Astral uv 官方稳定发布。'; return "$request_result"; }
    local tools="${PROJECT}/.tools" request="cpython${PYTHON_RANGE}"
    local asset="uv-${arch}-apple-darwin.tar.gz"
    local cache="${tools}/uv/${uv_tag}/${arch}"
    local uv="${cache}/uv-${arch}-apple-darwin/uv"
    if [[ ! -x "$uv" ]]; then
        mkdir -p "$cache"
        download_uv_asset "$uv_tag" "$asset" "$cache" || return $?
        tar -xzf "${cache}/${asset}" -C "$cache"
    fi
    local uv_version
    uv_version="$("$uv" --version)" || return 1
    [[ "$uv_version" == "uv $uv_tag" || "$uv_version" == "uv $uv_tag "* ]] || { print -u2 'uv 版本复检失败。'; return 1; }
    export UV_PYTHON_INSTALL_DIR="${tools}/python"
    "$uv" python install "$request"
    PYTHON="$("$uv" python find --managed-python "$request")"
    test_python "$PYTHON"
}
# 交给工程内构建器完成依赖复检、运行或本机打包。
run_application() {
    "$PYTHON" "${PROJECT}/Scripts/manage.py" "$build" --entry-confirmed 2>&1 | tee "$LOG_FILE"
}
# 编排本次确认、环境与业务流程。
main() {
    show_script_intro_and_wait # 先说明影响范围并确认本次操作。
    initialize_runtime # 确认后准备工程内日志与失败传播。
    ensure_python # 缺少运行时才下载到工程私有目录并复检。
    run_application # 执行源码运行或本机打包，保留完整日志。
}
main "$@"
