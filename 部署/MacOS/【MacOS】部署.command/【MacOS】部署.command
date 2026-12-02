#!/bin/zsh
# 脚本自述：
# - 可选 SMTP 从私有 .runtime/config.env 或启动环境读取，不作为无邮箱注册的前置条件。
# - 在当前后端目录配置、准备Go、编译和运行知序服务；不改全局PATH或防火墙。
# - 选择启动后先停止同项目旧部署；关窗或Ctrl+C回收本轮服务，独立守护兜底主Shell异常结束。
# - 首次保存管理员/客户密码；数据、日志与反部署原点留在后端代码目录，新增SDK在项目外专属缓存。
# - --check仅检查路径与平台，不下载、不写入；双击正常入口须回车确认。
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
    jobs_style_original_rows=''
    jobs_style_applied_rows=''
    jobs_style_changed=0
    jobs_style_applied_complete=0
    jobs_style_query_active=0
    jobs_style_recovery=''
    jobs_style_exit_status=0
    jobs_style_esc=$(printf '\033')
    jobs_style_bel=$(printf '\007')
    # 完整颜色帧有界重发；设置核验与退出恢复容忍帧外回车和明确方向键。
    jobs_terminal_style_query() {
        jobs_style_query_key=$1
        jobs_style_reply=''
        jobs_style_query_buffer=''
        jobs_style_query_target_reply=''
        jobs_style_query_target_normalized=''
        jobs_style_query_target_rgb=''
        jobs_style_query_st="${jobs_style_esc}\\"
        jobs_style_query_stale_count=0
        jobs_style_query_phase=${2:-strict}
        jobs_style_query_cr=$(printf '\r')
        jobs_style_query_lf=$(printf '\n.')
        jobs_style_query_lf=${jobs_style_query_lf%.}
        jobs_style_query_failure='未收到目标颜色的完整答复（最多 3 次查询，每次约 2 秒）'
        for jobs_style_query_round in 1 2 3; do
            printf '\033]%s;?\007' "$jobs_style_query_key" > /dev/tty || {
                jobs_style_query_failure='无法向原终端发送配色查询'
                return 1
            }
            for jobs_style_attempt in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do
                # 哨兵保留末尾换行，不能把只有回车的键盘输入误当成无答复。
                jobs_style_piece=$(dd bs=256 count=1 2>/dev/null < /dev/tty; printf '.')
                jobs_style_piece=${jobs_style_piece%.}
                jobs_style_query_buffer=$jobs_style_query_buffer$jobs_style_piece
                while [ -n "$jobs_style_query_buffer" ]; do
                    # 设置核验与退出恢复阶段允许帧外的明确控制键，普通文字仍然失败。
                    if [ "$jobs_style_query_phase" = cleanup ] || [ "$jobs_style_query_phase" = applied ]; then
                        jobs_style_query_control_sequence=''
                        jobs_style_query_control_partial=0
                        case $jobs_style_query_buffer in
                            "$jobs_style_query_cr"*) jobs_style_query_control_sequence=$jobs_style_query_cr ;;
                            "$jobs_style_query_lf"*) jobs_style_query_control_sequence=$jobs_style_query_lf ;;
                        esac
                        if [ -z "$jobs_style_query_control_sequence" ]; then
                            for jobs_style_query_direction in A B C D; do
                                for jobs_style_query_control_candidate in \
                                    "${jobs_style_esc}[${jobs_style_query_direction}" \
                                    "${jobs_style_esc}O${jobs_style_query_direction}" \
                                    "${jobs_style_esc}[1;2${jobs_style_query_direction}" \
                                    "${jobs_style_esc}[1;3${jobs_style_query_direction}" \
                                    "${jobs_style_esc}[1;4${jobs_style_query_direction}" \
                                    "${jobs_style_esc}[1;5${jobs_style_query_direction}" \
                                    "${jobs_style_esc}[1;6${jobs_style_query_direction}" \
                                    "${jobs_style_esc}[1;7${jobs_style_query_direction}" \
                                    "${jobs_style_esc}[1;8${jobs_style_query_direction}"; do
                                    case $jobs_style_query_buffer in
                                        "$jobs_style_query_control_candidate"*)
                                            jobs_style_query_control_sequence=$jobs_style_query_control_candidate
                                            break 2
                                            ;;
                                    esac
                                    case $jobs_style_query_control_candidate in
                                        "$jobs_style_query_buffer"*) jobs_style_query_control_partial=1 ;;
                                    esac
                                done
                            done
                        fi
                        if [ -n "$jobs_style_query_control_sequence" ]; then
                            jobs_style_phase_control_keys=$(( ${jobs_style_phase_control_keys:-0} + 1 ))
                            if [ "$jobs_style_phase_control_keys" -gt 64 ]; then
                                jobs_style_query_failure='本阶段已识别控制键超过 64 个，已停止自动恢复'
                                return 1
                            fi
                            jobs_style_query_buffer=${jobs_style_query_buffer#"$jobs_style_query_control_sequence"}
                            continue
                        fi
                        if [ "$jobs_style_query_control_partial" = 1 ]; then
                            break
                        fi
                    fi
                    case $jobs_style_query_buffer in
                        "$jobs_style_esc"|"$jobs_style_esc]") break ;;
                        "$jobs_style_esc]"*) ;;
                        *) jobs_style_query_failure='收到非配色查询输入，已停止读取'; return 1 ;;
                    esac
                    jobs_style_query_head=''
                    jobs_style_query_terminator=''
                    case $jobs_style_query_buffer in
                        *"$jobs_style_bel"*)
                            jobs_style_query_head=${jobs_style_query_buffer%%"$jobs_style_bel"*}
                            jobs_style_query_terminator=$jobs_style_bel
                            ;;
                    esac
                    case $jobs_style_query_buffer in
                        *"$jobs_style_query_st"*)
                            jobs_style_query_st_head=${jobs_style_query_buffer%%"$jobs_style_query_st"*}
                            if [ -z "$jobs_style_query_terminator" ] ||
                               [ "${#jobs_style_query_st_head}" -lt "${#jobs_style_query_head}" ]; then
                                jobs_style_query_head=$jobs_style_query_st_head
                                jobs_style_query_terminator=$jobs_style_query_st
                            fi
                            ;;
                    esac
                    [ -n "$jobs_style_query_terminator" ] || break
                    jobs_style_query_frame=$jobs_style_query_head$jobs_style_query_terminator
                    jobs_style_query_buffer=${jobs_style_query_buffer#"$jobs_style_query_frame"}
                    jobs_style_query_body=${jobs_style_query_head#"$jobs_style_esc]"}
                    case $jobs_style_query_body in
                        *';rgb:'*) ;;
                        *) jobs_style_query_failure='配色答复格式或 RGB 数据无效'; return 1 ;;
                    esac
                    jobs_style_query_frame_key=${jobs_style_query_body%%';rgb:'*}
                    case $jobs_style_query_frame_key in
                        10|11|12|'4;'[0-9]|'4;1'[0-5]) ;;
                        *) jobs_style_query_failure='收到不属于本次颜色协议的答复'; return 1 ;;
                    esac
                    jobs_style_query_frame_rgb=${jobs_style_query_body#"$jobs_style_query_frame_key;rgb:"}
                    jobs_style_query_frame_normalized=$(printf '%s\n' "$jobs_style_query_frame_rgb" | LC_ALL=C awk -F/ '
                        BEGIN { valid = 1 }
                        NR != 1 || NF != 3 { valid = 0; exit }
                        {
                            for (i = 1; i <= 3; i++) {
                                h = tolower($i)
                                if (length(h) < 1 || length(h) > 4 || h ~ /[^0-9a-f]/) {
                                    valid = 0
                                    exit
                                }
                                n = 0
                                for (j = 1; j <= length(h); j++) n = n * 16 + index("0123456789abcdef", substr(h, j, 1)) - 1
                                value[i] = int(n * 65535 / (16 ^ length(h) - 1) + 0.5)
                            }
                        }
                        END {
                            if (!valid || NR != 1) exit 1
                            printf "%d/%d/%d", value[1], value[2], value[3]
                        }
                    ')
                    if [ -z "$jobs_style_query_frame_normalized" ]; then
                        jobs_style_query_failure='配色答复格式或 RGB 数据无效'
                        return 1
                    fi
                    if [ "$jobs_style_query_frame_key" = "$jobs_style_query_key" ]; then
                        if [ -n "$jobs_style_query_target_reply" ] &&
                           [ "$jobs_style_query_target_normalized" != "$jobs_style_query_frame_normalized" ]; then
                            jobs_style_query_failure='同一颜色的重复答复不一致，已停止自动恢复'
                            return 1
                        fi
                        jobs_style_query_target_reply=$jobs_style_query_frame
                        jobs_style_query_target_normalized=$jobs_style_query_frame_normalized
                        jobs_style_query_target_rgb=$jobs_style_query_frame_rgb
                    else
                        jobs_style_query_stale_count=$((jobs_style_query_stale_count + 1))
                        if [ "$jobs_style_query_stale_count" -gt 128 ]; then
                            jobs_style_query_failure='收到过多旧颜色答复，已停止读取'
                            return 1
                        fi
                    fi
                done
                if [ -n "$jobs_style_query_target_reply" ] && [ -z "$jobs_style_query_buffer" ]; then
                    jobs_style_reply=$jobs_style_query_target_reply
                    jobs_style_normalized=$jobs_style_query_target_normalized
                    jobs_style_rgb=$jobs_style_query_target_rgb
                    return 0
                fi
            done
            # 残缺帧不能通过重发拼成另一个答复，更不能被当成键盘空输入。
            if [ -n "$jobs_style_query_buffer" ]; then
                jobs_style_query_failure='配色答复帧不完整，已停止自动恢复'
                return 1
            fi
        done
        return 1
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
    # 核验中断时重新读取当前值，只撤回仍等于本轮目标值的颜色。
    jobs_terminal_style_rollback() {
        jobs_style_rollback_issue='无法读取或设置原终端输入模式'
        jobs_style_rollback_safe=''
        jobs_style_rollback_conflicts=''
        jobs_style_phase_control_keys=0
        jobs_style_stty=$(stty -g 2>/dev/null < /dev/tty) || jobs_style_stty=''
        if [ -n "$jobs_style_stty" ] && stty -echo -icanon min 0 time 1 2>/dev/null < /dev/tty; then
            jobs_style_query_active=1
            jobs_style_rollback_ok=1
            while IFS='|' read -r jobs_style_key jobs_style_original_normalized jobs_style_original; do
                [ -n "$jobs_style_key" ] || continue
                if ! jobs_terminal_style_query "$jobs_style_key" cleanup; then
                    jobs_style_rollback_ok=0
                    jobs_style_rollback_issue="回退颜色项 $jobs_style_key：$jobs_style_query_failure"
                    break
                fi
                if [ "$jobs_style_normalized" = "$jobs_style_original_normalized" ]; then
                    continue
                elif jobs_terminal_style_accepts_target "$jobs_style_key"; then
                    jobs_style_rollback_safe=$jobs_style_rollback_safe$jobs_style_original
                else
                    jobs_style_rollback_conflicts="$jobs_style_rollback_conflicts $jobs_style_key"
                fi
            done <<JOBS_STYLE_ROLLBACK
$jobs_style_original_rows
JOBS_STYLE_ROLLBACK
            stty "$jobs_style_stty" 2>/dev/null < /dev/tty || { jobs_style_rollback_ok=0; jobs_style_rollback_issue='无法恢复原终端输入模式'; }
            jobs_style_query_active=0
            if [ "$jobs_style_rollback_ok" = 1 ] && printf '%s\033[0m' "$jobs_style_rollback_safe" > /dev/tty; then
                if [ -z "$jobs_style_rollback_conflicts" ]; then
                    rm -f "$jobs_style_recovery"
                    rmdir "${jobs_style_recovery%/*}" 2>/dev/null || :
                    return 0
                fi
                printf '检测到运行期间的配色变更，已保留这些项：%s\n' "$jobs_style_rollback_conflicts" >&2
                jobs_style_rollback_issue="核验中断后检测到其它配色变更：$jobs_style_rollback_conflicts"
            fi
        fi
        printf '终端配色未能安全自动恢复（%s）；确认覆盖当前配色后可运行：sh "%s"\n' "$jobs_style_rollback_issue" "$jobs_style_recovery" >&2
        return 1
    }
    # 检测到后续改色时只恢复仍由本次保护持有的项，保留独立恢复入口。
    jobs_terminal_style_cleanup() {
        jobs_style_result=$1
        trap '' HUP INT TERM
        if [ "$jobs_style_query_active" = 1 ]; then
            stty "$jobs_style_stty" 2>/dev/null < /dev/tty || :
            jobs_style_query_active=0
        fi
        if [ "$jobs_style_changed" = 1 ] && [ "$jobs_style_applied_complete" != 1 ]; then
            if jobs_terminal_style_rollback; then
                jobs_style_changed=0
            else
                [ "$jobs_style_result" -ne 0 ] || jobs_style_result=1
            fi
            if [ "${2:-}" = continue ]; then
                jobs_style_cleanup_status=$jobs_style_result
                return 0
            fi
            exit "$jobs_style_result"
        fi
        if [ "$jobs_style_changed" = 1 ]; then
            jobs_style_cleanup_ok=0
            jobs_style_cleanup_issue='无法读取或设置原终端输入模式，或临时配色未完成核验'
            jobs_style_conflicts=''
            jobs_style_restore_safe=''
            jobs_style_phase_control_keys=0
            if [ "$jobs_style_applied_complete" = 1 ]; then
                jobs_style_stty=$(stty -g 2>/dev/null < /dev/tty) || jobs_style_stty=''
                if [ -n "$jobs_style_stty" ] && stty -echo -icanon min 0 time 1 2>/dev/null < /dev/tty; then
                    jobs_style_query_active=1
                    jobs_style_cleanup_ok=1
                    while IFS='|' read -r jobs_style_key jobs_style_expected jobs_style_original; do
                        [ -n "$jobs_style_key" ] || continue
                        if ! jobs_terminal_style_query "$jobs_style_key" cleanup; then
                            jobs_style_cleanup_ok=0
                            jobs_style_cleanup_issue="颜色项 $jobs_style_key：$jobs_style_query_failure"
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
                    stty "$jobs_style_stty" 2>/dev/null < /dev/tty || { jobs_style_cleanup_ok=0; jobs_style_cleanup_issue='无法恢复原终端输入模式'; }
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
                printf '终端配色未能安全自动恢复（%s）；确认覆盖当前配色后可运行：sh "%s"\n' "$jobs_style_cleanup_issue" "$jobs_style_recovery" >&2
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
    trap 'jobs_style_exit_status=129; jobs_terminal_style_cleanup 129 continue; jobs_style_changed=0; exit 129' HUP
    trap 'jobs_style_exit_status=130; jobs_terminal_style_cleanup 130 continue; jobs_style_changed=0; exit 130' INT
    trap 'jobs_style_exit_status=143; jobs_terminal_style_cleanup 143 continue; jobs_style_changed=0; exit 143' TERM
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
        jobs_style_original_rows="$jobs_style_original_rows$jobs_style_key|$jobs_style_normalized|$jobs_style_reply
"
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
        printf 'printf '\''本操作会覆盖此终端当前配色。确认恢复脚本启动前的配色，请输入 YES：'\'' >&2\n'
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
    jobs_style_phase_control_keys=0
    while IFS='|' read -r jobs_style_key jobs_style_original; do
        [ -n "$jobs_style_key" ] || continue
        if ! jobs_terminal_style_query "$jobs_style_key" applied; then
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
        printf '临时配色核验失败（颜色项 %s：%s），正在核对原色恢复。\n' "$jobs_style_key" "$jobs_style_query_failure" >&2
        jobs_terminal_style_cleanup 0 continue
        jobs_style_changed=0
        if [ "$jobs_style_cleanup_status" != 0 ]; then
            jobs_style_exit_status=1
            exit 1
        fi
        trap 'jobs_style_exit_status=129; jobs_terminal_style_cleanup 129 continue; jobs_style_changed=0; exit 129' HUP
        trap 'jobs_style_exit_status=130; jobs_terminal_style_cleanup 130 continue; jobs_style_changed=0; exit 130' INT
        trap 'jobs_style_exit_status=143; jobs_terminal_style_cleanup 143 continue; jobs_style_changed=0; exit 143' TERM
        printf '%s\n' '已恢复原配色并使用纯文本。' >&2
        jobs_terminal_style_plain "$@"
    fi
    if [ "$jobs_style_targets_ok" != 1 ]; then
        jobs_terminal_style_cleanup 0 continue
        jobs_style_changed=0
        if [ "$jobs_style_cleanup_status" != 0 ]; then
            jobs_style_exit_status=1
            exit 1
        fi
        trap 'jobs_style_exit_status=129; jobs_terminal_style_cleanup 129 continue; jobs_style_changed=0; exit 129' HUP
        trap 'jobs_style_exit_status=130; jobs_terminal_style_cleanup 130 continue; jobs_style_changed=0; exit 130' INT
        trap 'jobs_style_exit_status=143; jobs_terminal_style_cleanup 143 continue; jobs_style_changed=0; exit 143' TERM
        printf '%s\n' '终端未接受本次配色，已恢复原配色并使用纯文本。' >&2
        jobs_terminal_style_plain "$@"
    fi
    jobs_style_applied_complete=1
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
  LC_ALL=en_US.UTF-8 /usr/bin/awk -v mode="${1:-plain}" -v frame="${2:-0}" '
    # URL 范围只在展示文本上识别；不会改写真实请求或输出数据。
    function urlInit() {
      urlPattern = "[A-Za-z][A-Za-z0-9+.-]*://[^[:space:]<>\"" sprintf("%c", 39) esc "]+"
      urlPunctuationCount = split("，|。|；|：|！|？|、|（|）|【|】|《|》|「|」|『|』|“|”|‘|’", urlPunctuation, "\\|")
    }
    function urlCount(value, token, total, idx) {
      total = 0
      for (idx = 1; idx <= length(value); idx++) if (substr(value, idx, 1) == token) total++
      return total
    }
    function urlTrim(value, idx, at, last) {
      for (idx = 1; idx <= urlPunctuationCount; idx++) {
        at = index(value, urlPunctuation[idx])
        if (at) value = substr(value, 1, at - 1)
      }
      while (length(value)) {
        last = substr(value, length(value), 1)
        if (index(".,;:!?", last) > 0 || (last == ")" && urlCount(value, ")") > urlCount(value, "(")) ||
            (last == "]" && urlCount(value, "]") > urlCount(value, "[")) || (last == "}" && urlCount(value, "}") > urlCount(value, "{"))) {
          value = substr(value, 1, length(value) - 1)
        } else break
      }
      return value
    }
    function urlClean(value, preserve, output, token, start, size) {
      gsub(esc "\\][^" esc sprintf("%c", 7) "]*(" sprintf("%c", 7) "|" esc "\\\\)", "", value)
      output = ""
      while (match(value, esc "\\[[0-?]*[ -/]*[@-~]")) {
        start = RSTART; size = RLENGTH; token = substr(value, start, size)
        output = output substr(value, 1, start - 1)
        if (preserve && token ~ /m$/) output = output token
        value = substr(value, start + size)
      }
      return output value
    }
    # 保存原 SGR 的有效序列；RGB 中的零值不能误认为整体复位。
    function urlTrack(tokens, token, code, idx, total, reset, fields) {
      while (match(tokens, esc "\\[[0-9;:]*m")) {
        token = substr(tokens, RSTART, RLENGTH)
        tokens = substr(tokens, RSTART + RLENGTH)
        code = substr(token, 3, length(token) - 3); reset = (code == "")
        total = split(code, fields, ";")
        for (idx = 1; idx <= total; idx++) {
          if (fields[idx] == "0") reset = 1
          if ((fields[idx] == "38" || fields[idx] == "48" || fields[idx] == "58") && idx < total) {
            if (fields[idx + 1] == "2") idx += 4
            else if (fields[idx + 1] == "5") idx += 2
          }
        }
        if (reset) urlActive = ""
        urlActive = urlActive token
      }
    }
    # 用可见字符位置映射原 SGR，URL 内已有样式也会重新覆为绿下划线。
    function urlRender(value, output, visible, rest, key, at, size, token, idx, offset, url, inURL) {
      value = urlClean(value, color)
      if (!color) return value
      for (key in urlStyles) delete urlStyles[key]
      for (key in urlStarts) delete urlStarts[key]
      for (key in urlEnds) delete urlEnds[key]
      visible = ""; rest = value
      while (match(rest, esc "\\[[0-9;:]*m")) {
        at = RSTART; size = RLENGTH; token = substr(rest, at, size)
        visible = visible substr(rest, 1, at - 1)
        urlStyles[length(visible) + 1] = urlStyles[length(visible) + 1] token
        rest = substr(rest, at + size)
      }
      visible = visible rest; rest = visible; offset = 0
      while (match(rest, urlPattern)) {
        at = RSTART; size = RLENGTH; url = urlTrim(substr(rest, at, size))
        urlStarts[offset + at] = 1; urlEnds[offset + at + length(url) - 1] = 1
        offset += at + length(url) - 1; rest = substr(visible, offset + 1)
      }
      output = ""; inURL = 0
      for (idx = 1; idx <= length(visible) + 1; idx++) {
        if (idx in urlStyles) {
          token = urlStyles[idx]; output = output token; urlTrack(token)
          if (inURL) output = output esc "[32;4m"
        }
        if (idx > length(visible)) break
        if (idx in urlStarts) { output = output esc "[32;4m"; inURL = 1 }
        output = output substr(visible, idx, 1)
        if (idx in urlEnds) { output = output esc "[0m" urlActive; inURL = 0 }
      }
      return output
    }
    function render(text) {
      if (mode == "original") return urlRender(text)
      text = urlClean(text, 0)
      if (mode == "prompt" && length(text)) return esc "[1;31m" text esc "[0m"
      return text
    }
    BEGIN { esc = sprintf("%c", 27); first = 1; color = (mode == "original"); urlInit() }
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

SCRIPT_ENTRY="$0"
SERVER_ROOT=""
DEPLOY_ROOT=""
CODE_ROOT=""
LOG_FILE=""
GO_EXE=""
TARGET_OS="darwin"
PLATFORM_ID="MacOS"
FZF_EXE=""
CLOUDFLARED_EXE=""
DEPLOY_MODE=""
LAN_ADDRESS=""
LAN_PORT=""
OWN_SERVER_PID=""
OWN_TUNNEL_PID=""
BROWSER_SELECTOR_PID=''
BROWSER_SELECTOR_DIR=''
BROWSER_SELECTOR_MODE=''
OWN_JOBSIM_PID=""
OWN_GUARD_PID=""
SESSION_DIR=""
JOBSIM_PROJECT=""
JOBSIM_ENTRY=""
JOBSIM_STATE=""
STANDALONE_COMPAT=0
RESTART_LOCK_HELD=0
# BEGIN JOBS DEPLOYMENT LIFECYCLE
# 输出当前结果；经确认后的反部署同时留下纯文本审计。
lc_message() {
  local lc_green=0
  if [ "${1:-}" = --success ]; then
    shift
    if [ -t 2 ] && command -v jobs_prompt_color_ready >/dev/null && jobs_prompt_color_ready; then lc_green=1; fi
  fi
  if [ "$lc_green" = 1 ]; then
    printf '\033[32m%s\033[0m\n' "$*" >&2
  else
    printf '%s\n' "$*" >&2
  fi
  if [ "${LC_AUDIT_ACTIVE:-0}" = 1 ]; then
    printf '%s\t%s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$*" >> "$LC_STATE/operations.log" || return 1
  fi
}
# 日志就绪后同步记录封存阶段，预检仍走原有终端通道。
lc_stage_message() {
  if [ "$lc_stage_group" != '部署预检' ] && [ -n "${LOG_FILE:-}" ] &&
     [ -f "$LOG_FILE" ] && [ ! -L "$LOG_FILE" ] && command -v log_success >/dev/null; then
    if [ "$1" = --success ]; then shift; log_success "$@"; else log "$@"; fi
  else
    lc_message "$@"
  fi
}
# 按阶段报告耗时，保留原操作的退出状态。
lc_run_stage() {
  local lc_stage_group="$1" lc_preflight_stage="$2" lc_preflight_start lc_preflight_now lc_preflight_duration=''
  local lc_preflight_count=0 lc_preflight_next=5 lc_preflight_code=0
  shift 2
  lc_preflight_start="$(date +%s)" || lc_preflight_start=''
  lc_stage_message "${lc_stage_group}｜${lc_preflight_stage}｜开始" || :
  "$@" || lc_preflight_code=$?
  if [ -n "$lc_preflight_start" ] && lc_preflight_now="$(date +%s)"; then
    lc_preflight_duration="，用时 $((lc_preflight_now - lc_preflight_start))s"
  fi
  if [ "$lc_preflight_code" -eq 0 ]; then
    lc_stage_message --success "${lc_stage_group}｜${lc_preflight_stage}｜完成${lc_preflight_duration}" || :
  else
    lc_stage_message "${lc_stage_group}｜${lc_preflight_stage}｜失败（退出码 ${lc_preflight_code}）${lc_preflight_duration}" || :
  fi
  return "$lc_preflight_code"
}
# 批量读取时稀疏采样时钟，避免为每个文件多启动一个进程。
lc_preflight_item_done() {
  [ -n "${lc_preflight_start:-}" ] || return 0
  lc_preflight_count=$((lc_preflight_count + 1))
  [ "$((lc_preflight_count % 16))" -eq 0 ] || return 0
  local lc_preflight_now lc_preflight_elapsed
  lc_preflight_now="$(date +%s)" || return 0
  lc_preflight_elapsed=$((lc_preflight_now - lc_preflight_start))
  [ "$lc_preflight_elapsed" -ge "$lc_preflight_next" ] || return 0
  lc_preflight_next=$((lc_preflight_elapsed + 5))
  lc_stage_message "${lc_stage_group}｜${lc_preflight_stage}｜进行中，已用 ${lc_preflight_elapsed}s（已核对 $lc_preflight_count 项）" || :
}
# 明确返回未完成，不把保留项当作恢复成功。
lc_error() { lc_message "反部署未完成：$*"; return 1; }
# 复用当前系统的SHA256实现。
lc_hash() {
  if command -v sha256sum >/dev/null 2>&1; then sha256sum "$1" | awk '{print $1}'
  elif command -v shasum >/dev/null 2>&1; then shasum -a 256 "$1" | awk '{print $1}'
  else sha256 -q "$1"; fi
}
# 兼容GNU与BSD的权限读取。
lc_mode() {
  if stat -c '%a' "$1" >/dev/null 2>&1; then stat -c '%a' "$1"; else stat -f '%Lp' "$1"; fi
}
# 只读解析状态，核对归属与路径边界。
lc_context() {
  [ -n "${SERVER_ROOT:-}" ] && [ -d "$SERVER_ROOT" ] && [ ! -L "$SERVER_ROOT" ] || lc_error '后端目录无效。' || return
  LC_ROOT="$SERVER_ROOT/.deployment-state"
  LC_STATE="$LC_ROOT/posix"
  LC_LOCK="$LC_ROOT/operation-lock"
  LC_LOCK_HELD=0
  LC_TAB="$(printf '\t')"
  LC_NL='
'
  case "$SERVER_ROOT" in *"$LC_TAB"*|*"$LC_NL"*) lc_error '路径含换行或制表符。'; return 1;; esac
  for lc_path in "$LC_ROOT" "$LC_STATE" "$LC_LOCK"; do
    [ ! -L "$lc_path" ] || { lc_error '恢复记录或操作锁为符号链接。'; return 1; }
  done
  if [ -f "$LC_ROOT/owner" ] && [ "$(cat "$LC_ROOT/owner")" != posix ]; then
    lc_error '资源归属另一操作系统的部署，请使用原部署系统反部署后再切换。'; return 1
  fi
  if [ -f "$LC_STATE/platform" ] && [ "$(cat "$LC_STATE/platform")" != "${PLATFORM_ID:-Unix}" ]; then
    lc_error '原点属于另一系统入口；请使用原部署系统反部署，不复用其它系统的进程与资源清单。'; return 1
  fi
}
# 固定时间、字符集与列宽，避免终端语言改变同一 PID 的身份。
lc_identity() {
  local lc_snapshot
  lc_snapshot="$(LC_ALL=en_US.UTF-8 TZ=UTC /bin/ps -ww -p "$1" -o lstart= -o args= 2>/dev/null)" || return 1
  [ -n "$lc_snapshot" ] || return 1
  printf 'v2 %s\n' "$lc_snapshot"
}
# 旧记录仍须逐字匹配系统对同一 PID 的输出。
lc_identity_matches() {
  local lc_locale lc_legacy
  [ -n "$2" ] && [ -n "$3" ] || return 1
  [ "$2" != "$3" ] || return 0
  case "$2" in 'v2 '*) return 1;; esac
  lc_legacy="$(/bin/ps -p "$1" -o lstart= -o args= 2>/dev/null)" || return 1
  [ "$lc_legacy" != "$2" ] || return 0
  for lc_locale in en_US.UTF-8 zh_CN.UTF-8 zh_TW.UTF-8 C.UTF-8 C; do
    lc_legacy="$(/usr/bin/env -u TZ LC_ALL="$lc_locale" /bin/ps -p "$1" -o lstart= -o args= 2>/dev/null)" || continue
    [ "$lc_legacy" != "$2" ] || return 0
  done
  return 1
}
# 用跨系统共享目录锁串行化操作，仅回收明确死PID遗锁。
lc_acquire_lock() {
  mkdir -p "$LC_ROOT" || return 1
  if ! mkdir "$LC_LOCK" 2>/dev/null; then
    [ -f "$LC_LOCK/pid" ] && [ ! -L "$LC_LOCK/pid" ] || { lc_error '操作锁缺少可核验PID，保留锁。'; return 1; }
    lc_lock_pid="$(cat "$LC_LOCK/pid")"
    case "$lc_lock_pid" in ''|*[!0-9]*) lc_error '操作锁PID不明。'; return 1;; esac
    if kill -0 "$lc_lock_pid" 2>/dev/null || ps -p "$lc_lock_pid" -o pid= 2>/dev/null | grep '[0-9]' >/dev/null; then
      lc_error '部署或反部署仍在运行，保留现场。'; return 1
    fi
    # 只回收本协议的两项锁记录，未知文件使 rmdir 失败。
    rm -f "$LC_LOCK/pid" "$LC_LOCK/identity" || return 1
    rmdir "$LC_LOCK" && mkdir "$LC_LOCK" || { lc_error '遗锁含未知对象。'; return 1; }
  fi
  printf '%s\n' "$$" > "$LC_LOCK/pid" || return 1
  lc_identity "$$" > "$LC_LOCK/identity" || return 1
  LC_LOCK_SHELL_PID="${BASHPID:-$$}"
  LC_LOCK_HELD=1
}
# 只由持锁主Shell释放，命令替换子Shell不得解锁父进程。
lc_release_lock() {
  [ "${ZSH_SUBSHELL:-0}" = 0 ] || return 0
  [ "${BASHPID:-$$}" = "${LC_LOCK_SHELL_PID:-${BASHPID:-$$}}" ] || return 0
  [ "${LC_LOCK_HELD:-0}" = 1 ] || return 0
  [ "$(cat "$LC_LOCK/pid" 2>/dev/null)" = "$$" ] || return 1
  rm -f "$LC_LOCK/pid" "$LC_LOCK/identity" && rmdir "$LC_LOCK" || return 1
  LC_LOCK_HELD=0
}
# 清单仅能定位本后端实际受控的资源。
lc_safe_relative() {
  case "$1" in .runtime|.runtime/*|.tools|.tools/*|data|data/*) ;; *) return 1;; esac
  case "/$1/" in */../*|*/./*|*"$LC_TAB"*|*"$LC_NL"*) return 1;; esac
}
# 一批路径只启动一次权限读取与摘要工具，按工具输入顺序保留原清单格式。
lc_manifest_batch() {
  local lc_full lc_rel lc_kind lc_mode_value lc_digest lc_hash_row lc_hash_value
  : > "$lc_batch_work/files" || return 1
  for lc_full do
    lc_rel="${lc_full#"$lc_base/"}"
    lc_safe_relative "$lc_rel" || { lc_error '发现不可安全记录的路径。'; return 1; }
    [ ! -L "$lc_full" ] || { lc_error "保留符号链接：$lc_rel"; return 1; }
    if [ -d "$lc_full" ]; then lc_kind=D
    elif [ -f "$lc_full" ]; then
      lc_kind=F
      printf '%s\0' "$lc_full" >> "$lc_batch_work/files" || return 1
    else lc_error "保留特殊文件：$lc_rel"; return 1; fi
    printf '%s\n' "$lc_kind" || return 1
  done > "$lc_batch_work/kinds" || return 1
  printf '%s\0' "$@" | xargs -0 stat "$lc_batch_stat_arg" "$lc_batch_stat_format" > "$lc_batch_work/modes" || return 1
  : > "$lc_batch_work/hashes" || return 1
  if [ -s "$lc_batch_work/files" ]; then
    case "$lc_batch_hash" in
      sha256sum) xargs -0 sha256sum < "$lc_batch_work/files" > "$lc_batch_work/hashes" || return 1;;
      shasum) xargs -0 shasum -a 256 < "$lc_batch_work/files" > "$lc_batch_work/hashes" || return 1;;
      sha256) xargs -0 sha256 -q < "$lc_batch_work/files" > "$lc_batch_work/hashes" || return 1;;
    esac
  fi
  # 清单单独写入文件描述符，进度仍输出到终端和部署日志。
  for lc_full do
    lc_rel="${lc_full#"$lc_base/"}"
    IFS= read -r lc_kind <&3 && IFS= read -r lc_mode_value <&4 || return 1
    case "$lc_mode_value" in ''|*[!0-7]*) return 1;; esac
    [ ! -L "$lc_full" ] || { lc_error "保留符号链接：$lc_rel"; return 1; }
    if [ "$lc_kind" = D ]; then
      [ -d "$lc_full" ] || { lc_error "扫描期间对象类型变化：$lc_rel"; return 1; }
      lc_digest=-
    else
      [ -f "$lc_full" ] || { lc_error "扫描期间对象类型变化：$lc_rel"; return 1; }
      IFS= read -r lc_hash_row <&5 || return 1
      lc_digest="${lc_hash_row%% *}"
      lc_hash_value="${lc_digest#\\}"
      [ "${#lc_hash_value}" -eq 64 ] || return 1
      case "$lc_hash_value" in *[!0-9a-f]*) return 1;; esac
    fi
    printf '%s\t%s\t%s\t%s\n' "$lc_kind" "$lc_digest" "$lc_mode_value" "$lc_rel" >&6 || return 1
    lc_preflight_item_done
  done 3< "$lc_batch_work/kinds" 4< "$lc_batch_work/modes" 5< "$lc_batch_work/hashes" 6>> "$lc_output"
}
# 限制单批大小，让扫描过程继续回报已核对项数，并回收本轮临时文件。
lc_manifest_bulk() (
  local lc_batch_scan="$1" lc_batch_work lc_batch_stat_arg lc_batch_stat_format lc_batch_hash lc_full
  lc_batch_work="$(mktemp -d "$lc_output.batch.XXXXXX")" || return 1
  trap 'rm -f -- "$lc_batch_work/kinds" "$lc_batch_work/files" "$lc_batch_work/modes" "$lc_batch_work/hashes"; rmdir -- "$lc_batch_work"' EXIT
  if stat -c '%a' "$lc_base" >/dev/null 2>&1; then lc_batch_stat_arg=-c; lc_batch_stat_format='%a'
  else lc_batch_stat_arg=-f; lc_batch_stat_format='%Lp'; fi
  if command -v sha256sum >/dev/null 2>&1; then lc_batch_hash=sha256sum
  elif command -v shasum >/dev/null 2>&1; then lc_batch_hash=shasum
  else lc_batch_hash=sha256; fi
  set --
  while IFS= read -r lc_full; do
    set -- "$@" "$lc_full"
    if [ "$#" -eq 64 ]; then
      lc_manifest_batch "$@" || return 1
      set --
    fi
  done < "$lc_batch_scan"
  [ "$#" -eq 0 ] || lc_manifest_batch "$@"
)
# 清单按单个文件保存内容摘要与模式；目录仅记录模式，不追踪时间戳。
lc_manifest() {
  local lc_base="$1" lc_output="$2" lc_scope="$3" lc_scan lc_full lc_rel lc_parent lc_kind lc_digest
  lc_scan="$lc_output.paths"
  : > "$lc_output" || return 1
  : > "$lc_scan" || return 1
  case "$lc_scope" in
    '.runtime .tools') set -- .runtime .tools;;
    data) set -- data;;
    runtime-selected) shift 3;;
    *) return 1;;
  esac
  for lc_rel do
    [ -n "$lc_rel" ] || continue
    if [ "$lc_scope" = runtime-selected ]; then
      case "$lc_rel" in .runtime/*) ;; *) lc_error '本轮运行资源越出 .runtime，保留原清单。'; return 1;; esac
      lc_safe_relative "$lc_rel" || { lc_error '本轮运行资源路径不安全，保留原清单。'; return 1; }
      lc_parent="$lc_rel"
      while :; do
        [ ! -L "$lc_base/$lc_parent" ] || { lc_error '本轮运行资源或祖先为符号链接，保留原清单。'; return 1; }
        case "$lc_parent" in */*) lc_parent="${lc_parent%/*}";; *) break;; esac
      done
    fi
    [ ! -L "$lc_base/$lc_rel" ] || { lc_error '受控目录为符号链接。'; return 1; }
    [ -e "$lc_base/$lc_rel" ] || continue
    [ -z "$(find "$lc_base/$lc_rel" \( -name "*$LC_NL*" -o -name "*$LC_TAB*" \) -print)" ] || { lc_error '文件名含换行或制表符，保持原状。'; return 1; }
    find "$lc_base/$lc_rel" -print >> "$lc_scan" || return 1
  done
  if [ "$lc_scope" = runtime-selected ]; then
    LC_ALL=C sort -u "$lc_scan" -o "$lc_scan" || return 1
  fi
  if [ "$lc_scope" = '.runtime .tools' ]; then
    lc_manifest_bulk "$lc_scan" || return 1
  else
    while IFS= read -r lc_full; do
      lc_rel="${lc_full#"$lc_base/"}"
      lc_safe_relative "$lc_rel" || { lc_error '发现不可安全记录的路径。'; return 1; }
      [ ! -L "$lc_full" ] || { lc_error "保留符号链接：$lc_rel"; return 1; }
      if [ -d "$lc_full" ]; then lc_kind=D; lc_digest=-
      elif [ -f "$lc_full" ]; then lc_kind=F; lc_digest="$(lc_hash "$lc_full")" || return 1
      else lc_error "保留特殊文件：$lc_rel"; return 1; fi
      printf '%s\t%s\t%s\t%s\n' "$lc_kind" "$lc_digest" "$(lc_mode "$lc_full")" "$lc_rel" >> "$lc_output" || return 1
      lc_preflight_item_done
    done < "$lc_scan"
  fi
  LC_ALL=C sort "$lc_output" -o "$lc_output" || return 1
  rm -f "$lc_scan"
}
# 复制并校验原文件，作为后续恢复依据。
lc_copy_originals() {
  local lc_kind lc_digest lc_perm lc_rel
  mkdir -p "$LC_STATE/originals" || return 1
  while IFS="$LC_TAB" read -r lc_kind lc_digest lc_perm lc_rel; do
    lc_safe_relative "$lc_rel" || return 1
    if [ "$lc_kind" = D ]; then mkdir -p "$LC_STATE/originals/$lc_rel" || return 1
    else
      mkdir -p "$(dirname -- "$LC_STATE/originals/$lc_rel")" || return 1
      cp -p "$SERVER_ROOT/$lc_rel" "$LC_STATE/originals/$lc_rel" || return 1
      [ "$(lc_hash "$LC_STATE/originals/$lc_rel")" = "$lc_digest" ] || return 1
    fi
    lc_preflight_item_done
  done < "$LC_STATE/before.tsv"
}
# 在启动后立即登记实际进程身份。
lc_record_process() {
  [ -n "${LC_STATE:-}" ] && [ -d "$LC_STATE" ] || return 1
  case "$1" in wrapper|server|tunnel|jobsim) ;; *) return 1;; esac
  case "$2" in ''|*[!0-9]*) return 1;; esac
  mkdir -p "$LC_STATE/processes" || return 1
  lc_identity "$2" > "$LC_STATE/processes/$1.identity" || return 1
  [ -s "$LC_STATE/processes/$1.identity" ] || return 1
  printf '%s\n' "$2" > "$LC_STATE/processes/$1.pid"
}
# 保存安装包版本清单，不安装或修改软件源。
lc_system_inventory() {
  local lc_inventory
  case "$1" in
    apt) lc_inventory="$(dpkg-query -W -f='${Package}\t${Version}\n')" || return 1;;
    dnf|yum) lc_inventory="$(rpm -qa --qf '%{NAME}\t%{VERSION}-%{RELEASE}\n')" || return 1;;
    apk) lc_inventory="$(apk info -v)" || return 1;;
    pkg) lc_inventory="$(pkg query '%n %v')" || return 1;;
    *) return 1;;
  esac
  printf '%s\n' "$lc_inventory" | LC_ALL=C sort
}
# 系统软件包可能被其它业务共享；留出准确原状态，反部署列明保留，绝不猜测卸载。
lc_note_external_resources() {
  printf '%s\n' "$1" > "$LC_STATE/system-manager" || return 1
  printf '%s\t%s\n' "$1" "$2" >> "$LC_STATE/external-resources.tsv" || return 1
  if [ ! -f "$LC_STATE/system-before.txt" ]; then
    lc_system_inventory "$1" > "$LC_STATE/system-before.txt" || { lc_error '无法记录系统包原状态，未开始安装。'; return 1; }
  fi
}
lc_finish_external_resources() {
  [ -f "$LC_STATE/system-manager" ] || return 0
  lc_system_inventory "$(cat "$LC_STATE/system-manager")" > "$LC_STATE/system-after.txt" || return 1
  comm -13 "$LC_STATE/system-before.txt" "$LC_STATE/system-after.txt" > "$LC_STATE/system-changed.txt"
}
# 复核旧清单时仅忽略 Finder 的普通元数据文件，仍严格核对其它资源。
lc_redeploy_matches() {
  LC_ALL=C awk -F '\t' '
    NF==4 && $1=="F" && $4 ~ /(^|\/)\.DS_Store$/ { next }
    FILENAME==ARGV[1] { expected[++count]=$0; next }
    { if ($0!=expected[++current]) different=1 }
    END { exit(different || current!=count) }
  ' "$1" "$2"
}
# 只接纳可核验的部署产物、程序与 Go 缓存，未知对象继续阻断。
lc_generated_manifest_changes() {
  : > "$3" && : > "$4" || return 1
  if [ -n "${8:-}" ]; then : > "$8" || return 1; fi
  LC_ALL=C awk -F '\t' -v changes="$3" -v missing="$4" -v check_only="${5:-0}" \
    -v moved_log="${6:-}" -v moved_qr="${7:-}" -v recovered="${8:-}" '
    function cache_row(row, fields, parts, count, name) {
      split(row,fields,"\t")
      count=split(fields[4],parts,"/")
      if (fields[1]=="D")
        return count==2 || (count==3 && parts[3] ~ /^[0-9a-f][0-9a-f]$/)
      if (fields[1]!="F") return 0
      if (count==3) return parts[3]=="README" || parts[3]=="trim.txt"
      if (count!=4 || parts[3] !~ /^[0-9a-f][0-9a-f]$/) return 0
      name=parts[4]
      return length(name)==66 && substr(name,1,64) ~ /^[0-9a-f]+$/ &&
        substr(name,65) ~ /^-[ad]$/ && substr(name,1,2)==parts[3]
    }
    # 旧模块缓存只接受空版本锁，并用该快照的锁文件证明新增或缺失目录的归属。
    function record_module_lock(side, path, digest) {
      if (digest!="e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855") return
      if (path !~ /^\.tools\/gomodcache\/cache\/download\/[a-z0-9][a-z0-9.-]*\.[a-z0-9][a-z0-9.-]*(\/([a-z0-9_.~-]|![a-z])+)*\/@v\/v(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)(-([a-z0-9-]|![a-z])+(\.([a-z0-9-]|![a-z])+)*)?(\+incompatible)?\.lock$/) return
      module_locks[side,path]="F"
      while (path!=".tools/gomodcache") {
        sub("/[^/]+$", "", path)
        module_locks[side,path]="D"
      }
    }
    function generated(path, row, fields) {
      if (row=="") return 1
      split(row,fields,"\t")
      if (path==".runtime/bin/server" || path==".runtime/bin/deployqr")
        return fields[1]=="F" && substr(previous[path],1,2)=="F\t"
      if (path==".tools/gobuildcache" || index(path,".tools/gobuildcache/")==1)
        return cache_row(row)
      return 0
    }
    function migrated_runtime(path, old_row, new_row, member) {
      if (moved_log=="" || moved_qr=="") return 0
      if (!(moved_log in previous) || !(moved_qr in previous)) return 0
      if (previous[moved_log] !~ /^F\t[0-9a-f]+\t600\t/) return 0
      if (previous[moved_qr] != "D\t-\t700\t" moved_qr) return 0
      if (new_row !~ /^F\t[0-9a-f]+\t600\t/ || (old_row!="" && old_row !~ /^F\t[0-9a-f]+\t600\t/)) return 0
      if (path==moved_log || path==moved_log ".server.log" || path==moved_log ".tunnel.log") return 1
      if (index(path,moved_qr "/")!=1) return 0
      member=substr(path,length(moved_qr)+2)
      return member ~ /^(0[12]\.(png|svg)|display\.log|index\.html)$/
    }
    function difference(path, module_lock_delta, migrated_delta) {
      if (previous[path]==current[path]) return
      migrated_delta=migrated_runtime(path,previous[path],current[path])
      module_lock_delta = (previous[path]=="" && ((2,path) in module_locks) && substr(current[path],1,1)==module_locks[2,path]) ||
        (current[path]=="" && ((1,path) in module_locks) && substr(previous[path],1,1)==module_locks[1,path])
      if (!module_lock_delta && !migrated_delta &&
          (!generated(path,previous[path]) || !generated(path,current[path]))) {
        if (++invalid<=10) print "保留未授权变化：" path > "/dev/stderr"
        return
      }
      if (previous[path]!="" && current[path]!="" && substr(previous[path],1,2)=="D\t") {
        invalid++; print "保留目录属性变化：" path > "/dev/stderr"; return
      }
      if (current[path]!="") print current[path] >> changes
      else print previous[path] >> missing
      if (migrated_delta && recovered!="") print current[path] >> recovered
    }
    NF==4 && $1=="F" && $4 ~ /(^|\/)\.DS_Store$/ { next }
    {
      if (NF!=4) { invalid++; next }
      if (($4==".tools/gobuildcache" || index($4,".tools/gobuildcache/")==1) && !cache_row($0)) {
        invalid++; print "保留非标准构建缓存对象：" $4 > "/dev/stderr"
      }
      side=(FILENAME==ARGV[1] ? 1 : 2)
      if (check_only!=1 && $1=="F" && index($4,".tools/gomodcache/cache/download/")==1)
        record_module_lock(side,$4,$2)
      if (side==1) previous[$4]=$0
      else current[$4]=$0
    }
    END {
      if (check_only==1) exit(invalid!=0)
      for (path in previous) difference(path)
      for (path in current) if (!(path in previous)) difference(path)
      exit(invalid!=0)
    }
  ' "$1" "$2"
}
# 后端目录迁移后，凭最新已退出会话的回执定位未封存的运行产物。
lc_migrated_session_paths() {
  [ "${PLATFORM_ID:-}" = MacOS ] || return 0
  case "$SERVER_ROOT" in */代码/项目代码/后端/后端代码) ;; *) return 0;; esac
  local lc_old_root lc_sessions lc_session lc_record lc_role lc_pid lc_wrapper_pid='' lc_log lc_qr lc_candidate=''
  lc_old_root="${SERVER_ROOT%/代码/项目代码/后端/后端代码}/代码/后端/后端代码"
  [ ! -e "$lc_old_root" ] && [ ! -L "$lc_old_root" ] || return 0
  [ -d "$LC_STATE/sessions" ] && [ ! -L "$LC_STATE/sessions" ] && [ ! -L "$LC_STATE/processes" ] || return 0
  for lc_role in wrapper guard; do
    for lc_record in "$LC_STATE/processes/$lc_role.pid" "$LC_STATE/processes/$lc_role.identity"; do
      [ -f "$lc_record" ] && [ ! -L "$lc_record" ] && [ -s "$lc_record" ] || return 0
    done
    lc_pid="$(cat "$LC_STATE/processes/$lc_role.pid")" || return 0
    case "$lc_pid" in ''|0*|1|*[!0-9]*) return 0;; esac
    [ -z "$(lc_identity "$lc_pid" || true)" ] || return 0
    if [ "$lc_role" = wrapper ]; then lc_wrapper_pid="$lc_pid"; fi
  done
  lc_sessions="$(find "$LC_STATE/sessions" -mindepth 1 -maxdepth 1 -type d -name 'session.??????' -print)" || return 0
  [ -n "$lc_sessions" ] || return 0
  while IFS= read -r lc_session; do
    case "$lc_session" in "$LC_STATE"/sessions/session.[A-Za-z0-9][A-Za-z0-9][A-Za-z0-9][A-Za-z0-9][A-Za-z0-9][A-Za-z0-9]) ;; *) continue;; esac
    [ -d "$lc_session" ] && [ ! -L "$lc_session" ] || continue
    [ ! -e "$lc_session/closed" ] && [ ! -L "$lc_session/closed" ] || continue
    for lc_record in stopping wrapper.pid wrapper.identity guard.pid guard.identity log-path qr-path qr-bin; do
      [ -f "$lc_session/$lc_record" ] && [ ! -L "$lc_session/$lc_record" ] || continue 2
    done
    for lc_record in wrapper.pid wrapper.identity guard.pid guard.identity; do
      cmp -s "$lc_session/$lc_record" "$LC_STATE/processes/$lc_record" || continue 2
    done
    lc_log="$(cat "$lc_session/log-path")" && lc_qr="$(cat "$lc_session/qr-path")" || continue
    [ "$(cat "$lc_session/qr-bin")" = "$lc_old_root/.runtime/bin/deployqr" ] || continue
    case "$lc_log" in "$lc_old_root"/.runtime/logs/*) ;; *) continue;; esac
    case "$lc_qr" in "$lc_old_root"/.runtime/access-qr.*) ;; *) continue;; esac
    lc_log="${lc_log#"$lc_old_root/"}"
    lc_qr="${lc_qr#"$lc_old_root/"}"
    lc_safe_relative "$lc_log" && lc_safe_relative "$lc_qr" || continue
    printf '%s\n' "$lc_log" | LC_ALL=C grep -Eq "^\.runtime/logs/deploy-[0-9]{8}-[0-9]{6}-$lc_wrapper_pid\.log$" || continue
    printf '%s\n' "$lc_qr" | LC_ALL=C grep -Eq '^\.runtime/access-qr\.[A-Za-z0-9]{6}$' || continue
    [ -z "$lc_candidate" ] || return 0
    lc_candidate="$lc_log$LC_TAB$lc_qr"
  done <<EOF
$lc_sessions
EOF
  [ -z "$lc_candidate" ] || printf '%s\n' "$lc_candidate"
}
# 重建前校验并保留变化生成物，不覆盖最初原点或任何历史备份。
lc_redeploy_generated_resources() {
  local lc_archive lc_kind lc_digest lc_perm lc_rel lc_parent
  local lc_migrated_paths lc_migrated_log='' lc_migrated_qr='' lc_recovered=''
  lc_migrated_paths="$(lc_migrated_session_paths)" || return 1
  if [ -n "$lc_migrated_paths" ]; then
    lc_migrated_log="${lc_migrated_paths%%"$LC_TAB"*}"
    lc_migrated_qr="${lc_migrated_paths#*"$LC_TAB"}"
    lc_recovered="$LC_STATE/redeploy-recovered.tsv"
  fi
  lc_generated_manifest_changes "$LC_STATE/after.tsv" "$LC_STATE/redeploy-check.tsv" \
    "$LC_STATE/redeploy-changes.tsv" "$LC_STATE/redeploy-missing.tsv" 0 \
    "$lc_migrated_log" "$lc_migrated_qr" "$lc_recovered" || return 1
  [ -s "$LC_STATE/redeploy-changes.tsv" ] || [ -s "$LC_STATE/redeploy-missing.tsv" ] || return 0
  [ ! -L "$LC_STATE/redeploy-backups" ] || { lc_message '生成物备份目录为链接，未继续部署。'; return 1; }
  mkdir -p "$LC_STATE/redeploy-backups" || return 1
  lc_archive="$(mktemp -d "$LC_STATE/redeploy-backups/redeploy.XXXXXX")" || return 1
  cp -p "$LC_STATE/after.tsv" "$lc_archive/previous-after.tsv" && \
    cp -p "$LC_STATE/redeploy-check.tsv" "$lc_archive/current.tsv" && \
    cp -p "$LC_STATE/redeploy-changes.tsv" "$lc_archive/changes.tsv" && \
    cp -p "$LC_STATE/redeploy-missing.tsv" "$lc_archive/missing.tsv" || return 1
  mkdir "$lc_archive/files" || return 1
  while IFS="$LC_TAB" read -r lc_kind lc_digest lc_perm lc_rel; do
    lc_safe_relative "$lc_rel" || return 1
    lc_parent="$lc_rel"
    while :; do
      [ ! -L "$SERVER_ROOT/$lc_parent" ] || return 1
      case "$lc_parent" in */*) lc_parent="${lc_parent%/*}";; *) break;; esac
    done
    if [ "$lc_kind" = D ]; then
      [ -d "$SERVER_ROOT/$lc_rel" ] && [ "$(lc_mode "$SERVER_ROOT/$lc_rel")" = "$lc_perm" ] || return 1
      mkdir -p "$lc_archive/files/$lc_rel" || return 1
    else
      [ -f "$SERVER_ROOT/$lc_rel" ] || return 1
      mkdir -p "$(dirname -- "$lc_archive/files/$lc_rel")" || return 1
      cp -p "$SERVER_ROOT/$lc_rel" "$lc_archive/files/$lc_rel" || return 1
      [ "$(lc_hash "$lc_archive/files/$lc_rel")" = "$lc_digest" ] && \
        [ "$(lc_mode "$lc_archive/files/$lc_rel")" = "$lc_perm" ] && \
        [ "$(lc_hash "$SERVER_ROOT/$lc_rel")" = "$lc_digest" ] && \
        [ "$(lc_mode "$SERVER_ROOT/$lc_rel")" = "$lc_perm" ] || return 1
    fi
    lc_preflight_item_done
  done < "$lc_archive/changes.tsv"
  while IFS="$LC_TAB" read -r lc_kind lc_digest lc_perm lc_rel; do
    [ ! -e "$SERVER_ROOT/$lc_rel" ] && [ ! -L "$SERVER_ROOT/$lc_rel" ] || return 1
    lc_preflight_item_done
  done < "$lc_archive/missing.tsv"
  cmp -s "$LC_STATE/after.tsv" "$lc_archive/previous-after.tsv" && \
    cmp -s "$LC_STATE/redeploy-check.tsv" "$lc_archive/current.tsv" || return 1
  printf 'verified\n' > "$lc_archive/verified" || return 1
  if [ -n "$lc_recovered" ] && [ -s "$lc_recovered" ]; then
    # 只补记已备份的旧会话文件，避免本轮在新封存前取消时丢失旧回执资格。
    cp -p "$lc_recovered" "$lc_archive/recovered.tsv" || return 1
    LC_ALL=C awk -F '\t' '
      FILENAME==ARGV[1] { recovered[$4]=$0; next }
      !($4 in recovered) { print }
      END { for (path in recovered) print recovered[path] }
    ' "$lc_archive/recovered.tsv" "$lc_archive/previous-after.tsv" > "$lc_archive/recovered-after.tsv.next" || return 1
    LC_ALL=C sort -o "$lc_archive/recovered-after.tsv.next" "$lc_archive/recovered-after.tsv.next" && \
      mv -f "$lc_archive/recovered-after.tsv.next" "$LC_STATE/after.tsv" || return 1
  fi
  lc_message --success "已校验生成物变更；备份及缺失清单：$lc_archive。"
}
# 重新核对旧清单，避免把两轮部署之间的外部变更认作本轮新建。
lc_check_redeploy_resources() {
  lc_manifest "$SERVER_ROOT" "$LC_STATE/redeploy-check.tsv" '.runtime .tools' || return 1
  if lc_redeploy_matches "$LC_STATE/after.tsv" "$LC_STATE/redeploy-check.tsv"; then return 0; fi
  if lc_run_stage '部署预检' '校验并备份生成物变化' lc_redeploy_generated_resources; then return 0; fi
  lc_message "部署前检查未通过：受管资源与上次部署清单不一致；请核对 $LC_STATE/after.tsv 与 $LC_STATE/redeploy-check.tsv。"
  return 1
}
# 在首次资源写入前保存原点并拒绝覆盖不可信旧现场。
lc_begin() {
  LC_BEGIN_REJECTED=1
  lc_context && lc_acquire_lock || return 1
  umask 077
  mkdir -p "$LC_STATE" || return 1
  if [ -f "$LC_STATE/completed" ]; then
    lc_error '上一轮已反部署；恢复审计仍保留。请将 .deployment-state 归档后再部署。'; return 1
  fi
  if [ ! -f "$LC_STATE/before.tsv" ]; then
    [ ! -e "$LC_ROOT/owner" ] || { lc_error '归属已登记但原始清单缺失。'; return 1; }
    lc_run_stage '部署预检' '扫描部署原点' lc_manifest "$SERVER_ROOT" "$LC_STATE/before.tsv.next" '.runtime .tools' || return 1
    lc_generated_manifest_changes "$LC_STATE/before.tsv.next" /dev/null /dev/null /dev/null 1 || return 1
    LC_BEGIN_REJECTED=0
    mv "$LC_STATE/before.tsv.next" "$LC_STATE/before.tsv" || return 1
    lc_run_stage '部署预检' '保存并核对部署原件' lc_copy_originals || return 1
    [ ! -d "$SERVER_ROOT/data" ] || printf 'data\n' > "$LC_STATE/preexisting-data"
    printf 'posix\n' > "$LC_ROOT/owner" || return 1
    printf '%s\n' "${PLATFORM_ID:-Unix}" > "$LC_STATE/platform"
  elif [ -f "$LC_STATE/after.tsv" ]; then
    lc_run_stage '部署预检' '核对上次部署资源' lc_check_redeploy_resources || return 1
  else
    lc_error '上一轮部署未封口，保留资源并请使用反部署检查。'; return 1
  fi
  lc_record_process wrapper "$$" || return 1
  LC_BEGIN_REJECTED=0
}
# 写入已核对的工程内清单及就绪状态。
lc_checkpoint_resources() {
  lc_manifest "$SERVER_ROOT" "$LC_STATE/after.tsv.next" '.runtime .tools' || return 1
  lc_generated_manifest_changes "$LC_STATE/after.tsv.next" /dev/null /dev/null /dev/null 1 || return 1
  mv "$LC_STATE/after.tsv.next" "$LC_STATE/after.tsv" || return 1
  printf 'ready\n' > "$LC_STATE/status"
}
# 在运行服务前封口配置、程序与工具的实际后态。
lc_checkpoint() {
  [ "${LC_LOCK_HELD:-0}" = 1 ] || return 1
  lc_run_stage '资源封存' '封存工程内资源' lc_checkpoint_resources
}
# 封存失败现场和本轮日志后释放锁。
lc_finalize() {
  [ "${ZSH_SUBSHELL:-0}" = 0 ] || return 0
  [ "${BASHPID:-$$}" = "${LC_LOCK_SHELL_PID:-${BASHPID:-$$}}" ] || return 0
  [ "${LC_LOCK_HELD:-0}" = 1 ] || return 0
  [ "${LC_BEGIN_REJECTED:-0}" != 1 ] || { lc_release_lock; return $?; }
  local lc_final_code=0
  lc_cache_seal || lc_final_code=1
  lc_finish_external_resources || lc_final_code=1
  lc_finalize_resources || lc_final_code=1
  lc_release_lock || lc_final_code=1
  return "$lc_final_code"
}
# 封存与解锁分开，记录失败仍须释放本进程的操作锁。
lc_finalize_resources() {
  [ "${LC_BEGIN_REJECTED:-0}" != 1 ] || return 0
  if [ ! -f "$LC_STATE/after.tsv" ] && [ -f "$LC_STATE/before.tsv" ] && [ -f "$LC_ROOT/owner" ]; then
    lc_checkpoint || return 1
  fi
  # 运行期仅更新本次日志与独占二维码目录；SDK、配置与程序的封口摘要不重算。
  if [ -f "$LC_STATE/after.tsv" ] && [ -n "${LOG_FILE:-}" ]; then
    lc_log_rel="${LOG_FILE#"$SERVER_ROOT/"}"
    lc_quick_rel="${quick_config:-}"
    lc_quick_rel="${lc_quick_rel#"$SERVER_ROOT/"}"
    lc_qr_rel="${QR_OUTPUT:-}"
    lc_qr_rel="${lc_qr_rel#"$SERVER_ROOT/"}"
    lc_manifest "$SERVER_ROOT" "$LC_STATE/finalize.tsv" runtime-selected \
      "$lc_log_rel" "$lc_log_rel.server.log" "$lc_log_rel.tunnel.log" \
      "$lc_quick_rel" "$lc_qr_rel" || return 1
    awk -F '\t' -v log_path="$lc_log_rel" -v quick="$lc_quick_rel" -v qr="$lc_qr_rel" 'function owned() { return $4==log_path || $4==log_path ".server.log" || $4==log_path ".tunnel.log" || (quick!="" && $4==quick) || (qr!="" && ($4==qr || index($4,qr "/")==1)) } FILENAME==ARGV[1] { if (owned()) next; print; next } owned() {print}' "$LC_STATE/after.tsv" "$LC_STATE/finalize.tsv" | LC_ALL=C sort > "$LC_STATE/after.tsv.next" || return 1
    mv "$LC_STATE/after.tsv.next" "$LC_STATE/after.tsv" || return 1
  fi
  return 0
}
# 旧部署没有完整归属证据时保持全部现场。
lc_validate_owner() {
  lc_context || return 1
  [ -f "$LC_ROOT/owner" ] && [ -f "$LC_STATE/before.tsv" ] && [ -f "$LC_STATE/after.tsv" ] || {
    lc_error '没有完整部署前后归属记录；旧部署、系统依赖与业务数据全部保留。'; return 1;
  }
}
# 只停止仍与登记身份完全匹配的本次进程。
lc_stop_recorded() {
  local lc_role lc_pid lc_now lc_saved lc_count
  for lc_role in wrapper server tunnel jobsim; do
    [ -f "$LC_STATE/processes/$lc_role.pid" ] || continue
    lc_pid="$(cat "$LC_STATE/processes/$lc_role.pid")"
    case "$lc_pid" in ''|*[!0-9]*) lc_error '进程记录PID无效。'; return 1;; esac
    [ "$lc_pid" != "$$" ] || continue
    lc_now="$(lc_identity "$lc_pid" || true)"
    [ -n "$lc_now" ] || continue
    lc_saved="$(cat "$LC_STATE/processes/$lc_role.identity")"
    lc_identity_matches "$lc_pid" "$lc_saved" "$lc_now" || { lc_error "PID已复用或身份变化，保留进程：$lc_role"; return 1; }
    [ "$(lc_identity "$lc_pid" || true)" = "$lc_now" ] || return 1
    kill -TERM "$lc_pid" || return 1
    lc_count=0
    while [ "$(lc_identity "$lc_pid" || true)" = "$lc_now" ] && [ "$lc_count" -lt 10 ]; do sleep 1; lc_count=$((lc_count+1)); done
    [ "$(lc_identity "$lc_pid" || true)" != "$lc_now" ] || { lc_error "进程未退出：$lc_role"; return 1; }
  done
}
# 隔离fzf的宿主默认参数，菜单仅接受明确ID。
lc_pick() {
  FZF_DEFAULT_COMMAND= FZF_DEFAULT_OPTS= FZF_DEFAULT_OPTS_FILE= "$LC_FZF" --height=45% --layout=reverse --border --no-multi --delimiter="$LC_TAB" --with-nth=2 --accept-nth=1 --prompt="$1" --header='方向键/Tab选择，回车确认；Esc取消'
}
# 复用本系统已有健康选择器，反部署不下载工具。
lc_find_fzf() {
  if [ -n "${ZSH_VERSION:-}" ]; then setopt local_options no_nomatch; fi
  LC_FZF="${FZF_BIN:-}"
  if [ -z "$LC_FZF" ]; then LC_FZF="$(command -v fzf 2>/dev/null || true)"; fi
  if [ -z "$LC_FZF" ]; then
    for lc_candidate in "$SERVER_ROOT"/.tools/deploy-fzf-*/fzf; do
      [ -x "$lc_candidate" ] || continue
      [ -z "$LC_FZF" ] || { lc_error '找到多份fzf，请用FZF_BIN指定本系统健康工具。'; return 1; }
      LC_FZF="$lc_candidate"
    done
  fi
  if [ -z "$LC_FZF" ] && [ -f "$LC_STATE/cache-origin/root" ] && [ -f "$LC_STATE/cache-origin/after.tsv" ]; then
    lc_cache_root || return 1
    [ "$(cat "$LC_STATE/cache-origin/root")" = "$LC_CACHE_ROOT" ] || return 1
    local lc_relative lc_expected
    for lc_candidate in "$LC_CACHE_ROOT"/.tools/fzf/*/*/fzf; do
      [ -f "$lc_candidate" ] && [ -x "$lc_candidate" ] && [ ! -L "$lc_candidate" ] || continue
      lc_relative="${lc_candidate#"$LC_CACHE_ROOT"/}"
      lc_expected="$(awk -F "$LC_TAB" -v path="$lc_relative" '$1=="F" && $4==path {print $2}' "$LC_STATE/cache-origin/after.tsv")"
      [ -n "$lc_expected" ] && [ "$(lc_hash "$lc_candidate")" = "$lc_expected" ] || continue
      if FZF_DEFAULT_COMMAND= FZF_DEFAULT_OPTS= FZF_DEFAULT_OPTS_FILE= "$lc_candidate" --help 2>/dev/null | grep -- '--accept-nth' >/dev/null; then LC_FZF="$lc_candidate"; break; fi
    done
  fi
  [ -n "$LC_FZF" ] && [ -x "$LC_FZF" ] || { lc_error '缺少健康fzf；未安装工具或删除数据。'; return 1; }
  FZF_DEFAULT_COMMAND= FZF_DEFAULT_OPTS= FZF_DEFAULT_OPTS_FILE= "$LC_FZF" --help 2>/dev/null | grep -- '--accept-nth' >/dev/null || { lc_error 'fzf不支持当前选择协议。'; return 1; }
}
# 以持久事务阶段保护备份、移动、复核与可重试清源。
lc_backup_and_clear_data() {
  local lc_choice="$1" lc_backup_parent lc_stage lc_phase lc_row
  # 外部数据库暂不自动处理；避免把本地文件打包误报成数据库备份。
  if [ -f "$SERVER_ROOT/.runtime/config.env" ] && sed -n 's/^DATABASE_URL=//p' "$SERVER_ROOT/.runtime/config.env" | grep -v '^$' >/dev/null; then
    lc_error '配置使用外部数据库，尚无对应数据库维护凭据与恢复证据；数据库、文件和资源全部保留。'; return 1
  fi
  [ ! -e "$SERVER_ROOT/data/.server-lock" ] || { lc_error 'data仍有服务锁，保留数据；请先按后端锁诊断确认实例已退出。'; return 1; }
  if [ -e "$SERVER_ROOT/data/.server-guard" ]; then
    command -v lsof >/dev/null 2>&1 || { lc_error '缺少lsof，不能核验文件存储系统锁；保留数据。'; return 1; }
    [ -z "$(lsof -t "$SERVER_ROOT/data/.server-guard" 2>/dev/null)" ] || { lc_error '仍有进程持有文件存储系统锁，保留数据。'; return 1; }
  fi
  lc_backup_parent="$(dirname -- "$SERVER_ROOT")/反部署备份"
  [ ! -L "$lc_backup_parent" ] || { lc_error '备份目录为符号链接。'; return 1; }
  mkdir -p "$lc_backup_parent" || return 1
  if [ -f "$LC_STATE/data-pending" ]; then
    lc_stage="$(cat "$LC_STATE/data-pending")"
    case "$lc_stage" in "$lc_backup_parent"/知序-*) ;; *) lc_error '数据重试记录不在备份范围。'; return 1;; esac
    [ -d "$lc_stage" ] && [ ! -L "$lc_stage" ] && [ -f "$lc_stage/data-manifest.tsv" ] || { lc_error '数据重试记录不完整，保留现场。'; return 1; }
    [ "$(cat "$lc_stage/mode")" = "$lc_choice" ] || { lc_error '已有数据处理事务，必须沿用原备份/清零选择。'; return 1; }
  else
    lc_manifest "$SERVER_ROOT" "$LC_STATE/data-confirmed.tsv" 'data' || return 1
    lc_stage="$(mktemp -d "$lc_backup_parent/知序-$(date '+%Y%m%d-%H%M%S').XXXXXX")" || return 1
    chmod 700 "$lc_stage" || return 1
    cp "$LC_STATE/data-confirmed.tsv" "$lc_stage/data-manifest.tsv" || return 1
    printf '%s\n' "$lc_choice" > "$lc_stage/mode" || return 1
    if [ -f "$SERVER_ROOT/.runtime/config.env" ]; then lc_hash "$SERVER_ROOT/.runtime/config.env" > "$lc_stage/config-hash" || return 1; fi
    printf 'captured\n' > "$lc_stage/phase" || return 1
    # 写在任何移动/删除之前，中断后只继续同一个快照，不重新备份后清零。
    printf '%s\n' "$lc_stage" > "$LC_STATE/data-pending" || return 1
  fi
  LC_BACKUP="$lc_stage"
  lc_phase="$(cat "$lc_stage/phase")"
  case "$lc_phase" in captured|verified|moved|clearing|cleared) ;; *) lc_error '数据事务阶段不明。'; return 1;; esac
  if [ "$lc_phase" = captured ]; then
    lc_manifest "$SERVER_ROOT" "$LC_STATE/data-current.tsv" 'data' || return 1
    cmp -s "$lc_stage/data-manifest.tsv" "$LC_STATE/data-current.tsv" || { lc_error '源数据偏离原确认快照；保留源与原备份。'; return 1; }
    if [ "$lc_choice" = backup ]; then
      if [ -d "$SERVER_ROOT/data" ] && [ ! -d "$lc_stage/data" ]; then cp -pR "$SERVER_ROOT/data" "$lc_stage/data" || return 1; fi
      if [ -f "$SERVER_ROOT/.runtime/config.env" ] && [ ! -f "$lc_stage/config.env" ]; then cp -p "$SERVER_ROOT/.runtime/config.env" "$lc_stage/config.env" || return 1; fi
      lc_manifest "$lc_stage" "$lc_stage/verified.tsv" 'data' || return 1
      cmp -s "$lc_stage/data-manifest.tsv" "$lc_stage/verified.tsv" || { lc_error '备份校验失败，原数据和原备份全部保留。'; return 1; }
      if [ -f "$lc_stage/config-hash" ]; then
        [ -f "$lc_stage/config.env" ] && [ "$(lc_hash "$lc_stage/config.env")" = "$(cat "$lc_stage/config-hash")" ] || { lc_error '配置备份校验失败。'; return 1; }
      fi
    fi
    printf 'verified\n' > "$lc_stage/phase" || return 1
    lc_phase=verified
  fi
  # 移动已发生而阶段写入被中断时，复用原隔离路径。
  if [ -d "$lc_stage/check-tree/data" ] && [ "$lc_phase" = verified ]; then lc_phase=moved; fi
  if [ "$lc_phase" = verified ]; then
    lc_manifest "$SERVER_ROOT" "$LC_STATE/data-current.tsv" 'data' || return 1
    cmp -s "$lc_stage/data-manifest.tsv" "$LC_STATE/data-current.tsv" || { lc_error '源数据偏离确认快照；保留源与原备份，不重新备份后清零。'; return 1; }
    if [ -f "$lc_stage/config-hash" ]; then
      [ -f "$SERVER_ROOT/.runtime/config.env" ] && [ "$(lc_hash "$SERVER_ROOT/.runtime/config.env")" = "$(cat "$lc_stage/config-hash")" ] || { lc_error '配置已偏离确认快照。'; return 1; }
    fi
    mkdir -p "$lc_stage/check-tree" || return 1
    if [ -d "$SERVER_ROOT/data" ]; then mv "$SERVER_ROOT/data" "$lc_stage/check-tree/data" || return 1; fi
    printf 'moved\n' > "$lc_stage/phase" || return 1
    lc_phase=moved
  fi
  [ ! -e "$SERVER_ROOT/data" ] || { lc_error '清理期间原数据路径被重新创建，保留并停止。'; return 1; }
  if [ "$lc_phase" = moved ]; then
    lc_manifest "$lc_stage/check-tree" "$lc_stage/moved.tsv" 'data' || return 1
    cmp -s "$lc_stage/data-manifest.tsv" "$lc_stage/moved.tsv" || { lc_error "移动后快照变化，源在隔离目录原样保留：$lc_stage/check-tree/data"; return 1; }
    printf 'clearing\n' > "$lc_stage/phase" || return 1
    lc_phase=clearing
  fi
  if [ "$lc_phase" = clearing ]; then
    lc_manifest "$lc_stage/check-tree" "$lc_stage/remaining.tsv" 'data' || return 1
    while IFS= read -r lc_row; do
      grep -Fx -- "$lc_row" "$lc_stage/data-manifest.tsv" >/dev/null || { lc_error '隔离源出现后续变更；停止删除并保留。'; return 1; }
    done < "$lc_stage/remaining.tsv"
    if [ -d "$lc_stage/check-tree/data" ]; then
      find "$lc_stage/check-tree/data" -depth -type f -exec rm -f -- {} + || return 1
      find "$lc_stage/check-tree/data" -depth -type d -exec rmdir -- {} + || return 1
    fi
    printf 'cleared\n' > "$lc_stage/phase" || return 1
  fi
  printf '%s\n' "$lc_stage" > "$LC_STATE/data-destination"
  printf 'cleared\n' > "$LC_STATE/data-completed"
  lc_message --success "数据处理完成；恢复包/审计：$lc_stage"
}
# 按前后摘要逐项恢复，保留共享或后续变更。
lc_restore_resources() {
  local lc_kind lc_digest lc_perm lc_rel lc_current lc_before lc_bkind lc_bdigest lc_bperm lc_brel lc_conflicts=0
  lc_manifest "$SERVER_ROOT" "$LC_STATE/current.tsv" '.runtime .tools' || return 1
  while IFS="$LC_TAB" read -r lc_kind lc_digest lc_perm lc_rel; do
    if ! awk -F '\t' -v p="$lc_rel" '$4==p {found=1} END {exit !found}' "$LC_STATE/after.tsv"; then
      lc_message "保留封口后新增/共享对象：$lc_rel"; lc_conflicts=1
    fi
  done < "$LC_STATE/current.tsv"
  # 部署删除过的原对象也有恢复依据；当前仍缺失时恢复，后来新建的同名对象保留。
  while IFS="$LC_TAB" read -r lc_kind lc_digest lc_perm lc_rel; do
    lc_safe_relative "$lc_rel" || return 1
    if ! awk -F '\t' -v p="$lc_rel" '$4==p {found=1} END {exit !found}' "$LC_STATE/after.tsv"; then
      if [ -e "$SERVER_ROOT/$lc_rel" ] || [ -L "$SERVER_ROOT/$lc_rel" ]; then
        lc_current=''
        if [ -f "$SERVER_ROOT/$lc_rel" ] && [ ! -L "$SERVER_ROOT/$lc_rel" ]; then
          lc_current="$(printf 'F\t%s\t%s\t%s' "$(lc_hash "$SERVER_ROOT/$lc_rel")" "$(lc_mode "$SERVER_ROOT/$lc_rel")" "$lc_rel")"
        elif [ -d "$SERVER_ROOT/$lc_rel" ] && [ ! -L "$SERVER_ROOT/$lc_rel" ]; then
          lc_current="$(printf 'D\t-\t%s\t%s' "$(lc_mode "$SERVER_ROOT/$lc_rel")" "$lc_rel")"
        fi
        [ "$lc_current" != "$(printf '%s\t%s\t%s\t%s' "$lc_kind" "$lc_digest" "$lc_perm" "$lc_rel")" ] || continue
        lc_message "保留删除后重新创建的对象：$lc_rel"; lc_conflicts=1; continue
      fi
      if [ "$lc_kind" = D ]; then mkdir -p "$SERVER_ROOT/$lc_rel" && chmod "$lc_perm" "$SERVER_ROOT/$lc_rel" || return 1
      else
        [ -f "$LC_STATE/originals/$lc_rel" ] && [ ! -L "$LC_STATE/originals/$lc_rel" ] && [ "$(lc_hash "$LC_STATE/originals/$lc_rel")" = "$lc_digest" ] || { lc_error '被删除原对象的恢复副本无效。'; return 1; }
        cp -p "$LC_STATE/originals/$lc_rel" "$SERVER_ROOT/$lc_rel" || return 1
      fi
    fi
  done < "$LC_STATE/before.tsv"
  while IFS="$LC_TAB" read -r lc_kind lc_digest lc_perm lc_rel; do
    lc_safe_relative "$lc_rel" || return 1
    [ "$lc_kind" = F ] || continue
    lc_before="$(awk -F '\t' -v p="$lc_rel" '$4==p {print}' "$LC_STATE/before.tsv")"
    lc_current=''
    if [ -f "$SERVER_ROOT/$lc_rel" ] && [ ! -L "$SERVER_ROOT/$lc_rel" ]; then
      lc_current="$(printf 'F\t%s\t%s\t%s' "$(lc_hash "$SERVER_ROOT/$lc_rel")" "$(lc_mode "$SERVER_ROOT/$lc_rel")" "$lc_rel")"
    elif [ -e "$SERVER_ROOT/$lc_rel" ] || [ -L "$SERVER_ROOT/$lc_rel" ]; then lc_current=conflict; fi
    # 未变化的旧资源保留；已恢复项允许重试。
    [ "$lc_before" != "$(printf '%s\t%s\t%s\t%s' "$lc_kind" "$lc_digest" "$lc_perm" "$lc_rel")" ] || continue
    [ -z "$lc_before" ] || [ "$lc_current" != "$lc_before" ] || continue
    if [ -z "$lc_before" ] && [ -z "$lc_current" ]; then continue; fi
    if [ "$lc_current" != "$(printf '%s\t%s\t%s\t%s' "$lc_kind" "$lc_digest" "$lc_perm" "$lc_rel")" ]; then
      lc_message "保留后续变更/共享对象：$lc_rel"; lc_conflicts=1; continue
    fi
    if [ -z "$lc_before" ]; then rm -f -- "$SERVER_ROOT/$lc_rel" || return 1
    else
      IFS="$LC_TAB" read -r lc_bkind lc_bdigest lc_bperm lc_brel <<EOF
$lc_before
EOF
      [ "$lc_bkind" = F ] && [ -f "$LC_STATE/originals/$lc_rel" ] && [ ! -L "$LC_STATE/originals/$lc_rel" ] && [ "$(lc_hash "$LC_STATE/originals/$lc_rel")" = "$lc_bdigest" ] || { lc_error '原始恢复副本校验失败。'; return 1; }
      cp -p "$LC_STATE/originals/$lc_rel" "$SERVER_ROOT/$lc_rel" || return 1
      [ "$(lc_hash "$SERVER_ROOT/$lc_rel")" = "$lc_bdigest" ] || return 1
    fi
  done < "$LC_STATE/after.tsv"
  # 新目录只在空目录时回收；未知文件和共享内容自然阻止rmdir。
  awk -F '\t' '$1=="D" { print $4 }' "$LC_STATE/after.tsv" | LC_ALL=C sort -r > "$LC_STATE/directories.txt"
  while IFS= read -r lc_rel; do
    lc_safe_relative "$lc_rel" || return 1
    [ -d "$SERVER_ROOT/$lc_rel" ] || continue
    if ! awk -F '\t' -v p="$lc_rel" '$4==p {found=1} END {exit !found}' "$LC_STATE/before.tsv"; then
      rmdir "$SERVER_ROOT/$lc_rel" 2>/dev/null || { lc_message "保留非空/共享目录：$lc_rel"; lc_conflicts=1; }
    fi
  done < "$LC_STATE/directories.txt"
  lc_manifest "$SERVER_ROOT" "$LC_STATE/restored.tsv" '.runtime .tools' || return 1
  cmp -s "$LC_STATE/before.tsv" "$LC_STATE/restored.tsv" || { lc_message '当前资源与部署原点仍有差异，清单已保留。'; lc_conflicts=1; }
  if [ -f "$LC_STATE/external-resources.tsv" ]; then
    lc_message '保留部署时由系统包管理器处理的共享依赖；原状态、实际包变化和来源见恢复记录，系统环境未完全还原。'
    lc_conflicts=1
  fi
  [ "$lc_conflicts" = 0 ] || { lc_error '部分资源已恢复，仍有保留项；请核对清单后重试。'; return 1; }
}
# 先展示固定自述，颜色仅用于终端并保留纯文本降级。
lc_show_intro() {
  local lc_color=0
  if [ -t 1 ] && [ "${TERM:-dumb}" != dumb ] && [ -z "${NO_COLOR+x}" ] && [ "${PLAIN_OUTPUT:-0}" != 1 ]; then lc_color=1; fi
  [ "$lc_color" = 0 ] || printf '\033[1;31m'
  printf '知序服务｜%s 反部署\n' "${PLATFORM_ID:-Unix}"
  [ "$lc_color" = 0 ] || printf '\033[0;34m'
  printf '%s\n' '1、按部署前后清单恢复程序、配置及本项目专属缓存；外部数据库和系统共享依赖不自动删除。' '2、反部署可先使用独立归零入口处理数据库；跳过时保留业务数据。Esc / Ctrl+C取消。' '3、危险确认前不写业务；确认后审计见后端 .deployment-state/posix/operations.log。' '4、恢复记录与数据库处理结果见 .deployment-state/posix/。' '当前仅有语法与隔离验证，目标系统原生验收分别记录。'
  [ "$lc_color" = 0 ] || printf '\033[0m'
}
# 编排只读检查、双重确认、数据处理和资源恢复。
lc_undeploy_main() {
  lc_show_intro
  lc_context || return 1
  case "${1:-}" in
    --check|--plan) [ $# = 1 ] || return 2; lc_validate_owner || return 1; lc_message '检查通过；未写入、停止进程或删除。'; return 0;;
    '') [ $# = 0 ] || return 2;;
    *) lc_error '只接受 --check / --plan 或无参数。'; return 2;;
  esac
  [ -t 0 ] || { lc_error '请在交互终端运行。'; return 1; }
  jobs_prompt_output printf '已了解范围，回车继续；其它输入取消：' >&2
  IFS= read -r lc_intro || return 130
  [ -z "$lc_intro" ] || return 130
  lc_validate_owner || return 1
  if [ -f "$LC_STATE/completed" ]; then lc_message '反部署已完成；审计与恢复副本仍保留，无重复删除。'; return 0; fi
  lc_find_fzf || return 1
  local reset_requested=0 choice_status reset_entry="$DEPLOY_ROOT/公共组件/数据库数据归零/启动.sh"
  if [ ! -f "$LC_STATE/data-completed" ]; then
    [ ! -e "$LC_STATE/data-pending" ] || { lc_error '上一轮的数据事务未完成；请按旧收据恢复或核对，当前入口保留现场。'; return 1; }
    if /bin/sh "$reset_entry" --ask-undeploy; then
      reset_requested=1
    else
      choice_status=$?
      [ "$choice_status" = 3 ] || return "$choice_status"
    fi
  fi
  lc_message "准确数据范围：$SERVER_ROOT/data；配置：$SERVER_ROOT/.runtime/config.env"
  if [ -f "$LC_STATE/cache-origin/root" ]; then lc_message "外置专属依赖范围：$(cat "$LC_STATE/cache-origin/root")/.tools 与 .runtime；仅按子收据精确恢复。"; fi
  lc_message '仅回收清单归属资源，原有与共享环境保留。'
  lc_confirm="$(printf 'cancel\t取消（默认）\napply\t确认反部署\n' | lc_pick '危险操作确认 > ')" || return 130
  [ "$lc_confirm" = apply ] || return 130
  jobs_prompt_output printf '直接回车复核授权并执行；其它输入取消：' >&2
  IFS= read -r lc_authorization || return 130
  [ -z "$lc_authorization" ] || return 130
  lc_stop_recorded || return 1
  lc_acquire_lock || return 1
  LC_AUDIT_ACTIVE=1
  umask 077
  lc_message "确认反部署；请求归零=$reset_requested；资源原点=$LC_STATE；PID按已登记身份核验。"
  trap 'lc_release_lock' EXIT
  trap 'lc_release_lock; exit 130' INT TERM HUP
  if [ -f "$LC_STATE/completed" ]; then return 0; fi
  if [ ! -f "$LC_STATE/data-completed" ]; then
    if [ "$reset_requested" = 1 ]; then
      local reset_config="$SERVER_ROOT/.runtime/config.env" reset_config_hash
      reset_config_hash="$(awk -F '\t' '$1=="F" && $4==".runtime/config.env" {print $2}' "$LC_STATE/after.tsv")" || return 1
      if [ -n "$reset_config_hash" ]; then
        [ -f "$reset_config" ] && [ ! -L "$reset_config" ] && [ "$(lc_hash "$reset_config")" = "$reset_config_hash" ] || {
          lc_error '部署配置偏离已确认原点，未执行归零。'; return 1;
        }
      elif [ -e "$reset_config" ] || [ -L "$reset_config" ]; then
        lc_error '部署配置未登记在当前原点，未执行归零。'; return 1
      fi
      FZF_BIN="$LC_FZF" /bin/sh "$reset_entry" --embedded "$SERVER_ROOT" || return $?
      printf 'reset\n' > "$LC_STATE/data-completed" || return 1
    else
      lc_message '已跳过数据库归零，保留业务数据。'
      printf 'retained\n' > "$LC_STATE/data-completed" || return 1
    fi
  fi
  lc_restore_resources || return 1
  lc_restore_cache || return 1
  printf 'completed\n' > "$LC_STATE/completed" || return 1
  lc_release_lock || return 1
  lc_message --success '反部署已完成；已恢复清单内变更，原有资源与恢复审计保留。'
}
# 外置缓存仍按本项目原点管理，原有/共享及后改对象不整片清除。
lc_cache_root() {
  local lc_cache_id lc_cache_base lc_cache_cursor lc_cache_key="$SERVER_ROOT"
  # 保留迁移前项目外专属依赖缓存的归属。
  case "$lc_cache_key" in
    */代码/项目代码/后端/后端代码) lc_cache_key="${lc_cache_key%/项目代码/后端/后端代码}/后端/后端代码" ;;
  esac
  lc_cache_id="$(printf '%s' "$lc_cache_key" | lc_hash /dev/stdin)" || return 1
  if [ "${PLATFORM_ID:-}" = MacOS ]; then lc_cache_base="$HOME/Library/Caches"; else lc_cache_base="${XDG_CACHE_HOME:-$HOME/.cache}"; fi
  LC_CACHE_ROOT="$lc_cache_base/AcademicServices/deployment/project-$lc_cache_id"
  case "$LC_CACHE_ROOT" in /*) ;; *) lc_error '外置缓存必须使用绝对路径。'; return 1;; esac
  case "$LC_CACHE_ROOT" in *"$LC_TAB"*|*"$LC_NL"*) return 1;; esac
  case "$LC_CACHE_ROOT/" in "$SERVER_ROOT/"*) lc_error '依赖缓存不能位于项目内。'; return 1;; esac
  lc_cache_cursor="$LC_CACHE_ROOT"
  while :; do
    [ ! -L "$lc_cache_cursor" ] || { lc_error '缓存或祖先为链接，保留。'; return 1; }
    [ "$lc_cache_cursor" != / ] || break
    lc_cache_cursor="$(dirname -- "$lc_cache_cursor")"
  done
}
# 独立子收据复用原生内容摘要/原件恢复，不扩大主项目允许的相对路径。
lc_cache_register_session() {
  [ -n "${SESSION_DIR:-}" ] || return 0
  case "$SESSION_DIR" in "$LC_STATE"/sessions/session.*) ;; *) return 1;; esac
  [ -d "$SESSION_DIR" ] && [ ! -L "$SESSION_DIR" ] || return 1
  printf '%s\n' "$LC_CACHE_ROOT" > "$SESSION_DIR/cache-root"
}
lc_cache_begin() {
  if [ "${LC_CACHE_ACTIVE:-0}" = 1 ]; then lc_cache_register_session; return $?; fi
  lc_cache_root || return 1
  local lc_cache_state="$LC_STATE/cache-origin"
  if [ -f "$lc_cache_state/root" ]; then
    [ "$(cat "$lc_cache_state/root")" = "$LC_CACHE_ROOT" ] || { lc_message '部署预检未通过：缓存归属路径已改变，保留原件。'; return 1; }
    if [ -f "$lc_cache_state/after.tsv" ]; then
      lc_run_stage '依赖缓存' '扫描上次项目外依赖缓存' lc_manifest "$LC_CACHE_ROOT" "$lc_cache_state/current.tsv" '.runtime .tools' || return 1
      if ! lc_run_stage '依赖缓存' '核对项目外缓存清单' lc_redeploy_matches "$lc_cache_state/after.tsv" "$lc_cache_state/current.tsv"; then
        lc_message "部署预检未通过：项目外缓存与上次封存不一致。请核对 $lc_cache_state/after.tsv 与 $lc_cache_state/current.tsv。"
        return 1
      fi
    else lc_message '部署预检未通过：上一轮外置缓存未封存，请检查恢复清单。'; return 1; fi
  else
    [ ! -L "$lc_cache_state" ] || return 1
    mkdir -p "$lc_cache_state" || return 1
    printf '%s\n' "$LC_CACHE_ROOT" > "$lc_cache_state/root" || return 1
    lc_run_stage '依赖缓存' '扫描项目外缓存原点' lc_manifest "$LC_CACHE_ROOT" "$lc_cache_state/before.tsv" '.runtime .tools' || return 1
    (SERVER_ROOT="$LC_CACHE_ROOT"; LC_STATE="$lc_cache_state"; lc_run_stage '依赖缓存' '保存项目外缓存原件' lc_copy_originals) || return 1
  fi
  LC_CACHE_ACTIVE=1
  lc_cache_register_session
}
# 扫描并发布项目外依赖缓存清单。
lc_cache_write_checkpoint() {
  lc_manifest "$LC_CACHE_ROOT" "$LC_STATE/cache-origin/after.tsv.next" '.runtime .tools' || return 1
  mv "$LC_STATE/cache-origin/after.tsv.next" "$LC_STATE/cache-origin/after.tsv" || return 1
}
# 仅当前已核验会话封存外置缓存；失败路径亦保留本轮部分获取的恢复依据。
lc_cache_seal() {
  [ "${LC_CACHE_ACTIVE:-0}" = 1 ] || return 0
  lc_cache_root || return 1
  lc_run_stage '资源封存' '封存项目外依赖缓存' lc_cache_write_checkpoint
}
# 停止本轮服务后再复核占用和摘要；未知使用者/后改缓存只能保留并报告。
lc_restore_cache() {
  local lc_cache_state="$LC_STATE/cache-origin" lc_cache_processes
  [ -f "$lc_cache_state/root" ] || return 0
  lc_cache_root || return 1
  [ "$(cat "$lc_cache_state/root")" = "$LC_CACHE_ROOT" ] || { lc_error '外置缓存所属项目路径已变化，未删除原缓存。'; return 1; }
  [ -f "$lc_cache_state/before.tsv" ] && [ -f "$lc_cache_state/after.tsv" ] || { lc_error '外置缓存恢复证据不完整，保留。'; return 1; }
  lc_cache_processes="$(ps ax -o command= 2>/dev/null)" || { lc_error '无法检查外置缓存使用者，保留。'; return 1; }
  if printf '%s\n' "$lc_cache_processes" | awk -v root="$LC_CACHE_ROOT/" 'index($0,root){found=1} END{exit !found}'; then lc_error '外置缓存仍有进程使用，保留原件。'; return 1; fi
  (SERVER_ROOT="$LC_CACHE_ROOT"; LC_STATE="$lc_cache_state"; lc_restore_resources) || return 1
  rmdir "$LC_CACHE_ROOT" 2>/dev/null || true
}
# END JOBS DEPLOYMENT LIFECYCLE
# 按入口位置解析源码，不依赖终端工作目录。
prepare_display_context() {
  SCRIPT_DIR="$(CDPATH= cd -- "$(dirname -- "$SCRIPT_ENTRY")" && pwd -P)" || exit 1
  CODE_ROOT="$(CDPATH= cd -- "$SCRIPT_DIR/../../../代码/项目代码" && pwd -P)" || exit 1
  DEPLOY_ROOT="$(CDPATH= cd -- "$SCRIPT_DIR/../.." && pwd -P)" || exit 1
  SERVER_ROOT="$CODE_ROOT/后端/后端代码"
  LOG_FILE="$SERVER_ROOT/.runtime/logs/deploy-$(date '+%Y%m%d-%H%M%S')-$$.log"
  quick_config="$LOG_FILE.quick-config"
}
# 输出自述；确认前不写入磁盘。
show_script_intro_and_wait() {
  prepare_display_context
  if [ -t 1 ] && jobs_prompt_color_ready; then printf '\033[1;31m'; fi
  printf '\n知序服务｜MacOS 部署\n'
  if [ -t 1 ] && jobs_prompt_color_ready; then printf '\033[0;34m'; fi
  printf '%s\n' '1、确认后手输或拖入独立 JobsIM 项目根目录，再选择调试模式或线上模式。' '2、调试默认供本机浏览器／iOS 模拟器使用，可选同一 Wi-Fi 真机。两个服务使用本轮独立测试数据，显示测试付款页，关窗结束。' '3、线上使用独立运行的 JobsIM HTTPS 服务，验证服务与接入令牌后启动学术服务平台。' '4、已有单项目本地／公网演示和服务器菜单通过 --standalone 保留。' '5、必要时准备并验证官方 Go／fzf，使用项目外缓存；不修改全局 PATH、系统服务或防火墙。' '6、后端 .runtime、.deployment-state 及项目外专属缓存会产生文件。部署和反部署可调用共用数据库归零入口；跳过时保留数据。'
  printf '%s\n' '邮箱可选。可在后端 .runtime/config.env 或启动环境配置 SMTP 发验证码。 联合调试发信需另行启用独立 SMTP。'
  printf '%s\n' '页面就绪后可用 fzf 打开前端用户页或后端管理页；默认不打开。'
  printf '源码：%s\n日志：%s\n' "$SERVER_ROOT" "$LOG_FILE"
  printf '%s\n' '选择部署方式后先停止本项目旧部署，等退出、解锁后再启动；关窗回收本轮服务与隧道，数据和配置保留。'
  if [ -t 1 ] && jobs_prompt_color_ready; then printf '\033[0m'; fi
  if [ "${1:-}" = --check ] && [ $# -eq 1 ]; then
    check_source
    check_platform
    printf '%s\n' '检查通过；尚未编译、安装或启动。'
    exit 0
  fi
  if [ "${1:-}" = --plan ] && [ $# -eq 1 ]; then show_plan; exit 0; fi
  if [ "${1:-}" = --standalone ] && [ $# -eq 1 ]; then STANDALONE_COMPAT=1; shift; fi
  [ $# -eq 0 ] || { printf '%s\n' '不支持的参数。可使用 --check、--plan 或 --standalone。' >&2; exit 2; }
  [ -t 0 ] || { printf '%s\n' '请在交互终端运行，未执行部署。' >&2; exit 1; }
  jobs_prompt_output printf '%s' '按回车继续；输入任意字符取消：'
  IFS= read -r deploy_answer || exit 1
  [ -z "$deploy_answer" ] || exit 1
}
# 将进度写入本次日志。
log() {
  printf '%s\n' "$*" | jobs_prompt_tee "$LOG_FILE"
}
# 只给已完成结果上色，日志写入去除颜色后的原文。
log_success() {
  printf '\033[32m%s\033[0m\n' "$*" | jobs_prompt_tee "$LOG_FILE"
}
# 裸地址独占一行方便复制；终端醒目展示，日志始终保留纯文本。
# 缺少已构建管理端时提示准备产物，避免显示无效的访问地址。
log_admin_url() {
  if [ -f "${ADMIN_STATIC_DIR:-}/index.html" ]; then
    log_access_url "$@"
  else
    log '管理端页面尚未构建，请按部署说明提供 Flutter Web 成品。'
  fi
}
log_access_url() {
  printf '\n\033[1;33m%s\033[0m\n%s\n' "$1" "$2" | jobs_prompt_tee "$LOG_FILE"
}
# 提醒临时服务依赖当前终端；样式仅写终端，日志保持纯文本。
log_terminal_lifetime_notice() {
  printf '\033[1;31m%s\033[0m\n' '关闭此运行终端，服务将结束' | jobs_prompt_tee "$LOG_FILE"
}
# 失败立即停止，保留日志和原数据。
fail() {
  log "失败：$*"
  exit 1
}
# 确认后才创建运行目录和日志。
initialize_runtime() {
  set -eu
  setopt NO_NOMATCH PIPE_FAIL
  umask 077
  for runtime_target in "$SERVER_ROOT/.runtime" "$SERVER_ROOT/.runtime/logs" "$SERVER_ROOT/.runtime/bin" "$SERVER_ROOT/.tools" "$SERVER_ROOT/data"; do
    [ ! -L "$runtime_target" ] || { printf '%s\n' '拒绝写入符号链接运行目录。' >&2; exit 1; }
  done
  mkdir -p "$SERVER_ROOT/.runtime/logs" "$SERVER_ROOT/.tools"
  : > "$LOG_FILE"
  trap handle_deployment_interrupt INT TERM HUP
}
# 首次写入前保存资源原点，与其它平台互斥，退出时封存实际改动。
initialize_deployment_lifecycle() {
  if [ "$reset_requested" = 1 ]; then
    lc_message '已收到归零选择，先完成部署预检，再打开数据库归零菜单。'
  else
    lc_message '已跳过数据库归零，正在进行部署预检。'
  fi
  trap handle_deployment_interrupt INT TERM HUP
  acquire_restart_lock || exit 1
  stop_previous_deployment || exit 1
  lc_begin || exit 1
  if [ "$reset_requested" = 1 ]; then
    lc_message --success '部署预检完成，正在准备打开数据库归零菜单。'
    FZF_BIN="${FZF_EXE:-${FZF_BIN:-}}" /bin/sh "$reset_entry" --embedded "$SERVER_ROOT" || exit $?
  fi
  release_restart_lock || exit 1
}
# zsh的函数内EXIT陷阱会在函数返回时触发；这里只在主Shell真正退出时回收与封存。
TRAPEXIT() {
  if [ "${ZSH_SUBSHELL:-0}" -eq 0 ] && [ "${LC_LOCK_HELD:-0}" = 1 ]; then
    cleanup_owned_processes
    finalize_deployment_before_exit
  fi
  if [ "${ZSH_SUBSHELL:-0}" -eq 0 ]; then release_restart_lock; fi
}
# zsh的errexit也可能跳过EXIT钩子，异常命令失败仍须释放本轮进程与操作锁。
TRAPZERR() {
  local failure_code=$?
  if [ "${ZSH_SUBSHELL:-0}" -eq 0 ] && [ "${LC_LOCK_HELD:-0}" = 1 ]; then
    cleanup_owned_processes
    finalize_deployment_before_exit
  fi
  if [ "${ZSH_SUBSHELL:-0}" -eq 0 ]; then release_restart_lock; fi
  return "$failure_code"
}
# 封存失败时明确保留现场并释放操作锁，避免把未完成记录称为可完整恢复。
finalize_deployment_before_exit() {
  if ! lc_finalize; then
    printf '%s\n' '部署现场封存未完成，原数据与恢复依据保留；请核对 .deployment-state 后重试。' >&2
    lc_release_lock || true
  fi
  finish_session_guard
}
# zsh从信号处理器exit时可能跳过EXIT钩子，须在这里显式封存。
handle_deployment_interrupt() {
  cleanup_owned_processes
  stty echo 2>/dev/null || true
  finalize_deployment_before_exit
  printf '\n已停止；数据已保留。\n'
  exit 130
}
# 构建完成后登记可撤回资源，未登记或后续改变的对象不推测删除。
checkpoint_deployment_lifecycle() {
  lc_checkpoint
}
# 拒绝缺少源码的半份拷贝。
check_source() {
  [ -f "$SERVER_ROOT/go.mod" ] && [ -d "$SERVER_ROOT/cmd/server" ] || { printf '%s\n' '请保持根目录部署与代码/项目代码/后端/后端代码的相对结构；缺少 go.mod 或 cmd/server。' >&2; exit 1; }
}
# 检查目标系统，避免拿错平台入口。
check_platform() {
  [ "$(uname -s)" = Darwin ] || { printf "%s\n" "请使用MacOS入口。" >&2; exit 1; }
}
# 必需依赖缺失时请求一次安装，非空输入和EOF均停止。
confirm_install() {
  printf '%s\n' "$1"
  jobs_prompt_output printf '%s' '直接回车安装；输入任意字符后回车取消：'
  IFS= read -r dependency_answer || exit 1
  [ -z "$dependency_answer" ] || exit 1
}
# 检查下载与解压工具，只沿缺失分支安装。
ensure_transfer_tools() {
  if command -v curl >/dev/null 2>&1 && command -v tar >/dev/null 2>&1 && { command -v sha256sum >/dev/null 2>&1 || command -v shasum >/dev/null 2>&1 || command -v sha256 >/dev/null 2>&1; }; then
    curl --version >/dev/null && tar --version >/dev/null 2>&1 && return 0
  fi
  fail 'MacOS缺少系统curl/tar/shasum，请修复系统命令或Command Line Tools后重试。'
}
# Bootstrap仅要求可运行标准库查询器；最终SDK另行核对官方最新稳定版本。
accept_go() {
  bootstrap_go_healthy "$1"
}
# 根据架构选择官方归档及固定摘要。
select_archive() {
  case "$(uname -m)" in
    arm64|aarch64) GO_ARCH=arm64 ;;
    x86_64|amd64) GO_ARCH=amd64 ;;
    *) fail '当前脚本仅提供amd64和arm64运行环境。' ;;
  esac
  local manifest="$DEPLOY_ROOT/deploy-tools.lock.tsv" go_row go_version go_kind
  [ -f "$manifest" ] && [ ! -L "$manifest" ] || fail '缺少可信 Go 引导锁清单。'
  go_row="$(awk -F '\t' -v os="$TARGET_OS" -v arch="$GO_ARCH" '
    NR > 1 && $1 == "go" && $2 == os && $3 == arch {
      count++
      if (NF == 8 && $4 ~ /^[0-9]+\.[0-9]+\.[0-9]+$/ && $6 ~ /^[0-9a-f]+$/ && length($6) == 64)
        row = $4 FS $5 FS $6 FS $7 FS $8
    }
    END { if (count != 1 || row == "") exit 1; print row }
  ' "$manifest")" || fail 'Go 引导锁缺少当前系统／架构的唯一有效归档。'
  IFS="$(printf '\t')" read -r go_version GO_ARCHIVE GO_SHA GO_URL go_kind <<EOF
$go_row
EOF
  GO_VERSION="go$go_version"
  [ "$go_kind" = tar.gz ] && [ "$GO_ARCHIVE" = "$GO_VERSION.$TARGET_OS-$GO_ARCH.tar.gz" ] &&
    [ "$GO_URL" = "https://go.dev/dl/$GO_ARCHIVE" ] || fail 'Go 引导锁的文件、类型或官方来源不匹配。'
}
# 对下载归档校验，校验失败不解压。
verify_archive() {
  if command -v sha256sum >/dev/null 2>&1; then
    actual_hash="$(sha256sum "$1" | awk '{print $1}')"
  elif command -v shasum >/dev/null 2>&1; then
    actual_hash="$(shasum -a 256 "$1" | awk '{print $1}')"
  else
    actual_hash="$(sha256 -q "$1")"
  fi
  [ "$actual_hash" = "$GO_SHA" ] || fail 'SDK摘要不匹配，未解压。请检查网络与来源。'
}
# 缺SDK时引导到项目外专属缓存；已有健康SDK只读复用。
ensure_go() {
  if accept_go "${GO_BIN:-}"; then return; fi
  candidate_go="$(command -v go 2>/dev/null || true)"
  if accept_go "$candidate_go"; then return; fi
  if [ -n "$candidate_go" ]; then log "现有Go未通过Bootstrap最低版本与健康检查；保留系统安装，改用项目外引导SDK。"; fi
  select_archive
  if accept_go "$SERVER_ROOT/.tools/$GO_VERSION/bin/go"; then return; fi # 只读复用旧工程SDK，不迁移或删除。
  ensure_transfer_tools
  dependency_cache_context
  lc_cache_begin || fail '无法登记Bootstrap SDK原点。'
  mkdir -p "$DEPENDENCY_CACHE_ROOT/.tools/go/$TARGET_OS-$GO_ARCH"
  if accept_go "$DEPENDENCY_CACHE_ROOT/.tools/go/$TARGET_OS-$GO_ARCH/${GO_VERSION#go}/bin/go"; then return; fi
  log "准备Bootstrap ${GO_VERSION}（最终版本另查官方最新）：来源 $GO_URL；目标 $DEPENDENCY_CACHE_ROOT/.tools/go/$TARGET_OS-$GO_ARCH/${GO_VERSION#go}；不更改系统Go。"
  ensure_transfer_tools
  archive_path="$DEPENDENCY_CACHE_ROOT/.tools/$GO_ARCHIVE"
  log "来源｜Go SDK｜$GO_URL → $archive_path"
  download_dependency "$GO_URL" "$archive_path"
  verify_archive "$archive_path"
  staging_dir="$(mktemp -d "$DEPENDENCY_CACHE_ROOT/.tools/sdk-stage.XXXXXX")" || fail '无法建立临时目录。'
  tar -xzf "$archive_path" -C "$staging_dir" >> "$LOG_FILE" 2>&1 || fail 'SDK解压失败。'
  if [ -e "$DEPENDENCY_CACHE_ROOT/.tools/go/$TARGET_OS-$GO_ARCH/${GO_VERSION#go}" ]; then fail 'Bootstrap SDK目录存在但不健康，保留原目录；检查后重试。'; fi
  mv "$staging_dir/go" "$DEPENDENCY_CACHE_ROOT/.tools/go/$TARGET_OS-$GO_ARCH/${GO_VERSION#go}"
  rmdir "$staging_dir"
  accept_go "$DEPENDENCY_CACHE_ROOT/.tools/go/$TARGET_OS-$GO_ARCH/${GO_VERSION#go}/bin/go" || fail 'Go安装后健康检查失败。'
  lc_cache_seal || fail 'Bootstrap SDK恢复清单封存失败。'
}
# 仅本地调试允许短密码；服务器模式清除继承的调试开关。
prepare_password_policy() {
  PASSWORD_MIN_LENGTH=12
  unset LOCAL_DEBUG_PASSWORDS
  if [ "$DEPLOY_MODE" = local ] || [ "$DEPLOY_MODE" = private ]; then
    PASSWORD_MIN_LENGTH=4
    export LOCAL_DEBUG_PASSWORDS=1
  fi
}
# 隐藏输入密码；长度不足、默认值或与指定密码重复时持续重问。
read_password() {
  while true; do
    stty -echo
    jobs_prompt_output printf '%s' "$1"
    IFS= read -r CONFIG_PASSWORD || { stty echo; printf '\n'; unset CONFIG_PASSWORD; exit 1; }
    stty echo
    printf '\n'
    if [ "${#CONFIG_PASSWORD}" -lt "${PASSWORD_MIN_LENGTH:-12}" ]; then
      log "密码至少${PASSWORD_MIN_LENGTH:-12}个字符，请重新输入。"
      continue
    fi
    case "$CONFIG_PASSWORD" in
      demo-admin-change-me|demo-customer) log '请设置非默认密码，重新输入。'; continue ;;
    esac
    if [ "$CONFIG_PASSWORD" = "${2:-}" ]; then
      log '两个账户必须使用不同密码，请重新输入当前账户密码。'
      continue
    fi
    return 0
  done
}
# 只原子更新账户密码，保留配置中的其它设置与注释。
save_configured_passwords() {
  password_config_temp="$(mktemp "$config_file.XXXXXX")" || fail '无法建立密码配置临时文件。'
  password_admin_written=0
  password_customer_written=0
  password_config_write_failed=0
  {
    while IFS= read -r password_config_line || [ -n "$password_config_line" ]; do
      case "$password_config_line" in
        ADMIN_PASSWORD=*) printf 'ADMIN_PASSWORD=%s\n' "$ADMIN_PASSWORD" || password_config_write_failed=1; password_admin_written=1 ;;
        DEMO_CUSTOMER_PASSWORD=*) printf 'DEMO_CUSTOMER_PASSWORD=%s\n' "$DEMO_CUSTOMER_PASSWORD" || password_config_write_failed=1; password_customer_written=1 ;;
        *) printf '%s\n' "$password_config_line" || password_config_write_failed=1 ;;
      esac
    done < "$config_file" || password_config_write_failed=1
    if [ "$password_admin_written" -eq 0 ]; then
      printf 'ADMIN_PASSWORD=%s\n' "$ADMIN_PASSWORD" || password_config_write_failed=1
    fi
    if [ "$password_customer_written" -eq 0 ]; then
      printf 'DEMO_CUSTOMER_PASSWORD=%s\n' "$DEMO_CUSTOMER_PASSWORD" || password_config_write_failed=1
    fi
    [ "$password_config_write_failed" -eq 0 ]
  } > "$password_config_temp" || { rm -f "$password_config_temp"; fail '密码配置写入失败，原配置已保留。'; }
  chmod 600 "$password_config_temp" && mv "$password_config_temp" "$config_file" || { rm -f "$password_config_temp"; fail '密码配置保存失败，原配置已保留。'; }
}
# 复用配置时只重问不合规密码，支持从本地调试切到服务器部署。
ensure_configured_passwords() {
  config_admin="${ADMIN_PASSWORD:-}"
  config_customer="${DEMO_CUSTOMER_PASSWORD:-}"
  config_passwords_changed=0
  if [ "${#config_admin}" -lt "$PASSWORD_MIN_LENGTH" ] || [ "$config_admin" = demo-admin-change-me ] || [ "$config_admin" = demo-customer ]; then
    log "管理员密码不满足当前模式要求，请设置至少${PASSWORD_MIN_LENGTH}个字符的非默认密码。"
    read_password "设置管理员admin密码（至少${PASSWORD_MIN_LENGTH}字符）：" "$config_customer"
    config_admin="$CONFIG_PASSWORD"
    config_passwords_changed=1
  fi
  if [ "${#config_customer}" -lt "$PASSWORD_MIN_LENGTH" ] || [ "$config_customer" = demo-customer ] || [ "$config_customer" = demo-admin-change-me ] || [ "$config_customer" = "$config_admin" ]; then
    log "客户密码不满足当前模式要求，请设置至少${PASSWORD_MIN_LENGTH}个字符且不同于管理员的非默认密码。"
    read_password "设置客户customer密码（至少${PASSWORD_MIN_LENGTH}字符，不能与管理员相同）：" "$config_admin"
    config_customer="$CONFIG_PASSWORD"
    config_passwords_changed=1
  fi
  export ADMIN_PASSWORD="$config_admin"
  export DEMO_CUSTOMER_PASSWORD="$config_customer"
  if [ "$config_passwords_changed" -eq 1 ] && [ "$DEPLOY_MODE" != lan ]; then save_configured_passwords; fi
  unset config_admin config_customer CONFIG_PASSWORD
}
# 优先使用完整工程当前商城构建包，独立分发时回退到后端随包页面；不复制或覆盖静态文件。
select_static_roots() {
  export ADMIN_STATIC_DIR="$SERVER_ROOT/admin-web"
  export CLIENT_STATIC_DIR="$SERVER_ROOT/client-web"
  shop_client_root="$CODE_ROOT/前端/PC端/Web"
  shop_admin_root="$CODE_ROOT/前端/后台管理端/Flutter/Dist/ShopAdmin"
  if [ -f "$shop_client_root/index.html" ]; then export CLIENT_STATIC_DIR="$shop_client_root"; fi
  if [ -f "$shop_admin_root/index.html" ]; then export ADMIN_STATIC_DIR="$shop_admin_root"; fi
  log "用户端静态目录｜$CLIENT_STATIC_DIR"
  log "管理端静态目录｜$ADMIN_STATIC_DIR"
}
# 初次配置账户，复用时按当前模式校验密码，禁止执行配置文本。
configure_server() {
  case "$DEPLOY_MODE" in
    integration-private|integration-lan)
      configure_integrated_debug || return 1
      configure_deployment_environment
      return
      ;;
  esac
  prepare_password_policy
  config_file="$SERVER_ROOT/.runtime/config.env"
  [ ! -L "$config_file" ] || fail "拒绝读取或写入符号链接配置。"
  if [ ! -f "$config_file" ]; then
    if [ "$DEPLOY_MODE" = lan ]; then
      config_listen="127.0.0.1:$LAN_PORT"
    else
      jobs_prompt_output printf '%s' '监听地址 [127.0.0.1:8080]：'
      IFS= read -r config_listen || exit 1
      config_listen="${config_listen:-127.0.0.1:8080}"
    fi
    read_password "设置管理员admin密码（至少${PASSWORD_MIN_LENGTH}字符）："
    config_admin="$CONFIG_PASSWORD"
    read_password "设置客户customer密码（至少${PASSWORD_MIN_LENGTH}字符，不能与管理员相同）：" "$config_admin"
    jobs_prompt_output printf '%s' 'PostgreSQL连接串（直接回车使用单实例本地文件存储；输入隐藏）：'
    stty -echo
    IFS= read -r config_database || { stty echo; exit 1; }
    stty echo
    printf '\n'
    {
      printf 'APP_ENV=production\nLISTEN_ADDR=%s\nADMIN_PASSWORD=%s\nDEMO_CUSTOMER_PASSWORD=%s\nDATABASE_URL=%s\nCORS_ORIGINS=\n' "$config_listen" "$config_admin" "$CONFIG_PASSWORD" "$config_database"
      printf '%s\n' '# Optional email verification' '#SMTP_HOST=' '#SMTP_PORT=' '#SMTP_USERNAME=' '#SMTP_PASSWORD=' '#SMTP_FROM=' '#SMTP_TLS_MODE=starttls'
    } > "$config_file"
    chmod 600 "$config_file"
    unset config_admin CONFIG_PASSWORD config_database
  fi
  [ ! -L "$config_file" ] || fail '拒绝读取符号链接配置。'
  while IFS= read -r config_line || [ -n "$config_line" ]; do
    case "$config_line" in ''|'#'*) continue ;; esac
    config_key="${config_line%%=*}"
    config_value="${config_line#*=}"
    case "$config_key" in
      APP_ENV|LISTEN_ADDR|ADMIN_PASSWORD|DEMO_CUSTOMER_PASSWORD|DATABASE_URL|CORS_ORIGINS|GOPROXY|PUBLIC_BASE_URL|JOBS_IM_BASE_URL|JOBS_IM_HOST_CHAT_TOKEN|SHOP_PAYMENT_QR) export "$config_key=$config_value" ;;
      SMTP_HOST|SMTP_PORT|SMTP_USERNAME|SMTP_PASSWORD|SMTP_FROM|SMTP_TLS_MODE) export "$config_key=$config_value" ;;
      *) fail "未知配置键：$config_key" ;;
    esac
  done < "$config_file"
  ensure_configured_passwords
  export DATA_DIR="$SERVER_ROOT/data"
  configure_deployment_environment
}
configure_deployment_environment() {
  select_static_roots
  export GOPROXY="${GOPROXY:-https://goproxy.cn|https://proxy.golang.org|direct}"
  export GOTELEMETRY=off
  export GOMODCACHE="$DEPENDENCY_CACHE_ROOT/.tools/gomodcache"
  export GOCACHE="$DEPENDENCY_CACHE_ROOT/.tools/gobuildcache"
  export GOTOOLCHAIN=local
  export CGO_ENABLED=0
}
# 构建到临时文件，成功后替换程序，保留数据。
build_server() {
  check_source
  cd "$SERVER_ROOT"
  module_source="$(printf '%s' "$GOPROXY" | sed -E 's#(https?://)[^/@]*@#\1***@#g; s#\?[^|, ]*#?...#g')"
  log "来源｜Go依赖｜${module_source}｜版本按go.mod/go.sum锁定｜缓存 $GOMODCACHE"
  log "构建｜$("$GO_EXE" version)｜$SERVER_ROOT"
  local build_code=0
  build_locked_module "$SERVER_ROOT" "$SERVER_ROOT/.runtime/bin/server.next" ./cmd/server 后端 || build_code=$?
  if [ "$build_code" -ne 0 ]; then log '编译失败，原程序与数据已保留。'; return "$build_code"; fi
  mv "$SERVER_ROOT/.runtime/bin/server.next" "$SERVER_ROOT/.runtime/bin/server"
  log_success '编译通过。'
  qr_helper="$DEPLOY_ROOT/公共组件/地址二维码/集成.sh/集成.sh"
  if [ -f "$qr_helper" ] && [ ! -L "$qr_helper" ]; then
    . "$qr_helper"
    case "$DEPLOY_MODE" in
      private|integration-private) ;;
      server|online) if [ -n "${PUBLIC_BASE_URL:-}" ]; then qr_prepare; fi ;;
      *) qr_prepare ;;
    esac
  else
    log '警告：缺少二维码辅助模块，保留URL输出并继续运行。'
  fi
}
# 公网健康先按系统信任验证 HTTPS 和实际 HTTP 状态。
check_public_server_https() {
  local server_probe_result server_probe_attempt
  for server_probe_attempt in 1 2 3; do
    server_probe_result="$(curl --disable --proto '=https' --fail --silent --output /dev/null --max-time 2 --write-out '%{http_code}' "${PUBLIC_BASE_URL%/}/healthz")" || server_probe_result=''
    [ "$server_probe_result" != 200 ] || return 0
    [ "$server_probe_attempt" = 3 ] || sleep 1
  done
  return 1
}
# 前台运行便于新手看到错误，Ctrl+C可正常退出。
run_server() {
  log "启动｜监听 ${LISTEN_ADDR}｜管理端 /admin/｜Ctrl+C停止；运行日志 $LOG_FILE"
  if [ -z "${PUBLIC_BASE_URL:-}" ]; then
    run_private_debug
    return $?
  fi
  start_local_backend
  log "反向代理 HTTPS 回源｜$LOCAL_URL"
  log "反向代理信任的公开 CA｜$SERVER_ROOT/.runtime/local-https-ca/root-ca.pem"
  if check_public_server_https; then
    if command -v qr_server_access >/dev/null 2>&1; then
      qr_server_access
    else
      log_access_url '服务器 HTTPS｜用户端' "${PUBLIC_BASE_URL%/}/client/"
      log_admin_url '服务器 HTTPS｜管理端' "${PUBLIC_BASE_URL%/}/admin/"
    fi
    offer_deployment_browser "$PUBLIC_BASE_URL"
  else
    log '公网 HTTPS 尚未通过证书与健康检查；本机 HTTPS 源站已就绪，请核对反向代理的地址与 CA。'
  fi
  server_result=0
  wait "$OWN_SERVER_PID" || server_result=$?
  OWN_SERVER_PID=''
  return "$server_result"
}
# 检查锁清单并映射当前宿主架构，不修改环境。
select_tool_platform() {
  TOOL_OS="$TARGET_OS"
  case "$(uname -m)" in
    arm64|aarch64) TOOL_ARCH=arm64 ;;
    x86_64|amd64) TOOL_ARCH=amd64 ;;
    *) fail '当前入口仅提供amd64与arm64工具。' ;;
  esac
  TOOL_LOCK="$DEPLOY_ROOT/deploy-tools.lock.tsv"
  [ -f "$TOOL_LOCK" ] && [ ! -L "$TOOL_LOCK" ] || fail '缺少可信工具锁清单，请保留完整部署目录。'
}
# 检查工具版本与选择器能力，不触发联网或安装。
accept_local_tool() {
  [ -n "$2" ] && [ -x "$2" ] && [ ! -L "$2" ] || return 1
  if [ "$1" = fzf ]; then
    FZF_DEFAULT_COMMAND= FZF_DEFAULT_OPTS= FZF_DEFAULT_OPTS_FILE= "$2" --version >/dev/null 2>&1 || return 1
    FZF_DEFAULT_COMMAND= FZF_DEFAULT_OPTS= FZF_DEFAULT_OPTS_FILE= "$2" --help 2>/dev/null | grep -- '--accept-nth' >/dev/null || return 1
    FZF_EXE="$2"
  else
    "$2" --version >/dev/null 2>&1 || return 1
    candidate_tool_help="$("$2" tunnel --help 2>/dev/null)" || return 1
    for required_flag in --url --config --no-autoupdate --origin-ca-pool; do
      printf '%s\n' "$candidate_tool_help" | grep -- "$required_flag" >/dev/null || return 1
    done
    CLOUDFLARED_EXE="$2"
  fi
}
# 校验工具归档摘要，失败不解压或执行。
verify_tool_download() {
  if command -v sha256sum >/dev/null 2>&1; then
    tool_actual_sha="$(sha256sum "$1" | awk '{print $1}')"
  elif command -v shasum >/dev/null 2>&1; then
    tool_actual_sha="$(shasum -a 256 "$1" | awk '{print $1}')"
  else
    tool_actual_sha="$(sha256 -q "$1")"
  fi
  [ "$tool_actual_sha" = "$2" ] || fail '工具下载SHA256不匹配，未解压或执行。'
}
# Bootstrap阶段复用健康选择器；静态锁仅用于准备菜单，最终采用前再查询官方最新。
ensure_local_tool() {
  if [ "${DEPENDENCY_LATEST_READY:-0}" = 1 ]; then
    if [ "$1" = fzf ]; then accept_local_tool fzf "$FZF_EXE"; else accept_local_tool cloudflared "$CLOUDFLARED_EXE"; fi
    return $?
  fi
  requested_tool="$1"
  if [ "$requested_tool" = fzf ]; then tool_override="${FZF_BIN:-}"; else tool_override="${CLOUDFLARED_BIN:-}"; fi
  if accept_local_tool "$requested_tool" "$tool_override"; then return; fi
  discovered_tool="$(command -v "$requested_tool" 2>/dev/null || true)"
  if [ -n "$discovered_tool" ]; then
    resolved_tool="$discovered_tool"
    if [ -L "$resolved_tool" ]; then
      resolved_tool="$(readlink "$resolved_tool")"
      case "$resolved_tool" in /*) ;; *) resolved_tool="$(dirname -- "$discovered_tool")/$resolved_tool" ;; esac
    fi
    if accept_local_tool "$requested_tool" "$resolved_tool"; then return; fi
  fi
  tool_target="$SERVER_ROOT/.tools/deploy-$requested_tool-$TOOL_OS-$TOOL_ARCH"
  [ ! -L "$tool_target" ] || fail '拒绝符号链接工具缓存。'
  if accept_local_tool "$requested_tool" "$tool_target/$requested_tool"; then return; fi
  tool_record="$(awk -F '\t' -v tool="$requested_tool" -v os="$TOOL_OS" -v arch="$TOOL_ARCH" 'NR>1 && $1==tool && $2==os && $3==arch {print $4 "\t" $5 "\t" $6 "\t" $7 "\t" $8}' "$TOOL_LOCK")"
  if [ -z "$tool_record" ]; then
    if [ "$TOOL_OS" = freebsd ]; then
      log "没有锁定的 $requested_tool/$TOOL_OS/$TOOL_ARCH 上游成品；请由管理员检查受信pkg候选后安装，再重运行。"
      log "只读查询：pkg search -x ${requested_tool}；脚本未修改软件源或下载其它架构工具。"
    fi
    fail "缺少 $requested_tool 的当前系统架构归档；可通过对应工具环境变量指定已验证原生工具。"
  fi
  IFS="$(printf '\t')" read -r TOOL_VERSION TOOL_ARCHIVE TOOL_SHA TOOL_URL TOOL_KIND <<EOF
$tool_record
EOF
  ensure_transfer_tools
  dependency_cache_context
  lc_cache_begin || fail '无法登记Bootstrap工具原点。'
  tool_target="$DEPENDENCY_CACHE_ROOT/.tools/$requested_tool/$TOOL_OS-$TOOL_ARCH/$TOOL_VERSION"
  dependency_plain_path "$tool_target" || fail 'Bootstrap缓存路径为链接。'
  if accept_local_tool "$requested_tool" "$tool_target/$requested_tool"; then return; fi
  mkdir -p "$DEPENDENCY_CACHE_ROOT/.tools" "$(dirname -- "$tool_target")"
  case "$TOOL_URL" in https://github.com/junegunn/fzf/releases/download/*|https://github.com/cloudflare/cloudflared/releases/download/*) ;; *) fail '工具来源不在锁定官方发布域。' ;; esac
  ensure_transfer_tools
  log "来源｜$requested_tool ${TOOL_VERSION}｜$TOOL_URL → $tool_target"
  log "缺少健康 ${requested_tool}，按已确认自述自动准备并校验项目外缓存中的引导工具，不修改全局PATH。"
  tool_stage="$(mktemp -d "$DEPENDENCY_CACHE_ROOT/.tools/tool-stage.XXXXXX")" || fail '无法建立工具临时目录。'
  download_dependency "$TOOL_URL" "$tool_stage/$TOOL_ARCHIVE"
  verify_tool_download "$tool_stage/$TOOL_ARCHIVE" "$TOOL_SHA"
  case "$TOOL_KIND" in
    tar.gz) tar -xzf "$tool_stage/$TOOL_ARCHIVE" -C "$tool_stage" >> "$LOG_FILE" 2>&1 || fail '工具解压失败。' ;;
    binary) cp "$tool_stage/$TOOL_ARCHIVE" "$tool_stage/$requested_tool" ;;
    *) fail '本Shell入口不接受该工具归档格式。' ;;
  esac
  [ -f "$tool_stage/$requested_tool" ] && [ ! -L "$tool_stage/$requested_tool" ] || fail '归档缺少普通可执行工具文件。'
  chmod u+x "$tool_stage/$requested_tool"
  accept_local_tool "$requested_tool" "$tool_stage/$requested_tool" || fail '工具安装后健康检查失败；未下载错平台回退。'
  [ ! -e "$tool_target" ] || fail '本地工具目录存在但不健康，已保留，请移走损坏缓存后重试。'
  mkdir "$tool_target"
  mv "$tool_stage/$requested_tool" "$tool_target/$requested_tool"
  accept_local_tool "$requested_tool" "$tool_target/$requested_tool" || fail '工具发布后复检失败。'
  lc_cache_seal || fail 'Bootstrap工具恢复清单封存失败。'
}
# 使用根层fzf选择部署方式，取消或异常不进入业务。
select_deployment_mode() {
  select_tool_platform
  ensure_local_tool fzf
  choose_deployment_mode || exit $?
  log "部署模式｜$DEPLOY_MODE"
}
normalize_jobsim_directory() {
  local value="${1%$'\r'}"
  local -a words=()
  [[ "$value" != *[[:cntrl:]]* ]] || return 1
  if [[ ! -d "$value" ]]; then
    words=( ${(z)value} )
    (( ${#words} == 1 )) || return 1
    value="${(Q)words[1]}"
    [[ "$value" == '~/'* ]] && value="$HOME/${value#'~/'}"
  fi
  [[ "$value" != *[[:cntrl:]]* ]] || return 1
  [[ -d "$value" ]] || return 1
  printf '%s\n' "${value:A}"
}
verify_jobsim_project() {
  local selected_root="$1" academic_root="${CODE_ROOT:h:h}" launcher source_root web_root module widget resource
  launcher="$selected_root/部署/MacOS/Deployment/【MacOS】部署JobsIM.command/【MacOS】部署JobsIM.command"
  source_root="$selected_root/代码/项目代码"
  [ -d "$source_root" ] || source_root="$selected_root/代码"
  web_root="$source_root/项目代码/Web"
  if [ ! -e "$web_root" ] && [ ! -L "$web_root" ]; then web_root="$source_root/前端/Web"; fi
  module="$source_root/后端/Go/go.mod"
  widget="$web_root/Public/JobsIMHostChat.js"
  if [[ "$selected_root/" == "$academic_root/"* || "$academic_root/" == "$selected_root/"* ]]; then
    printf '%s\n' '目录未通过 JobsIM 项目检查。请选择与学术服务分离的 JobsIM 项目根目录。' >&2
    return 1
  fi
  for resource in "$launcher" "$module" "$widget"; do
    if [ -L "$resource" ] || [ "${resource:A}" != "$resource" ]; then
      printf '目录未通过 JobsIM 项目检查。路径包含符号链接：%s\n' "$resource" >&2
      return 1
    fi
    if [ ! -f "$resource" ]; then
      printf '目录未通过 JobsIM 项目检查。缺少文件：%s\n' "$resource" >&2
      return 1
    fi
  done
  if [ ! -x "$launcher" ]; then
    printf '目录未通过 JobsIM 项目检查。部署入口不可执行：%s\n' "$launcher" >&2
    return 1
  fi
  if [ "$(/usr/bin/awk '$1 == "module" {print $2; exit}' "$module")" != jobsim/backend ]; then
    printf '目录未通过 JobsIM 项目检查。后端模块标识不匹配：%s\n' "$module" >&2
    return 1
  fi
  JOBSIM_ENTRY="$launcher"
}
# 持续读取并校验独立工程根目录，输入流结束时取消。
select_independent_jobsim_project() {
  local entered candidate
  while :; do
    jobs_prompt_output printf '%s' '请输入或从 Finder 拖入独立 JobsIM 项目根目录（Ctrl+C 取消）：'
    IFS= read -r entered || return 130
    if [[ "$entered" != *[![:space:]]* ]]; then
      printf '%s\n' '请输入或拖入 JobsIM 项目根目录后再按回车。' >&2
      continue
    fi
    if ! candidate="$(normalize_jobsim_directory "$entered")"; then
      printf '%s\n' '目录未通过 JobsIM 项目检查。请输入或拖入一个存在的文件夹。' >&2
      continue
    fi
    verify_jobsim_project "$candidate" || continue
    JOBSIM_PROJECT="$candidate"
    printf '已识别 JobsIM 工程：%s\n' "$JOBSIM_PROJECT"
    return 0
  done
}
valid_jobsim_origin() {
  local origin="$1" authority
  [[ "$origin" =~ '^https://([A-Za-z0-9][A-Za-z0-9.-]*|\[[0-9A-Fa-f:]+\])(:[0-9]{1,5})?$' ]] || return 1
  authority="${origin#https://}"
  case "$authority" in
    *\]) ;;
    *:*)
      local service_port="${authority##*:}"
      [ "$service_port" -gt 0 ] && [ "$service_port" -le 65535 ] || return 1
      ;;
  esac
}
probe_jobsim_host() {
  local origin="$1" bearer="$2" ca_file="$3" result
  local -a trust=()
  [ -z "$ca_file" ] || trust=(--noproxy '*' --cacert "$ca_file")
  [[ "$bearer" != *[[:space:][:cntrl:]]* ]] && [ "${#bearer}" -ge 32 ] || return 1
  result="$(printf 'Authorization: Bearer %s\nContent-Type: application/json\n' "$bearer" |
    /usr/bin/curl --proto '=https' --silent --fail --max-time 8 "${trust[@]}" --header @- \
      --data '{"action":"health"}' --output /dev/null --write-out '%{http_code}' "$origin/api/host-chat")" || return 1
  [ "$result" = 204 ] || return 1
  result="$(/usr/bin/curl --proto '=https' --silent --fail --max-time 8 "${trust[@]}" \
    --output /dev/null --write-out '%{content_type}' "$origin/JobsIMHostChat.js")" || return 1
  case "${result%%;*}" in
    application/javascript|text/javascript|application/ecmascript) return 0 ;;
    *) return 1 ;;
  esac
}
preflight_online_jobsim() {
  local config="$SERVER_ROOT/.runtime/config.env" row config_origin='' config_token=''
  [ ! -L "$config" ] && [ ! -L "${config:h}" ] || { printf '%s\n' '线上接入配置路径不能是符号链接。' >&2; return 1; }
  if [ -f "$config" ]; then
    while IFS= read -r row || [ -n "$row" ]; do
      case "$row" in
        JOBS_IM_BASE_URL=*) config_origin="${row#*=}" ;;
        JOBS_IM_HOST_CHAT_TOKEN=*) config_token="${row#*=}" ;;
      esac
    done < "$config"
  fi
  ONLINE_JOBSIM_URL="${JOBS_IM_BASE_URL:-$config_origin}"
  ONLINE_JOBSIM_TOKEN="${JOBS_IM_HOST_CHAT_TOKEN:-$config_token}"
  if [ -z "$ONLINE_JOBSIM_URL" ]; then
    jobs_prompt_output printf '%s' '请输入已独立部署的 JobsIM HTTPS 根地址（空回车取消）：'
    IFS= read -r ONLINE_JOBSIM_URL || return 130
    [ -n "$ONLINE_JOBSIM_URL" ] || return 130
  fi
  ONLINE_JOBSIM_URL="${ONLINE_JOBSIM_URL%/}"
  valid_jobsim_origin "$ONLINE_JOBSIM_URL" || { printf '%s\n' '请输入有效的 JobsIM HTTPS 根地址。' >&2; return 1; }
  if [ -z "$ONLINE_JOBSIM_TOKEN" ]; then
    jobs_prompt_output printf '%s' '请输入 JobsIM 宿主接入令牌（隐藏输入，空回车取消）：'
    if ! IFS= read -rs ONLINE_JOBSIM_TOKEN; then printf '\n'; return 130; fi
    printf '\n'
    [ -n "$ONLINE_JOBSIM_TOKEN" ] || return 130
  fi
  if ! probe_jobsim_host "$ONLINE_JOBSIM_URL" "$ONLINE_JOBSIM_TOKEN" ''; then
    printf '%s\n' '线上 JobsIM 的 HTTPS、接入令牌或 Web 组件预检失败。请核对独立服务与配置。' >&2
    return 1
  fi
  printf '独立 JobsIM 线上接入预检通过：%s\n' "$ONLINE_JOBSIM_URL"
}
configure_integrated_debug() {
  DEBUG_PORT="${ACADEMIC_DEBUG_PORT:-8180}"
  if [[ "$DEBUG_PORT" != <-> ]] || [ "${#DEBUG_PORT}" -gt 5 ] || [ "$DEBUG_PORT" -lt 1 ] || [ "$DEBUG_PORT" -gt 65535 ]; then
    fail 'ACADEMIC_DEBUG_PORT 须为 1 至 65535。'
  fi
  DEBUG_PORT=$((10#$DEBUG_PORT))
  DEBUG_RUN_ROOT="$(/usr/bin/mktemp -d "${TMPDIR:-/tmp}/academic-jobsim.XXXXXX")" || fail '无法建立本轮私有调试目录。'
  DEBUG_RUN_ROOT="${DEBUG_RUN_ROOT:A}"
  JOBSIM_STATE="$DEBUG_RUN_ROOT/jobsim"
  DATA_DIR="$DEBUG_RUN_ROOT/academic"
  /bin/mkdir -m 700 "$JOBSIM_STATE" "$DATA_DIR" || fail '无法建立本轮两个独立数据目录。'
  ADMIN_PASSWORD="$(/usr/bin/openssl rand -hex 12)" || fail '无法生成本轮协调员密码。'
  DEMO_CUSTOMER_PASSWORD="$(/usr/bin/openssl rand -hex 12)" || fail '无法生成本轮付款人密码。'
  export DATA_DIR ADMIN_PASSWORD DEMO_CUSTOMER_PASSWORD
  log "调试数据｜Academic $DATA_DIR"
  log "调试数据｜JobsIM $JOBSIM_STATE"
}
# 已有部署在接管前只读选择；取消不会停止旧服务或改写资源。
preselect_existing_mode() {
  [ -d "$SERVER_ROOT/.deployment-state" ] || return 0
  lc_context || return 1
  select_tool_platform
  local candidate resolved
  for candidate in "${FZF_BIN:-}" "$(command -v fzf 2>/dev/null || true)" "$SERVER_ROOT/.tools/deploy-fzf-$TOOL_OS-$TOOL_ARCH/fzf"; do
    [ -n "$candidate" ] || continue
    resolved="$candidate"
    if [ -L "$resolved" ]; then
      resolved="$(readlink "$candidate")"
      case "$resolved" in /*) ;; *) resolved="$(dirname -- "$candidate")/$resolved";; esac
    fi
    if accept_local_tool fzf "$resolved"; then choose_deployment_mode; return $?; fi
  done
  printf '%s\n' '启动未完成：已有部署但未找到可用fzf；请恢复原工具或通过FZF_BIN指定，旧实例保留。' >&2
  return 1
}
# 共用 fzf 选择协议，由调用者处理各阶段的取消。
select_deployment_item() {
  local prompt="$1" header="$2"
  shift 2
  printf '%s\n' "$@" | (run_deployment_selector "$prompt" "$header")
}
# 从管道或候选文件读取同一套 fzf 选项。
run_deployment_selector() {
  local prompt="$1" header="$2"
  FZF_DEFAULT_COMMAND= FZF_DEFAULT_OPTS= FZF_DEFAULT_OPTS_FILE= exec "$FZF_EXE" --height=45% --layout=reverse --border --no-multi --delimiter="$(printf '\t')" --with-nth=2 --accept-nth=1 --prompt="$prompt > " --header="$header"
}
choose_deployment_option() {
  local selector_code
  if selected_mode="$(select_deployment_item "$@")"; then selector_code=0; else selector_code=$?; fi
  case "$selector_code" in
    0) ;;
    1|130) printf '%s\n' '已取消选择；未停止旧实例、准备Go、修改配置或启动后端。'; return 130 ;;
    *) printf 'fzf选择器失败（%s），未停止旧实例或启动业务。\n' "$selector_code" >&2; return 1 ;;
  esac
}
choose_deployment_mode() {
  local selected_mode
  if [ "${STANDALONE_COMPAT:-0}" = 0 ] && [ -n "${JOBSIM_PROJECT:-}" ]; then
    choose_deployment_option 部署方式 '调试使用本轮隔离数据；线上连接独立 JobsIM HTTPS' $'debug\t调试模式' $'online\t线上模式' || return $?
    case "$selected_mode" in
      online) DEPLOY_MODE=online; preflight_online_jobsim; return $? ;;
      debug) ;;
      *) printf '%s\n' '无法识别部署方式。' >&2; return 1 ;;
    esac
    choose_deployment_option '调试访问范围' '默认本机浏览器／iOS 模拟器；可选同一 Wi-Fi 真机' $'integration-private\t本机浏览器／iOS 模拟器（默认）' $'integration-lan\t同一 Wi-Fi 真机与浏览器' || return $?
    case "$selected_mode" in
      integration-private) DEPLOY_MODE=integration-private ;;
      integration-lan) DEPLOY_MODE=integration-lan; confirm_lan_access || return $? ;;
      *) printf '%s\n' '无法识别调试访问范围。' >&2; return 1 ;;
    esac
    return 0
  fi
  choose_deployment_option 部署方式 '选定访问范围后启动；Esc保留旧实例' $'local\t本地部署' $'server\t服务器部署（仅运行后端）' || return $?
  case "$selected_mode" in
    server) DEPLOY_MODE=server; return 0 ;;
    local) ;;
    *) printf '%s\n' '选择结果为空或无法识别，未停止旧实例或启动业务。' >&2; return 1 ;;
  esac
  choose_deployment_option '本地访问范围' '默认仅本机／模拟器，Wi-Fi真机无需隧道；Esc保留旧实例' $'private\t仅本机／模拟器（默认）' $'lan\t同一 Wi-Fi 真机调试（局域网）' $'quick\t临时公网穿透（另行确认公开）' || return $?
  case "$selected_mode" in
    private) DEPLOY_MODE=private ;;
    lan) DEPLOY_MODE=lan; confirm_lan_access || return $? ;;
    quick) DEPLOY_MODE=local ;;
    *) printf '%s\n' '选择结果为空或无法识别，未停止旧实例或启动业务。' >&2; return 1 ;;
  esac
}
# 只使用 Mac 的 Wi-Fi 私网地址，避开 VPN、回环和未指定接口。
read_wifi_address() {
  local device address
  device="$(LC_ALL=C /usr/sbin/networksetup -listallhardwareports | /usr/bin/awk '/^Hardware Port: (Wi-Fi|AirPort)$/ { wifi=1; next } wifi && /^Device:/ { print $2; exit }')" || return 1
  [[ "$device" == en<-> ]] || return 1
  address="$(/usr/sbin/ipconfig getifaddr "$device")" || return 1
  /usr/bin/awk -F '\.' 'NF == 4 {
    for (i = 1; i <= 4; i++) if ($i !~ /^[0-9]+$/ || $i > 255) exit 1
    if ($1 == 10 || ($1 == 172 && $2 >= 16 && $2 <= 31) || ($1 == 192 && $2 == 168)) valid = 1
  } END { if (!valid) exit 1 }' <<< "$address" || return 1
  printf '%s\n' "$address"
}
# 在停止旧会话前确认实际地址和端口，拒绝未知配置路径或端口。
confirm_lan_access() {
  local answer config="$SERVER_ROOT/.runtime/config.env" listen="127.0.0.1:8080"
  if [ "$DEPLOY_MODE" = integration-lan ]; then
    listen="127.0.0.1:${ACADEMIC_DEBUG_PORT:-8180}"
  elif [ -L "$config" ] || [ -L "${config:h}" ]; then
    printf '%s\n' '局域网调试未启动：运行配置路径为符号链接。' >&2
    return 1
  elif [ -f "$config" ]; then
    listen="$(/usr/bin/sed -n 's/^LISTEN_ADDR=//p' "$config" | /usr/bin/tail -n 1)"
  fi
  LAN_PORT="${listen##*:}"
  if [[ "$LAN_PORT" != <-> ]] || [ "${#LAN_PORT}" -gt 5 ] || [ "$LAN_PORT" -lt 1 ] || [ "$LAN_PORT" -gt 65535 ]; then
    printf '%s\n' '局域网调试未启动：配置里的监听端口无效。' >&2
    return 1
  fi
  LAN_PORT=$((10#$LAN_PORT))
  LAN_ADDRESS="$(read_wifi_address)" || { printf '%s\n' '局域网调试未启动：Mac 的 Wi-Fi 没有可用的私网 IPv4。' >&2; return 1; }
  printf '\n仅在当前 Wi-Fi 提供 HTTPS 调试入口 https://%s:%s；请使用可信网络和合成资料。\n' "$LAN_ADDRESS" "$LAN_PORT" | jobs_prompt_filter original
  if [ -t 1 ] && jobs_prompt_color_ready; then
    printf '\033[1;31m%s\033[0m\n' '关闭此运行终端，服务将结束'
  else
    printf '%s\n' '关闭此运行终端，服务将结束'
  fi
  jobs_prompt_output printf '%s' '确认本次仅局域网访问，直接回车继续；其它输入取消：'
  IFS= read -r answer || return 130
  [ -z "$answer" ] || return 130
}
# 只读打印部署模式与工具供应链计划。
show_plan() {
  check_source
  check_platform
  printf '%s\n' '计划：自述回车 → 手输／拖入独立 JobsIM 项目根 → 选择调试或线上 → 同项目旧实例退出与解锁 → 编译与启动。'
  printf '%s\n' '调试：独立 JobsIM 与学术服务平台均使用 HTTPS，各用本轮隔离数据。'
  printf '%s\n' '线上：预检现有 JobsIM HTTPS 和私有接入令牌，正式数据与微信收款码归学术服务平台。以下单项目模式通过 --standalone 进入。'
  printf '%s\n' '本地模式（DEMO_MODE=1、PAYMENT_MODE=mock，登录页公开测试账号密码）：密码至少4字符，本机与模拟器使用回环 HTTPS。另行确认公网穿透后，隧道会严格校验本机 HTTPS 源站。'
  printf '%s\n' '默认回环仅显示本机和模拟器地址，不生成二维码。首次在浏览器或设备上信任本项目的调试 CA。'
  printf '%s\n' '局域网调试：本轮仅在 Mac 的 Wi-Fi 私网 IPv4 提供 HTTPS，密码至少12字符、模拟支付、不启动隧道。健康后输出手机页面和 API 地址，关窗回收服务。'
  printf '%s\n' '服务器模式（DEMO_MODE=0，不公开凭据）：密码至少12字符，已有短密码会重问并更新；默认回环 HTTPS，可配置正式 HTTPS 反向代理，不启动隧道或开放防火墙。'
  printf '%s\n' '静态锁部署/deploy-tools.lock.tsv仅作Bootstrap；正常选模式后查官方最新稳定Go/fzf，内网穿透模式另查cloudflared。已有工具须版本达标且健康，下载验摘要后采用项目外版本缓存。'
  printf '%s\n' '业务依赖只报告当前模块路径可用更新，独立回归后另行更新；构建使用模块外临时锁副本和-mod=readonly，不升级客户端SDK。Cloudflare Quick仅测试、无SLA、URL变动/200在途/不支持SSE；本计划未联网、查询最新、编译、下载、写配置或启动。'
}
# 模式确认后建立业务目录，取消选择时不触发。
initialize_business_runtime() {
  for runtime_target in "$SERVER_ROOT/.runtime/bin" "$SERVER_ROOT/data"; do
    [ ! -L "$runtime_target" ] || fail '拒绝业务目录符号链接。'
  done
  mkdir -p "$SERVER_ROOT/.runtime/bin"
  case "$DEPLOY_MODE" in
    integration-private|integration-lan) ;;
    *) mkdir -p "$SERVER_ROOT/data" ;;
  esac
}
# 临时访问设置只对当前子进程生效，保持原监听配置。
# 服务器公开入口使用 HTTPS，源站限定为同机回环。
prepare_server_access() {
  local server_host="${LISTEN_ADDR%:*}" server_port="${LISTEN_ADDR##*:}"
  case "$server_host" in 127.0.0.1|localhost|\[::1\]) ;; *)
    fail '服务器监听须为回环地址（127.0.0.1、localhost 或 [::1]）；公网访问请配置 HTTPS 反向代理。' ;;
  esac
  case "$server_port" in ''|*[!0-9]*) fail '服务器监听端口无效。' ;; esac
  [ "${#server_port}" -le 5 ] && [ "$server_port" -gt 0 ] && [ "$server_port" -le 65535 ] || fail '服务器监听端口须在 1 至 65535 之间。'
  LOCAL_URL="https://$LISTEN_ADDR"
  [ -n "${PUBLIC_BASE_URL:-}" ] || return 0
  case "$PUBLIC_BASE_URL" in *[[:space:][:cntrl:]]*|*'@'*|*'?'*|*'#'*|*'\'*)
    fail 'PUBLIC_BASE_URL 须为无账户、查询参数或片段的 HTTPS 地址。' ;;
  esac
  printf '%s\n' "$PUBLIC_BASE_URL" | grep -Eq '^https://(\[[[:xdigit:]:]+\]|[A-Za-z0-9]([A-Za-z0-9.-]*[A-Za-z0-9])?)(:[0-9]{1,5})?(/.*)?$' ||
    fail 'PUBLIC_BASE_URL 须为无账户、查询参数或片段的 HTTPS 地址。'
  local public_authority="${PUBLIC_BASE_URL#https://}" public_port
  public_authority="${public_authority%%/*}"
  case "$public_authority" in
    *\]) ;;
    *:*) public_port="${public_authority##*:}"
         [ "$public_port" -gt 0 ] && [ "$public_port" -le 65535 ] || fail 'PUBLIC_BASE_URL 的 HTTPS 端口须在 1 至 65535 之间。' ;;
  esac
}
prepare_selected_mode() {
  export DEMO_MODE=0
  unset LAN_DEBUG_HTTP LAN_DEBUG_HTTPS LOCAL_TLS_CERT LOCAL_TLS_KEY
  case "$DEPLOY_MODE" in
    integration-private|integration-lan)
      unset JOBS_IM_BASE_URL JOBS_IM_HOST_CHAT_TOKEN JOBS_IM_CA_FILE SHOP_PAYMENT_QR DATABASE_URL LOCAL_DEBUG_PASSWORDS PUBLIC_BASE_URL
      if [ "${ACADEMIC_DEBUG_SMTP:-0}" != 1 ]; then
        unset SMTP_HOST SMTP_PORT SMTP_USERNAME SMTP_PASSWORD SMTP_FROM SMTP_TLS_MODE
      fi
      export APP_ENV=debug PAYMENT_MODE=manual CORS_ORIGINS=''
      if [ "$DEPLOY_MODE" = integration-lan ]; then
        [ "$(read_wifi_address)" = "$LAN_ADDRESS" ] || fail 'Wi-Fi 地址已变化，请重新选择确认。'
        export LISTEN_ADDR="$LAN_ADDRESS:$LAN_PORT" LAN_DEBUG_HTTPS=1
      else
        export LISTEN_ADDR="127.0.0.1:$DEBUG_PORT"
      fi
      LOCAL_URL="https://$LISTEN_ADDR"
      log_terminal_lifetime_notice
      return 0
      ;;
    online)
      unset JOBS_IM_CA_FILE
      export APP_ENV=production PAYMENT_MODE=manual
      export JOBS_IM_BASE_URL="$ONLINE_JOBSIM_URL" JOBS_IM_HOST_CHAT_TOKEN="$ONLINE_JOBSIM_TOKEN"
      unset ONLINE_JOBSIM_TOKEN
      prepare_server_access
      return $?
      ;;
  esac
  if [ "$DEPLOY_MODE" = server ]; then prepare_server_access; return $?; fi
  if [ "$DEPLOY_MODE" = lan ]; then
    [ "$(read_wifi_address)" = "$LAN_ADDRESS" ] || fail 'Wi-Fi 地址在确认后发生变化，请重新运行并确认。'
    export APP_ENV=production PAYMENT_MODE=mock CORS_ORIGINS='' LAN_DEBUG_HTTPS=1
    export LISTEN_ADDR="$LAN_ADDRESS:$LAN_PORT"
    LOCAL_URL="https://$LISTEN_ADDR"
    log_terminal_lifetime_notice
    return 0
  fi
  [ "$DEPLOY_MODE" = local ] || [ "$DEPLOY_MODE" = private ] || return 0
  export DEMO_MODE=1
  export PAYMENT_MODE=mock
  local_port="${LISTEN_ADDR##*:}"
  case "$local_port" in ''|*[!0-9]*) fail '本地模式监听端口无效。' ;; esac
  [ "$local_port" -gt 0 ] && [ "$local_port" -le 65535 ] || fail '端口须在1至65535之间。'
  export APP_ENV=production
  export LISTEN_ADDR="127.0.0.1:$local_port"
  export CORS_ORIGINS=''
  LOCAL_URL="https://$LISTEN_ADDR"
  if [ "$DEPLOY_MODE" = private ]; then
    log_terminal_lifetime_notice
    return 0
  fi
  ensure_local_tool cloudflared
  printf '%s\n' '当前为Demo：登录页公开本次管理员和客户测试账号密码，可复制；支付为模拟成功。仅使用专用演示账户和合成数据。'
  printf '\n本地模式将创建可公网访问的临时HTTPS入口；使用刚配置的非默认密码，仅安排指定测试者和合成数据。\n'
  printf '%s\n' '不改系统代理/全局PATH/防火墙/电源/自启；网址会变，关闭本窗口或Ctrl+C撤回本次入口。'
  log_terminal_lifetime_notice
  jobs_prompt_output printf '%s' '确认发布本次临时入口，直接回车继续；其它输入取消：'
  IFS= read -r tunnel_answer || exit 130
  [ -z "$tunnel_answer" ] || exit 130
}
# 复用部署原点的调试 CA，并为本轮回环或私网 IP 签发叶证书。
prepare_debug_tls() {
  case "$DEPLOY_MODE" in
    private|lan|local|integration-private|integration-lan|server|online) ;;
    *) return 0 ;;
  esac
  local certificate_directory="$SESSION_DIR/lan-tls"
  set -- -prepare-debug-tls "$certificate_directory" -local-ca-dir "$SERVER_ROOT/.runtime/local-https-ca"
  case "$DEPLOY_MODE" in
    server|online) set -- "$@" -deployment-origin-tls ;;
    lan|integration-lan) set -- "$@" -lan-ip "$LAN_ADDRESS" ;;
  esac
  "$SERVER_ROOT/.runtime/bin/server" "$@" >> "$LOG_FILE" 2>&1 ||
    fail "本地 HTTPS 证书准备失败；见 $LOG_FILE"
  export LOCAL_TLS_CERT="$certificate_directory/server.pem" LOCAL_TLS_KEY="$certificate_directory/server.key"
}
# 会话叶私钥装入内存后不再留盘，公开 CA 留给设备信任。
cleanup_debug_tls_key() {
  [ -n "$SESSION_DIR" ] && [ -d "$SESSION_DIR/lan-tls" ] && [ ! -L "$SESSION_DIR/lan-tls" ] || return 0
  rm -f -- "$SESSION_DIR/lan-tls/server.key"
}
# 只停止本次直接启动的进程，绝不按名字或端口杀其它服务。
cleanup_owned_processes() {
  cleanup_deployment_browser
  stop_dependency_children
  trap '' INT TERM HUP
  if [ -n "${SESSION_DIR:-}" ]; then : > "$SESSION_DIR/stopping"; fi
  for owned_pid in "${OWN_TUNNEL_PID:-}" "${OWN_SERVER_PID:-}"; do
    [ -n "$owned_pid" ] || continue
    if kill -0 "$owned_pid" 2>/dev/null; then
      kill -TERM "$owned_pid" 2>/dev/null || true
    fi
  done
  cleanup_attempt=0
  while [ "$cleanup_attempt" -lt 5 ]; do
    owned_alive=0
    for owned_pid in "${OWN_TUNNEL_PID:-}" "${OWN_SERVER_PID:-}"; do
      [ -n "$owned_pid" ] || continue
      if kill -0 "$owned_pid" 2>/dev/null; then owned_alive=1; fi
    done
    [ "$owned_alive" -eq 1 ] || break
    cleanup_attempt=$((cleanup_attempt + 1))
    sleep 1
  done
  for owned_pid in "${OWN_TUNNEL_PID:-}" "${OWN_SERVER_PID:-}"; do
    [ -n "$owned_pid" ] || continue
    if kill -0 "$owned_pid" 2>/dev/null; then kill -KILL "$owned_pid" 2>/dev/null || true; fi
    wait "$owned_pid" 2>/dev/null || true
  done
  OWN_TUNNEL_PID=''
  OWN_SERVER_PID=''
  cleanup_debug_tls_key
  if [ -n "${OWN_JOBSIM_PID:-}" ]; then
    if stop_session_process "$SESSION_DIR" jobsim; then
      wait "$OWN_JOBSIM_PID" 2>/dev/null || true
      OWN_JOBSIM_PID=''
    else
      log '独立 JobsIM 未确认退出；保留其调试目录供检查。'
    fi
  fi
  if command -v qr_expire >/dev/null 2>&1; then qr_expire; fi
}
# 中断时撤回临时入口并保留数据。
handle_local_interrupt() {
  cleanup_owned_processes
  stty echo 2>/dev/null || true
  finalize_deployment_before_exit
  printf '\n本轮服务已停止；原配置和业务数据保留。\n'
  exit 130
}
# 此函数仅在后台子Shell调用；exec保留本次PID，清理只影响该隧道。
start_isolated_quick_child() {
  for tunnel_env_key in $(env | sed -n 's/^\(TUNNEL_[A-Za-z0-9_]*\)=.*/\1/p'); do
    unset "$tunnel_env_key" || exit 1
  done
  exec "$CLOUDFLARED_EXE" tunnel --config "$quick_config" --no-autoupdate --url "$LOCAL_URL" \
    --origin-ca-pool "$SESSION_DIR/lan-tls/root-ca.pem" --origin-server-name localhost
}
# 将启动错误直接显示在终端；展示副本脱敏，不改变原始诊断日志。
report_backend_start_failure() {
  if [ -f "$local_server_log" ] && [ ! -L "$local_server_log" ]; then
    log '后端启动诊断｜最近12行（已隐藏配置凭据）'
    tail -n 12 "$local_server_log" | awk '
      function redact(text, secret, at, result) {
        if (secret == "") return text
        result = ""
        while ((at = index(text, secret)) > 0) {
          result = result substr(text, 1, at - 1) "[已隐藏]"
          text = substr(text, at + length(secret))
        }
        return result text
      }
      BEGIN {
        secrets[1] = ENVIRON["DATABASE_URL"]
        secrets[2] = ENVIRON["ADMIN_PASSWORD"]
        secrets[3] = ENVIRON["DEMO_CUSTOMER_PASSWORD"]
        for (i = 1; i <= 3; i++) {
          for (j = i + 1; j <= 3; j++) {
            if (length(secrets[j]) > length(secrets[i])) {
              swap = secrets[i]; secrets[i] = secrets[j]; secrets[j] = swap
            }
          }
        }
      }
      {
        text = $0
        for (i = 1; i <= 3; i++) text = redact(text, secrets[i])
        gsub("(https?|postgres(ql)?)://[^ /@]*@", "[已隐藏认证地址]@", text)
        print text
      }
    ' | tee -a "$LOG_FILE"
  fi
  fail "$1；见 $local_server_log"
}
# 启动归属本轮的后端，并在展示任何手机入口前验证健康。
start_local_backend() {
  local ca_fingerprint local_host="${LISTEN_ADDR%:*}"
  ensure_transfer_tools
  local_host="${local_host#\[}"
  local_host="${local_host%\]}"
  if /usr/bin/nc -z -G 1 "$local_host" "${LISTEN_ADDR##*:}" >/dev/null 2>&1; then
    fail '本地端口已有可连接服务；未复用、停止或发布该服务，请核对后重试。'
  fi
  local_server_log="$LOG_FILE.server.log"
  trap handle_local_interrupt INT TERM HUP
  /bin/zsh "$SCRIPT_DIR/$(basename -- "$SCRIPT_ENTRY")" --session-child "$SESSION_DIR" server > "$local_server_log" 2>&1 &
  OWN_SERVER_PID=$!
  wait_session_child server "$OWN_SERVER_PID"
  health_attempt=0
  while [ "$health_attempt" -lt 30 ]; do
    kill -0 "$OWN_SERVER_PID" 2>/dev/null || report_backend_start_failure '本次后端已退出'
    if curl --disable --noproxy '*' --cacert "$SESSION_DIR/lan-tls/root-ca.pem" --fail --silent --max-time 1 "$LOCAL_URL/healthz" >/dev/null 2>&1; then
      kill -0 "$OWN_SERVER_PID" 2>/dev/null || report_backend_start_failure '健康响应时本次后端已退出'
      break
    fi
    health_attempt=$((health_attempt + 1))
    sleep 1
  done
  [ "$health_attempt" -lt 30 ] || report_backend_start_failure '后端健康检查超时'
  cleanup_debug_tls_key
  log_success "本机后端健康｜${LOCAL_URL}｜本次PID $OWN_SERVER_PID"
  log "首次使用本地 HTTPS，请信任公开调试 CA｜$SESSION_DIR/lan-tls/root-ca.cer"
  if ca_fingerprint="$(lc_hash "$SESSION_DIR/lan-tls/root-ca.cer")"; then
    log "调试 CA SHA-256｜$ca_fingerprint"
  fi
}
start_integrated_jobsim() {
  local ready="$JOBSIM_STATE/host-chat-ready.json" origin ca_file bearer attempt=0
  local timeout="${ACADEMIC_JOBSIM_START_TIMEOUT:-900}"
  JOBSIM_LOG="$DEBUG_RUN_ROOT/JobsIM-host-run.log"
  if [[ "$timeout" != <-> ]] || [ "${#timeout}" -gt 4 ] || [ "$timeout" -lt 1 ] || [ "$timeout" -gt 1800 ]; then
    fail 'ACADEMIC_JOBSIM_START_TIMEOUT 须为 1 至 1800 秒。'
  fi
  verify_jobsim_project "$JOBSIM_PROJECT" || fail 'JobsIM 工程来源在选择后发生变化。'
  printf '%s\n' "$JOBSIM_ENTRY" > "$SESSION_DIR/jobsim-entry"
  printf '%s\n' "$JOBSIM_STATE" > "$SESSION_DIR/jobsim-state"
  log "启动独立 JobsIM 调试｜$JOBSIM_PROJECT｜私有进度 $JOBSIM_LOG"
  /bin/zsh "$SCRIPT_DIR/$(basename -- "$SCRIPT_ENTRY")" --session-child "$SESSION_DIR" jobsim \
    </dev/null > "$JOBSIM_LOG" 2>&1 &
  OWN_JOBSIM_PID=$!
  wait_session_child jobsim "$OWN_JOBSIM_PID" || fail '独立 JobsIM 启动未登记成功。'
  while [ ! -s "$ready" ]; do
    kill -0 "$OWN_JOBSIM_PID" 2>/dev/null || fail "独立 JobsIM 调试启动失败，详情 $JOBSIM_LOG"
    [ "$attempt" -lt "$timeout" ] || fail "等待独立 JobsIM 预检超时，详情 $JOBSIM_LOG"
    if [ "$attempt" -gt 0 ] && [ $((attempt % 30)) -eq 0 ]; then log "独立 JobsIM 尚在准备（已用 ${attempt} 秒）。"; fi
    sleep 1
    attempt=$((attempt + 1))
  done
  [ -f "$ready" ] && [ ! -L "$ready" ] && [ "$(/usr/bin/stat -f '%Lp:%u' "$ready")" = "600:$EUID" ] ||
    fail '独立 JobsIM 私有连接回执归属或权限无效。'
  origin="$(/usr/bin/plutil -extract url raw -o - "$ready")" || fail '独立 JobsIM 回执缺少地址。'
  ca_file="$(/usr/bin/plutil -extract caFile raw -o - "$ready")" || fail '独立 JobsIM 回执缺少证书路径。'
  bearer="$(/usr/bin/plutil -extract bearer raw -o - "$ready")" || fail '独立 JobsIM 回执缺少接入令牌。'
  if [[ "$origin" != https://127.0.0.1:* ]] || ! valid_jobsim_origin "$origin" ||
     [ "$ca_file" != "$JOBSIM_STATE/TLS/ca.crt" ] || [ ! -f "$ca_file" ] || [ -L "$ca_file" ] ||
     [ "${ca_file:A}" != "$ca_file" ]; then
    fail '独立 JobsIM 回执的回环地址或证书归属无效。'
  fi
  probe_jobsim_host "$origin" "$bearer" "$ca_file" || fail '独立 JobsIM 回环 HTTPS、令牌或组件预检失败。'
  kill -0 "$OWN_JOBSIM_PID" 2>/dev/null || fail '通过预检后独立 JobsIM 进程已退出。'
  export JOBS_IM_BASE_URL="$origin" JOBS_IM_CA_FILE="$ca_file" JOBS_IM_HOST_CHAT_TOKEN="$bearer"
  log_success "独立 JobsIM 调试已就绪｜$origin"
}
run_jobsim_session_worker() {
  local session="$1" launcher state
  [ -f "$session/jobsim-entry" ] && [ ! -L "$session/jobsim-entry" ] &&
    [ -f "$session/jobsim-state" ] && [ ! -L "$session/jobsim-state" ] || return 1
  launcher="$(/bin/cat "$session/jobsim-entry")"
  state="$(/bin/cat "$session/jobsim-state")"
  [[ "$launcher" == /*/部署/MacOS/Deployment/【MacOS】部署JobsIM.command/【MacOS】部署JobsIM.command ]] &&
    [ -x "$launcher" ] && [ ! -L "$launcher" ] && [ "${launcher:A}" = "$launcher" ] || return 1
  [ -d "$state" ] && [ ! -L "$state" ] && [ "${state:A}" = "$state" ] &&
    [ "$(/usr/bin/stat -f '%Lp:%u' "$state")" = "700:$EUID" ] || return 1
  unset APP_ENV DEMO_MODE PAYMENT_MODE LISTEN_ADDR DATA_DIR DATABASE_URL ADMIN_PASSWORD DEMO_CUSTOMER_PASSWORD \
    LAN_DEBUG_HTTP LAN_DEBUG_HTTPS LOCAL_TLS_CERT LOCAL_TLS_KEY LOCAL_DEBUG_PASSWORDS SHOP_PAYMENT_QR JOBS_IM_BASE_URL JOBS_IM_HOST_CHAT_TOKEN JOBS_IM_CA_FILE \
    JOBS_IM_HOST_CHAT_CONFIG GOMODCACHE GOCACHE GOPROXY GOTOOLCHAIN CGO_ENABLED \
    ACADEMIC_DEBUG_SMTP SMTP_HOST SMTP_PORT SMTP_USERNAME SMTP_PASSWORD SMTP_FROM SMTP_TLS_MODE
  exec /bin/zsh "$launcher" host-run --yes --state "$state"
}
# Wi-Fi入口使用同一后端生命周期，不尝试发现或启动隧道。
run_lan_debug() {
  start_local_backend
  if ! curl --disable --noproxy '*' --cacert "$SESSION_DIR/lan-tls/root-ca.pem" --fail --silent --max-time 4 "$LOCAL_URL/client/" > /dev/null; then
    report_backend_start_failure '用户端页面无法访问，未公布手机调试地址'
  fi
  log '同一 Wi-Fi 真机调试｜手机和 Mac 连接同一 Wi-Fi，使用下方本轮实际地址。'
  log_access_url '手机浏览器｜用户端（复制下方整行）' "$LOCAL_URL/client/"
  log_admin_url '同一 Wi-Fi｜管理端' "$LOCAL_URL/admin/"
  log_access_url 'Flutter 真机｜API_BASE_URL（复制下方整行）' "$LOCAL_URL/api/v1"
  if [ -n "${OWN_JOBSIM_PID:-}" ]; then log_debug_flutter_targets; fi
  if command -v qr_display >/dev/null 2>&1; then qr_display "$LOCAL_URL" '知序｜同一 Wi-Fi 真机调试'; fi
  log_terminal_lifetime_notice
  offer_deployment_browser "$LOCAL_URL" "$SESSION_DIR/lan-tls/root-ca.cer"
  wait_debug_backend
}
# 默认回环入口面向本机和模拟器，展示可复制地址。
run_private_debug() {
  start_local_backend
  log_access_url '仅本机／模拟器｜用户端（复制下方整行）' "$LOCAL_URL/client/"
  log_admin_url '仅本机／模拟器｜管理端' "$LOCAL_URL/admin/"
  log_access_url '仅本机／模拟器｜API_BASE_URL（复制下方整行）' "$LOCAL_URL/api/v1"
  if [ -n "${OWN_JOBSIM_PID:-}" ]; then log_debug_flutter_targets; fi
  log_terminal_lifetime_notice
  offer_deployment_browser "$LOCAL_URL" "$SESSION_DIR/lan-tls/root-ca.cer"
  wait_debug_backend
}
log_debug_flutter_targets() {
  local flutter_root="$CODE_ROOT/前端/移动端/Flutter"
  log "Flutter 工程｜$flutter_root"
  if [ -f "$flutter_root/lib/main.dart" ]; then
    printf '\n付款人端（将 DEVICE_ID 换成 flutter devices 显示的设备ID）\nflutter run -d DEVICE_ID -t lib/main.dart --dart-define=API_BASE_URL=%s/api/v1\n' "$LOCAL_URL"
  fi
  if [ -f "$flutter_root/lib/main_coordinator.dart" ]; then
    printf '\n协调人员端\nflutter run -d DEVICE_ID -t lib/main_coordinator.dart --dart-define=API_BASE_URL=%s/api/v1\n' "$LOCAL_URL"
  fi
}
wait_debug_backend() {
  local server_result=0
  if [ -n "${OWN_JOBSIM_PID:-}" ]; then
    while kill -0 "$OWN_SERVER_PID" 2>/dev/null; do
      kill -0 "$OWN_JOBSIM_PID" 2>/dev/null || fail "独立 JobsIM 调试服务已退出；详情 $JOBSIM_LOG"
      sleep 1
    done
  fi
  wait "$OWN_SERVER_PID" || server_result=$?
  OWN_SERVER_PID=''
  return "$server_result"
}
# 桌面应用与选择器不接收服务密码或外部服务凭据。
clear_deployment_browser_environment() {
  unset ADMIN_PASSWORD DEMO_CUSTOMER_PASSWORD DATABASE_URL JOBS_IM_HOST_CHAT_TOKEN SHOP_PAYMENT_QR \
    SMTP_USERNAME SMTP_PASSWORD GOPROXY JOBS_IM_HOST_CHAT_CONFIG LOCAL_DEBUG_PASSWORDS
}

# 结束本轮选择器，并回收只供该菜单使用的输入与结果。
cleanup_deployment_browser() {
  if [ -n "${BROWSER_SELECTOR_PID:-}" ]; then
    local browser_parent
    browser_parent="$(ps -p "$BROWSER_SELECTOR_PID" -o ppid= 2>/dev/null | tr -d '[:space:]')"
    if [ "$browser_parent" = "$$" ]; then
      kill -TERM "$BROWSER_SELECTOR_PID" 2>/dev/null || true
      if kill -0 "$BROWSER_SELECTOR_PID" 2>/dev/null; then
        sleep 0.2
        browser_parent="$(ps -p "$BROWSER_SELECTOR_PID" -o ppid= 2>/dev/null | tr -d '[:space:]')"
        [ "$browser_parent" != "$$" ] || kill -KILL "$BROWSER_SELECTOR_PID" 2>/dev/null || true
      fi
    fi
    wait "$BROWSER_SELECTOR_PID" 2>/dev/null || true
    BROWSER_SELECTOR_PID=''
    if [ -n "${BROWSER_SELECTOR_MODE:-}" ]; then
      stty "$BROWSER_SELECTOR_MODE" </dev/tty 2>/dev/null || true
    fi
  fi
  if [ -n "${BROWSER_SELECTOR_DIR:-}" ] && [ -d "$BROWSER_SELECTOR_DIR" ] && [ ! -L "$BROWSER_SELECTOR_DIR" ]; then
    rm -f -- "$BROWSER_SELECTOR_DIR/items" "$BROWSER_SELECTOR_DIR/result" 2>/dev/null || true
    rmdir -- "$BROWSER_SELECTOR_DIR" 2>/dev/null || true
  fi
  BROWSER_SELECTOR_DIR=''
  BROWSER_SELECTOR_MODE=''
}

# 唤起桌面应用后立即回到部署终端，桌面应用不属于服务清理范围。
open_deployment_target() (
  clear_deployment_browser_environment
  if [ "$TARGET_OS" = darwin ]; then
    if [ "$1" = certificate ]; then /usr/bin/open -a "Keychain Access" "$2"; else /usr/bin/open "$2"; fi
  else
    (nohup "$browser_opener" "$2" </dev/null >/dev/null 2>&1 ||
      log '桌面未能打开所选内容，请使用已显示的访问地址或证书路径。') &
  fi
)
# 已就绪的访问地址只在有桌面的交互终端提供手动打开。
offer_deployment_browser() {
  [ -t 0 ] && [ -t 1 ] && [ "${TERM:-dumb}" != dumb ] &&
    [ -z "${SSH_CONNECTION:-}${SSH_TTY:-}" ] && [ "${IS_SOURCETREE_RUNTIME:-0}" != 1 ] &&
    [ -n "${FZF_EXE:-}" ] && [ -x "$FZF_EXE" ] || return 0
  local browser_base="${1%/}" browser_ca="${2:-}" browser_opener
  local browser_choice browser_status browser_http browser_attempt browser_tab browser_item
  if [ "$TARGET_OS" = darwin ]; then
    [ -x /usr/bin/open ] || return 0
  else
    [ -n "${DISPLAY:-}${WAYLAND_DISPLAY:-}" ] || return 0
    browser_opener="$(command -v xdg-open)" || return 0
  fi
  case "$browser_base" in https://?*) ;; *) return 0;; esac
  case "$browser_base" in *[[:space:][:cntrl:]]*|*'@'*|*'?'*|*'#'*|*'\'*) return 0;; esac

  if [ -z "$browser_ca" ]; then
    # 正式网址与公网隧道只使用系统信任，且不把未就绪地址交给浏览器。
    if ! command -v curl >/dev/null 2>&1; then return 0; fi
    for browser_attempt in 1 2 3; do
      browser_http="$(curl --disable --fail --silent --output /dev/null --max-time 2 --write-out '%{http_code}' "$browser_base/healthz")" || browser_http=''
      [ "$browser_http" != 200 ] || break
      [ "$browser_attempt" = 3 ] || sleep 1
    done
    [ "$browser_http" = 200 ] || { log '浏览器菜单已跳过：本轮访问地址尚未通过健康检查。'; return 0; }
  else
    # 部署专用 CA 的校验成功不能代替系统或独立浏览器的证书信任。
    browser_http="$(curl --disable --noproxy '*' --proto '=https' --fail --silent --output /dev/null --max-time 2 --write-out '%{http_code}' "$browser_base/healthz")" || browser_http=''
    if [ "$browser_http" != 200 ]; then
      log '系统尚未验证本地 HTTPS 证书。首次访问可先打开公开 CA 并核对指纹；已在浏览器单独设置信任时，可直接选择页面。'
    fi
  fi

  browser_tab="$(printf '\t')"
  set -- "skip${browser_tab}不打开浏览器（默认）"
  if [ -n "${CLIENT_STATIC_DIR:-}" ] && [ -f "$CLIENT_STATIC_DIR/index.html" ]; then
    set -- "$@" "client${browser_tab}打开前端用户页"
  fi
  if [ -n "${ADMIN_STATIC_DIR:-}" ] && [ -f "$ADMIN_STATIC_DIR/index.html" ]; then
    set -- "$@" "admin${browser_tab}打开后端管理页"
  fi
  [ "$#" -ne 3 ] || set -- "$@" "both${browser_tab}打开前端用户页和后端管理页"
  if [ -n "$browser_ca" ] && [ -f "$browser_ca" ] && [ ! -L "$browser_ca" ]; then
    set -- "$@" "certificate${browser_tab}打开公开调试 CA，手动设置信任"
  fi
  [ "$#" -gt 1 ] || return 0

  BROWSER_SELECTOR_MODE="$(stty -g </dev/tty 2>/dev/null)" || return 0
  log_success '部署成功｜可选择打开前端用户页或后端管理页。'
  BROWSER_SELECTOR_DIR="$(mktemp -d "${TMPDIR:-/tmp}/academic-browser.XXXXXXXX")" || return 0
  if ! printf '%s\n' "$@" > "$BROWSER_SELECTOR_DIR/items"; then cleanup_deployment_browser; return 0; fi
  while :; do
    (
      clear_deployment_browser_environment
      run_deployment_selector '浏览器访问' '↑/↓ 选择、回车确认；Esc 跳过，服务继续运行'
    ) < "$BROWSER_SELECTOR_DIR/items" > "$BROWSER_SELECTOR_DIR/result" &
    BROWSER_SELECTOR_PID=$!
    while kill -0 "$BROWSER_SELECTOR_PID" 2>/dev/null; do
      if ! kill -0 "$OWN_SERVER_PID" 2>/dev/null ||
        { [ -n "${OWN_TUNNEL_PID:-}" ] && ! kill -0 "$OWN_TUNNEL_PID" 2>/dev/null; } ||
        { [ -n "${OWN_JOBSIM_PID:-}" ] && ! kill -0 "$OWN_JOBSIM_PID" 2>/dev/null; }; then
        cleanup_deployment_browser
        return 0
      fi
      sleep 0.2
    done
    browser_status=0
    wait "$BROWSER_SELECTOR_PID" || browser_status=$?
    BROWSER_SELECTOR_PID=''
    case "$browser_status" in
      1|130) break ;;
      0) ;;
      *) log "浏览器菜单暂不可用（fzf 退出码 $browser_status）；请复制已显示的访问地址。"; break ;;
    esac
    browser_choice="$(cat "$BROWSER_SELECTOR_DIR/result")" || break
    # fzf 只能打开本轮菜单中确实提供的对象。
    for browser_item do
      [ "${browser_item%%"$browser_tab"*}" != "$browser_choice" ] || break
    done
    [ "${browser_item%%"$browser_tab"*}" = "$browser_choice" ] || break
    kill -0 "$OWN_SERVER_PID" 2>/dev/null || break
    [ -z "${OWN_TUNNEL_PID:-}" ] || kill -0 "$OWN_TUNNEL_PID" 2>/dev/null || break
    [ -z "${OWN_JOBSIM_PID:-}" ] || kill -0 "$OWN_JOBSIM_PID" 2>/dev/null || break
    case "$browser_choice" in
      skip) break ;;
      certificate)
        [ -f "$browser_ca" ] && [ ! -L "$browser_ca" ] || break
        log '请核对 SHA-256 指纹，在证书界面确认信任后回到本菜单。'
        open_deployment_target certificate "$browser_ca" ||
          log '未能打开公开调试 CA，请使用已显示的文件路径。'
        ;;
      client|admin|both)
        if [ "$browser_choice" != admin ]; then
          open_deployment_target page "$browser_base/client/" || log '前端用户页未能打开，请复制访问地址。'
        fi
        if [ "$browser_choice" != client ]; then
          open_deployment_target page "$browser_base/admin/" || log '后端管理页未能打开，请复制访问地址。'
        fi
        break
        ;;
    esac
  done
  cleanup_deployment_browser
}
# 已核实本轮后端后，再维持免费隧道。
run_local_with_tunnel() {
  start_local_backend
  local_tunnel_log="$LOG_FILE.tunnel.log"
  [ ! -e "$quick_config" ] && [ ! -L "$quick_config" ] || fail '本次隧道配置路径已存在，保留原文件。'
  (set -C; printf '{}\n' > "$quick_config") || fail '无法建立本次空隧道配置。'
  record_session_runtime
  /bin/zsh "$SCRIPT_DIR/$(basename -- "$SCRIPT_ENTRY")" --session-child "$SESSION_DIR" tunnel > "$local_tunnel_log" 2>&1 &
  OWN_TUNNEL_PID=$!
  wait_session_child tunnel "$OWN_TUNNEL_PID"
  local browser_offered=0
  public_url=''
  tunnel_wait=0
  tunnel_timeout="${TUNNEL_START_TIMEOUT:-45}"
  case "$tunnel_timeout" in ''|*[!0-9]*) fail 'TUNNEL_START_TIMEOUT必须为1至300秒。' ;; esac
  [ "$tunnel_timeout" -gt 0 ] && [ "$tunnel_timeout" -le 300 ] || fail 'TUNNEL_START_TIMEOUT必须为1至300秒。'
  log "临时隧道日志｜${local_tunnel_log}｜正在等待随机HTTPS地址；Ctrl+C停止。"
  while kill -0 "$OWN_SERVER_PID" 2>/dev/null && kill -0 "$OWN_TUNNEL_PID" 2>/dev/null; do
    latest_public_url="$(grep -Eo 'https://[a-zA-Z0-9-]+\.trycloudflare\.com' "$local_tunnel_log" | tail -n 1 || true)"
    if [ -n "$latest_public_url" ] && [ "$latest_public_url" != "$public_url" ]; then
      public_url="$latest_public_url"
      if [ -n "$public_url" ]; then
        log_access_url '公网临时地址｜用户端（复制下方整行）' "$public_url/client/"
        log_admin_url '公网临时地址｜管理端（复制下方整行）' "$public_url/admin/"
        if command -v qr_display >/dev/null 2>&1; then qr_display "$public_url" '知序｜公网临时访问入口'; fi
        log_terminal_lifetime_notice
        log '地址已生成不等于公网验收；请用手机移动网络验证真实登录/写入/重读和文件权限。'
        if [ "$browser_offered" = 0 ]; then
          browser_offered=1
          offer_deployment_browser "$public_url"
        fi
      fi
    fi
    if [ -z "$public_url" ]; then
      tunnel_wait=$((tunnel_wait + 1))
      [ "$tunnel_wait" -lt "$tunnel_timeout" ] || fail "隧道地址等待超时；检查网络/Cloudflare可达性，或按平台README改用cpolar；见 $local_tunnel_log"
    fi
    sleep 1
  done
  fail "本次后端或隧道已退出，将回收另一子进程；后端日志 ${local_server_log}；隧道日志 $local_tunnel_log"
}
# 接管窗口单独互斥，两个新入口不能同时停止或接管同一旧实例。
acquire_restart_lock() {
  lc_context || return 1
  RESTART_LOCK="$LC_ROOT/restart.guard"
  mkdir -p "$LC_ROOT" || return 1
  [ ! -L "$RESTART_LOCK" ] || { lc_message '启动未完成：接管锁为符号链接。'; return 1; }
  [ ! -e "$RESTART_LOCK" ] || [ -f "$RESTART_LOCK" ] || return 1
  for restart_target in "$LC_STATE/processes" "$LC_STATE/sessions"; do [ ! -L "$restart_target" ] || return 1; done
  : >> "$RESTART_LOCK" || return 1
  zmodload zsh/system || return 1
  zsystem flock -t 0 -f RESTART_LOCK_FD "$RESTART_LOCK" || { lc_message '启动未完成：另一入口正在接管旧实例，请稍后重试。'; return 1; }
  RESTART_LOCK_HELD=1
}
release_restart_lock() {
  [ "${RESTART_LOCK_HELD:-0}" = 1 ] || return 0
  zsystem flock -u "$RESTART_LOCK_FD" || return 1
  RESTART_LOCK_HELD=0
}
# 只使用登记的启动时间和命令行；PID复用时不向新进程发送信号。
stop_session_process() {
  local records="$1" role="$2" registered_pid registered_identity current_identity verified_identity attempt stop_limit=5
  [ -f "$records/$role.pid" ] || return 0
  [ ! -L "$records/$role.pid" ] && [ -f "$records/$role.identity" ] && [ ! -L "$records/$role.identity" ] || return 1
  registered_pid="$(cat "$records/$role.pid")"
  case "$registered_pid" in ''|*[!0-9]*|0|1) return 1;; esac
  [ "$registered_pid" != "$$" ] || return 1
  registered_identity="$(cat "$records/$role.identity")"
  [ -n "$registered_identity" ] || return 1
  current_identity="$(lc_identity "$registered_pid" || true)"
  [ -n "$current_identity" ] || return 0
  lc_identity_matches "$registered_pid" "$registered_identity" "$current_identity" || { lc_message "进程身份已变化，保留并停止交接：$role"; return 1; }
  verified_identity="$current_identity"
  [ "$(lc_identity "$registered_pid" || true)" = "$verified_identity" ] || return 1
  kill -TERM "$registered_pid" 2>/dev/null || return 1
  attempt=0
  if [ "$role" = jobsim ]; then stop_limit=25; fi
  while [ "$attempt" -lt "$stop_limit" ]; do
    current_identity="$(lc_identity "$registered_pid" || true)"
    [ "$current_identity" = "$verified_identity" ] || return 0
    sleep 1
    attempt=$((attempt + 1))
  done
  # 仅独占的子进程可在宽限期后强制回收；部署Shell须先完成资源封存。
  [ "$role" != wrapper ] || return 1
  [ "$(lc_identity "$registered_pid" || true)" != "$verified_identity" ] || kill -KILL "$registered_pid" 2>/dev/null || return 1
  attempt=0
  while [ "$(lc_identity "$registered_pid" || true)" = "$verified_identity" ]; do
    [ "$attempt" -lt 5 ] || return 1
    sleep 0.2
    attempt=$((attempt + 1))
  done
}
# 旧相对路径只有同时核对当前工程工作目录，才可认作同一部署入口。
is_previous_deployment_entry() {
  local pid="$1" saved_identity="$2" entry="$SCRIPT_DIR/$(basename -- "$SCRIPT_ENTRY")"
  local command_line owner_directory project_root="${DEPLOY_ROOT:h}" relative_entry session
  command_line="$(LC_ALL=en_US.UTF-8 /bin/ps -ww -p "$pid" -o args= 2>/dev/null)" || return 1
  case "$command_line" in *" $entry"|*" $entry --standalone") return 0;; esac
  relative_entry="${entry#"$project_root"/}"
  [ "$relative_entry" != "$entry" ] || return 1
  case "$command_line" in
    *" $relative_entry"|*" ./$relative_entry"|*" $relative_entry --standalone"|*" ./$relative_entry --standalone") ;;
    *) return 1;;
  esac
  owner_directory="$(LC_ALL=en_US.UTF-8 /usr/sbin/lsof -a -p "$pid" -d cwd -Fn 2>/dev/null | sed -n 's/^n//p')" || return 1
  [ "$owner_directory" = "$project_root" ] || [ "$owner_directory" = "$SERVER_ROOT" ] || return 1
  for session in "$LC_STATE"/sessions/session.*(N); do
    [ -d "$session" ] && [ ! -L "$session" ] &&
      [ -f "$session/wrapper.pid" ] && [ ! -L "$session/wrapper.pid" ] &&
      [ -f "$session/wrapper.identity" ] && [ ! -L "$session/wrapper.identity" ] &&
      [ "$(cat "$session/wrapper.pid")" = "$pid" ] &&
      [ "$(cat "$session/wrapper.identity")" = "$saved_identity" ] && return 0
  done
  return 1
}
# 旧锁必须对应本目录登记的部署Shell，反部署和未知操作均保留。
stop_previous_deployment() {
  local old_pid old_identity old_now attempt wrapper_records="$LC_STATE/processes/wrapper"
  if [ -d "$LC_LOCK" ]; then
    [ -f "$LC_LOCK/pid" ] && [ ! -L "$LC_LOCK/pid" ] && [ -f "$LC_LOCK/identity" ] && [ ! -L "$LC_LOCK/identity" ] || { lc_message '启动未完成：旧锁缺少身份记录，保留现场。'; return 1; }
    old_pid="$(cat "$LC_LOCK/pid")"
    old_identity="$(cat "$LC_LOCK/identity")"
    case "$old_pid" in ''|*[!0-9]*|0|1) return 1;; esac
    [ -n "$old_identity" ] || return 1
    old_now="$(lc_identity "$old_pid" || true)"
    if [ -n "$old_now" ]; then
      lc_identity_matches "$old_pid" "$old_identity" "$old_now" || { lc_message '启动未完成：旧锁PID身份已变化，未停止该进程。'; return 1; }
      [ -f "$wrapper_records.pid" ] && [ ! -L "$wrapper_records.pid" ] &&
        [ -f "$wrapper_records.identity" ] && [ ! -L "$wrapper_records.identity" ] &&
        [ "$(cat "$wrapper_records.pid")" = "$old_pid" ] &&
        [ "$(cat "$wrapper_records.identity")" = "$old_identity" ] || { lc_message '启动未完成：持锁者不是登记的部署实例，可能正在反部署，保留现场。'; return 1; }
      is_previous_deployment_entry "$old_pid" "$old_identity" || { lc_message '启动未完成：旧进程不属于当前部署入口。'; return 1; }
      [ "$(lc_identity "$old_pid" || true)" = "$old_now" ] || return 1
      lc_message "正在停止上轮部署（PID ${old_pid}），等待服务退出和资源封存。"
      kill -TERM "$old_pid" 2>/dev/null || return 1
      attempt=0
      while [ "$(lc_identity "$old_pid" || true)" = "$old_now" ]; do
        [ "$attempt" -lt 180 ] || { lc_message '启动未完成：上轮部署尚未退出；未启动第二个实例。'; return 1; }
        if [ "$attempt" -gt 0 ] && [ $((attempt % 10)) -eq 0 ]; then lc_message '仍在等待上轮安全退出与解锁。'; fi
        sleep 1
        attempt=$((attempt + 1))
      done
    fi
  fi
  # SIGKILL后的独立守护先回收旧子进程并封存，接管者不能抢先改写记录。
  if [ -f "$LC_STATE/processes/guard.pid" ]; then
    local guard_pid guard_identity guard_now
    guard_pid="$(cat "$LC_STATE/processes/guard.pid")"
    guard_identity="$(cat "$LC_STATE/processes/guard.identity" 2>/dev/null)"
    case "$guard_pid" in ''|*[!0-9]*|0|1) return 1;; esac
    attempt=0
    guard_now="$(lc_identity "$guard_pid" || true)"
    if lc_identity_matches "$guard_pid" "$guard_identity" "$guard_now"; then
      while [ "$(lc_identity "$guard_pid" || true)" = "$guard_now" ]; do
        [ "$attempt" -lt 40 ] || { lc_message '启动未完成：旧会话守护尚未完成回收。'; return 1; }
        sleep 1
        attempt=$((attempt + 1))
      done
    fi
  fi
  stop_session_process "$LC_STATE/processes" tunnel && stop_session_process "$LC_STATE/processes" server &&
    stop_session_process "$LC_STATE/processes" jobsim
}
# 每个会话保存独立身份副本，旧守护不会读到下一轮新PID。
record_session_process() {
  lc_record_process "$1" "$2" || return 1
  if [ -n "${SESSION_DIR:-}" ]; then
    cp "$LC_STATE/processes/$1.identity" "$SESSION_DIR/$1.identity" || return 1
    cp "$LC_STATE/processes/$1.pid" "$SESSION_DIR/$1.pid" || return 1
  fi
}
record_session_runtime() {
  [ -n "${SESSION_DIR:-}" ] || return 0
  printf '%s\n' "$LOG_FILE" > "$SESSION_DIR/log-path"
  printf '%s\n' "${quick_config:-}" > "$SESSION_DIR/quick-path"
  printf '%s\n' "${QR_OUTPUT:-}" > "$SESSION_DIR/qr-path"
  printf '%s\n' "${QR_BIN:-}" > "$SESSION_DIR/qr-bin"
  printf '%s\n' "${CLOUDFLARED_EXE:-}" > "$SESSION_DIR/tunnel-bin"
  printf '%s\n' "${LOCAL_URL:-}" > "$SESSION_DIR/local-url"
}
# 业务启动前由独立Shell先登记自身，消除主Shell在fork与登记之间消失的窗口。
run_session_child() {
  lc_context || return 1
  SESSION_DIR="$1"
  local child_role="$2" wrapper_pid wrapper_identity
  case "$SESSION_DIR" in "$LC_STATE"/sessions/session.*) ;; *) return 1;; esac
  case "$child_role" in server|tunnel|jobsim) ;; *) return 1;; esac
  [ -d "$SESSION_DIR" ] && [ ! -L "$SESSION_DIR" ] && [ ! -L "$LC_STATE/sessions" ] || return 1
  SESSION_WORKER_PID=''
  trap 'stop_service_worker "$child_role"; exit 130' INT TERM HUP
  wrapper_pid="$(cat "$SESSION_DIR/wrapper.pid")"
  wrapper_identity="$(cat "$SESSION_DIR/wrapper.identity")"
  [ -n "$wrapper_identity" ] && [ "$(lc_identity "$wrapper_pid" || true)" = "$wrapper_identity" ] || return 1
  [ ! -f "$SESSION_DIR/stopping" ] && [ ! -f "$SESSION_DIR/closed" ] || return 1
  record_session_process "$child_role" "$$" || return 1
  [ "$(lc_identity "$wrapper_pid" || true)" = "$wrapper_identity" ] && [ ! -f "$SESSION_DIR/stopping" ] && [ ! -f "$SESSION_DIR/closed" ] || return 1
  case "$child_role" in
    server) "$SERVER_ROOT/.runtime/bin/server" & ;;
    tunnel)
      CLOUDFLARED_EXE="$(cat "$SESSION_DIR/tunnel-bin")"
      quick_config="$(cat "$SESSION_DIR/quick-path")"
      LOCAL_URL="$(cat "$SESSION_DIR/local-url")"
      start_isolated_quick_child &
      ;;
    jobsim) run_jobsim_session_worker "$SESSION_DIR" & ;;
  esac
  SESSION_WORKER_PID=$!
  local worker_result=0
  wait "$SESSION_WORKER_PID" || worker_result=$?
  SESSION_WORKER_PID=''
  return "$worker_result"
}
stop_service_worker() {
  trap '' INT TERM HUP
  local worker_pid="${SESSION_WORKER_PID:-$!}" attempt=0 worker_state max_attempt=15
  if [ "${1:-}" = jobsim ]; then max_attempt=100; fi
  [ -n "$worker_pid" ] || return 0
  kill -TERM "$worker_pid" 2>/dev/null || true
  while kill -0 "$worker_pid" 2>/dev/null && [ "$attempt" -lt "$max_attempt" ]; do
    worker_state="$(ps -p "$worker_pid" -o stat= 2>/dev/null || true)"
    case "$worker_state" in *Z*) break;; esac
    sleep 0.2
    attempt=$((attempt + 1))
  done
  if kill -0 "$worker_pid" 2>/dev/null; then kill -KILL "$worker_pid" 2>/dev/null || true; fi
  wait "$worker_pid" 2>/dev/null || true
  SESSION_WORKER_PID=''
}
wait_session_child() {
  local child_role="$1" child_pid="$2" attempt=0
  while [ "$(cat "$SESSION_DIR/$child_role.pid" 2>/dev/null)" != "$child_pid" ] && [ "$attempt" -lt 30 ]; do
    kill -0 "$child_pid" 2>/dev/null || return 1
    sleep 0.1
    attempt=$((attempt + 1))
  done
  [ "$(cat "$SESSION_DIR/$child_role.pid" 2>/dev/null)" = "$child_pid" ] || return 1
}
finish_session_guard() {
  [ -n "${SESSION_DIR:-}" ] || return 0
  : > "$SESSION_DIR/closed"
  if [ -n "${OWN_GUARD_PID:-}" ]; then
    stop_session_process "$LC_STATE/processes" guard || true
    wait "$OWN_GUARD_PID" 2>/dev/null || true
    OWN_GUARD_PID=''
  fi
}
start_session_guard() {
  mkdir -p "$LC_STATE/sessions" || return 1
  SESSION_DIR="$(mktemp -d "$LC_STATE/sessions/session.XXXXXX")" || return 1
  record_session_process wrapper "$$" || return 1
  local terminal_parent
  terminal_parent="$(ps -p "$$" -o ppid= | tr -d ' ')"
  printf '%s\n' "$terminal_parent" > "$SESSION_DIR/parent.pid"
  lc_identity "$terminal_parent" > "$SESSION_DIR/parent.identity" || return 1
  record_session_runtime
  if [ "${LC_CACHE_ACTIVE:-0}" = 1 ]; then lc_cache_register_session || return 1; fi
  trap '' HUP
  /bin/zsh "$SCRIPT_DIR/$(basename -- "$SCRIPT_ENTRY")" --session-guard "$SESSION_DIR" </dev/null >/dev/null 2>&1 &
  OWN_GUARD_PID=$!
  trap handle_deployment_interrupt HUP
  local attempt=0
  while [ ! -s "$SESSION_DIR/guard.identity" ] && [ "$attempt" -lt 30 ]; do sleep 0.1; attempt=$((attempt + 1)); done
  [ -s "$SESSION_DIR/guard.identity" ] || { printf '%s\n' '会话守护未就绪，未启动业务。' >&2; return 1; }
  cp "$SESSION_DIR/guard.pid" "$LC_STATE/processes/guard.pid"
  cp "$SESSION_DIR/guard.identity" "$LC_STATE/processes/guard.identity"
}
# 仅内部子进程入口；脱离终端后仍可回收被SIGKILL的部署Shell所留子进程。
run_session_guard() {
  lc_context || return 1
  SESSION_DIR="$1"
  case "$SESSION_DIR" in "$LC_STATE"/sessions/session.*) ;; *) return 1;; esac
  [ -d "$SESSION_DIR" ] && [ ! -L "$SESSION_DIR" ] && [ ! -L "$LC_STATE/sessions" ] || return 1
  trap '' HUP INT
  trap 'exit 0' TERM
  local wrapper_pid wrapper_identity parent_pid parent_identity now
  wrapper_pid="$(cat "$SESSION_DIR/wrapper.pid")"
  wrapper_identity="$(cat "$SESSION_DIR/wrapper.identity")"
  parent_pid="$(cat "$SESSION_DIR/parent.pid")"
  parent_identity="$(cat "$SESSION_DIR/parent.identity")"
  case "$wrapper_pid:$parent_pid" in *[!0-9:]*|:*|*:) return 1;; esac
  [ "$wrapper_pid" -gt 1 ] && [ -n "$wrapper_identity" ] || return 1
  printf '%s\n' "$$" > "$SESSION_DIR/guard.pid"
  lc_identity "$$" > "$SESSION_DIR/guard.identity"
  while [ ! -f "$SESSION_DIR/closed" ]; do
    now="$(lc_identity "$wrapper_pid" || true)"
    if [ "$now" = "$wrapper_identity" ] && [ "$(lc_identity "$parent_pid" || true)" = "$parent_identity" ]; then sleep 1; continue; fi
    if [ "$now" = "$wrapper_identity" ] && [ ! -f "$SESSION_DIR/stopping" ]; then kill -TERM "$wrapper_pid" 2>/dev/null || true; fi
    stop_session_process "$SESSION_DIR" tunnel || return 1
    stop_session_process "$SESSION_DIR" server || return 1
    stop_session_process "$SESSION_DIR" jobsim || return 1
    if [ "$(lc_identity "$wrapper_pid" || true)" = "$wrapper_identity" ]; then sleep 1; continue; fi
    # 旧主进程确已结束，且仍持有原锁时，才封存它自己的运行资料。
    [ "$(cat "$LC_LOCK/pid" 2>/dev/null)" = "$wrapper_pid" ] && [ "$(cat "$LC_LOCK/identity" 2>/dev/null)" = "$wrapper_identity" ] || return 0
    cleanup_debug_tls_key || return 1
    LOG_FILE="$(cat "$SESSION_DIR/log-path")"
    quick_config="$(cat "$SESSION_DIR/quick-path")"
    QR_OUTPUT="$(cat "$SESSION_DIR/qr-path")"
    local qr_binary
    qr_binary="$(cat "$SESSION_DIR/qr-bin")"
    case "$QR_OUTPUT:$qr_binary" in "$SERVER_ROOT"/.runtime/access-qr.*:"$SERVER_ROOT"/.runtime/bin/deployqr)
      if [ -d "$QR_OUTPUT" ] && [ ! -L "$QR_OUTPUT" ] && [ -x "$qr_binary" ] && [ ! -L "$qr_binary" ]; then "$qr_binary" --expire --output-dir "$QR_OUTPUT" >> "$LOG_FILE" 2>&1 || return 1; fi;;
    esac
    # 主Shell已消失且原锁身份复核通过，仅恢复本会话已核验的缓存封口资格。
    if [ -f "$SESSION_DIR/cache-root" ]; then
      lc_cache_root || return 1
      [ "$(cat "$SESSION_DIR/cache-root")" = "$LC_CACHE_ROOT" ] && [ "$(cat "$LC_STATE/cache-origin/root" 2>/dev/null)" = "$LC_CACHE_ROOT" ] && [ -f "$LC_STATE/cache-origin/before.tsv" ] || return 1
      LC_CACHE_ACTIVE=1
      lc_cache_seal || return 1
    fi
    LC_LOCK_HELD=1 lc_finalize_resources || return 1
    [ "$(cat "$LC_LOCK/pid" 2>/dev/null)" = "$wrapper_pid" ] && [ "$(cat "$LC_LOCK/identity" 2>/dev/null)" = "$wrapper_identity" ] || return 1
    rm -f "$LC_LOCK/pid" "$LC_LOCK/identity" && rmdir "$LC_LOCK" || return 1
    return 0
  done
}
# 根据已确认模式运行，服务器路线不建立公网入口。
run_selected_mode() {
  case "$DEPLOY_MODE" in
    private) run_private_debug ;;
    local) run_local_with_tunnel ;;
    lan) run_lan_debug ;;
    server|online) run_server ;;
    integration-private|integration-lan)
      start_integrated_jobsim
      printf '\n本轮学术服务平台调试账号（仅此终端显示）\n付款人 customer：%s\n协调人员 admin：%s\n' "$DEMO_CUSTOMER_PASSWORD" "$ADMIN_PASSWORD"
      if [ "$DEPLOY_MODE" = integration-lan ]; then run_lan_debug; else run_private_debug; fi
      ;;
  esac
}

# 编排自述、模式选择、环境准备与本目录部署。
# 机器缓存按项目路径独立归属；同一原点负责精确恢复，不接管共享工具。
dependency_cache_context() {
  lc_cache_root || fail '无法核验外置缓存路径。'
  DEPENDENCY_CACHE_ROOT="$LC_CACHE_ROOT"
  dependency_plain_path "$DEPENDENCY_CACHE_ROOT" || fail '依赖缓存路径或祖先为链接，未继续。'
  case "$DEPENDENCY_CACHE_ROOT/" in "$SERVER_ROOT/"*) fail '依赖缓存必须位于工程外。';; esac
}
# 目录本身及祖先都不能由链接改变真实写入范围。
dependency_plain_path() {
  local dependency_path="$1"
  while :; do
    [ ! -L "$dependency_path" ] || return 1
    [ "$dependency_path" != / ] || return 0
    dependency_path="$(dirname -- "$dependency_path")"
  done
}
# Bootstrap比较只需标准Go版本；最终比较统一使用官方元数据工具。
bootstrap_go_healthy() {
  [ -n "$1" ] && [ -x "$1" ] || return 1
  local dependency_version
  dependency_version="$("$1" version 2>/dev/null | awk '{print $3}')" || return 1
  printf '%s\n' "$dependency_version" | awk 'BEGIN{FS="."} /^go[0-9]+\.[0-9]+\.[0-9]+$/ {sub(/^go/,"",$1);exit !($1>1 || ($1==1 && $2>=24))} !/^go[0-9]+\.[0-9]+\.[0-9]+$/ {exit 1}' || return 1
  GO_EXE="$1"
}
# 在父Shell登记实际子进程，取消时只回收本轮子树，避免命令替换隐藏PID。
run_dependency_child() {
  local dependency_output="$1" dependency_code download_wait=0 started now elapsed next_notice=5
  shift
  if [ "${1:-}" = --download ]; then
    download_wait=1
    shift
    started="$(date +%s)"
    log '依赖下载｜正在传输，按 Ctrl+C 可取消。' || return 1
  fi
  "$@" > "$dependency_output" 2>> "$LOG_FILE" &
  DEPENDENCY_CHILD_PID=$!
  while [ "$download_wait" -eq 1 ] && kill -0 "$DEPENDENCY_CHILD_PID" 2>/dev/null; do
    sleep 0.2
    now="$(date +%s)"
    elapsed=$((now - started))
    if [ "$elapsed" -ge "$next_notice" ]; then
      log "依赖下载｜命令仍在运行，已用 ${elapsed}s" || return 1
      next_notice=$((elapsed + 5))
    fi
  done
  if wait "$DEPENDENCY_CHILD_PID"; then dependency_code=0; else dependency_code=$?; fi
  if [ "$download_wait" -eq 1 ] && [ "$dependency_code" -eq 0 ]; then
    now="$(date +%s)"
    log "依赖下载｜传输结束，用时 $((now - started))s，正在核对完整性。" || return 1
  fi
  DEPENDENCY_CHILD_PID=''
  return "$dependency_code"
}
# 前台轮询本轮已登记的编译进程，退出由原信号清理统一负责。
wait_for_build() {
  local stage="$1" code=0 now elapsed next_notice=5
  BUILD_STAGE_NAME="$stage"
  BUILD_STAGE_STARTED="$(date +%s)"
  log "编译阶段｜${stage}｜开始"
  while kill -0 "$DEPENDENCY_CHILD_PID" 2>/dev/null; do
    sleep 0.2
    now="$(date +%s)"
    elapsed=$((now - BUILD_STAGE_STARTED))
    if [ -t 1 ] && [ "$elapsed" -ge "$next_notice" ]; then
      log "编译阶段｜${stage}｜进行中，已用 ${elapsed}s"
      next_notice=$((elapsed + 5))
    fi
  done
  wait "$DEPENDENCY_CHILD_PID" || code=$?
  DEPENDENCY_CHILD_PID=''
  now="$(date +%s)"
  elapsed=$((now - BUILD_STAGE_STARTED))
  BUILD_STAGE_NAME=''
  if [ "$code" -eq 0 ]; then
    log_success "编译阶段｜${stage}｜完成，用时 ${elapsed}s"
  else
    log "编译阶段｜${stage}｜失败（退出码 ${code}），用时 ${elapsed}s"
  fi
  return "$code"
}
# 子树按当前父子关系逐层停止；PID不再属于本Shell时不发送信号。
stop_dependency_pid() {
  local dependency_pid="$1" dependency_parent="$2" dependency_actual dependency_child
  dependency_actual="$(ps -p "$dependency_pid" -o ppid= 2>/dev/null | tr -d ' ')"
  [ "$dependency_actual" = "$dependency_parent" ] || return 0
  for dependency_child in $(ps ax -o pid= -o ppid= | awk -v parent="$dependency_pid" '$2==parent {print $1}'); do
    stop_dependency_pid "$dependency_child" "$dependency_pid"
  done
  kill -TERM "$dependency_pid" 2>/dev/null || true
  kill -KILL "$dependency_pid" 2>/dev/null || true
}
# 与既有服务清理并列，只处理本次获取/检查子进程。
stop_dependency_children() {
  if [ -n "${DEPENDENCY_CHILD_PID:-}" ]; then
    stop_dependency_pid "$DEPENDENCY_CHILD_PID" "${BASHPID:-$$}"
    wait "$DEPENDENCY_CHILD_PID" 2>/dev/null || true
    DEPENDENCY_CHILD_PID=''
    if [ -n "${BUILD_STAGE_NAME:-}" ]; then
      elapsed_build=$(( $(date +%s) - BUILD_STAGE_STARTED ))
      log "编译阶段｜${BUILD_STAGE_NAME}｜已取消，用时 ${elapsed_build}s"
      BUILD_STAGE_NAME=''
    fi
  fi
}
# 单次传输有界，临时网络失败持续退避；固定资源错误与摘要失败不重试。
download_dependency() {
  local dependency_url="$1" dependency_archive="$2" dependency_http dependency_code dependency_delay=1
  while :; do
    if run_dependency_child "$dependency_archive.http" --download curl --fail --location --proto '=https' --tlsv1.2 --connect-timeout 15 --max-time 1200 --continue-at - --write-out '%{http_code}' "$dependency_url" -o "$dependency_archive"; then return 0; else dependency_code=$?; fi
    dependency_http="$(cat "$dependency_archive.http")"
    case "$dependency_code:$dependency_http" in
      6:*|7:*|18:*|28:*|35:*|52:*|56:*|22:429|22:5??) log "依赖传输暂未完成（$dependency_code / ${dependency_http}），${dependency_delay}秒后重试；Ctrl+C取消。";;
      *) fail "依赖下载失败（$dependency_code / ${dependency_http}）；原件和本轮下载保留，未继续。";;
    esac
    run_dependency_child "$LOG_FILE.dependency-wait" sleep "$dependency_delay" || exit 130
    [ "$dependency_delay" -ge 20 ] || dependency_delay=$((dependency_delay + 1))
  done
}
# 官方查询器本身只用标准库，编译与临时模块副本均不改源码锁。
prepare_dependency_resolver() {
  ensure_transfer_tools
  dependency_cache_context
  lc_cache_begin || fail '外置依赖原点无法核验，未继续。'
  local dependency_source="$DEPLOY_ROOT/公共组件/依赖版本" dependency_stage
  [ -f "$dependency_source/main.go" ] && [ -f "$dependency_source/go.mod" ] || fail '缺少官方依赖版本查询器源码。'
  mkdir -p "$DEPENDENCY_CACHE_ROOT/.runtime" || fail '无法准备外置查询目录。'
  dependency_stage="$(mktemp -d "$DEPENDENCY_CACHE_ROOT/.runtime/dependency-check.XXXXXX")" || fail '无法建立依赖查询目录。'
  DEPENDENCY_RUN_DIR="$dependency_stage"
  cp "$dependency_source/go.mod" "$dependency_stage/resolver.mod" || fail '无法复制查询器模块锁。'
  (cd "$dependency_source" && GOTOOLCHAIN=local GOWORK=off exec "$GO_EXE" build -buildvcs=false -mod=readonly -modfile="$dependency_stage/resolver.mod" -trimpath -o "$dependency_stage/resolver" .) >> "$LOG_FILE" 2>&1 &
  DEPENDENCY_CHILD_PID=$!
  wait_for_build 版本解析器 || return $?
  DEPENDENCY_RESOLVER="$dependency_stage/resolver"
}
# 每次都取得官方最新稳定元数据；只有网络类75允许自动重试。
resolve_latest_dependency() {
  local dependency_name="$1" dependency_code dependency_delay=1 dependency_minimum
  dependency_minimum="$(awk '$1=="go" {print $2;exit}' "$SERVER_ROOT/go.mod")"
  set -- --tool "$dependency_name" --os "$TARGET_OS" --arch "$GO_ARCH" --locked-manifest "$DEPLOY_ROOT/deploy-tools.lock.tsv"
  if [ "$dependency_name" = go ]; then set -- "$@" --minimum-go "$dependency_minimum"; fi
  while :; do
    if run_dependency_child "$DEPENDENCY_RUN_DIR/latest.tsv" "$DEPENDENCY_RESOLVER" "$@"; then DEPENDENCY_ROW="$(cat "$DEPENDENCY_RUN_DIR/latest.tsv")"; break; else dependency_code=$?; fi
    [ "$dependency_code" = 75 ] || fail "官方 $dependency_name 版本或校验元数据无效；未采用旧锁冒充最新。"
    log "官方 $dependency_name 元数据暂不可达，${dependency_delay}秒后重试；Ctrl+C取消。"
    run_dependency_child "$LOG_FILE.dependency-wait" sleep "$dependency_delay" || exit 130
    [ "$dependency_delay" -ge 20 ] || dependency_delay=$((dependency_delay + 1))
  done
  printf '%s\n' "$DEPENDENCY_ROW" | awk -F '\t' 'NF!=8 || NR!=1 {bad=1} END{exit (bad || NR!=1)}' || fail '官方查询结果不是单条八列记录。'
}
# 功能健康与版本均合格后才采纳，显式路径过旧时不偷偷替换。
accept_latest_dependency() {
  local dependency_name="$1" dependency_candidate="$2" dependency_latest="$3" dependency_current dependency_comparison
  [ -n "$dependency_candidate" ] || return 1
  if [ "$dependency_name" = go ]; then
    bootstrap_go_healthy "$dependency_candidate" || return 1
    dependency_current="$("$dependency_candidate" version | awk '{print $3}')"
  else
    if [ -L "$dependency_candidate" ]; then
      local dependency_link
      dependency_link="$(readlink "$dependency_candidate")"
      case "$dependency_link" in /*) dependency_candidate="$dependency_link";; *) dependency_candidate="$(dirname -- "$dependency_candidate")/$dependency_link";; esac
    fi
    accept_local_tool "$dependency_name" "$dependency_candidate" || return 1
    dependency_current="$(FZF_DEFAULT_COMMAND= FZF_DEFAULT_OPTS= FZF_DEFAULT_OPTS_FILE= "$dependency_candidate" --version 2>/dev/null | awk '{for(i=1;i<=NF;i++)if($i ~ /^[v]?[0-9]+\.[0-9]+(\.[0-9]+)?$/){print $i;exit}}')"
  fi
  log "依赖检查｜${dependency_name}｜当前 ${dependency_current}｜官方目标 ${dependency_latest}｜$dependency_candidate"
  if dependency_comparison="$("$DEPENDENCY_RESOLVER" --compare "$dependency_current" --at-least "$dependency_latest" 2>> "$LOG_FILE")"; then :; else return 1; fi
  [ "$dependency_comparison" = 1 ] || return 1
  case "$dependency_name" in go) GO_EXE="$dependency_candidate";; fzf) FZF_EXE="$dependency_candidate";; cloudflared) CLOUDFLARED_EXE="$dependency_candidate";; esac
  log_success "采用版本｜$dependency_name ${dependency_current}（满足官方最新稳定基线 ${dependency_latest}）"
}
# 下载、校验与健康检查都在独立版本目录完成，验证前不改变选定工具。
ensure_latest_dependency() {
  local dependency_name="$1" dependency_tool dependency_os dependency_arch dependency_version dependency_filename dependency_sha dependency_url dependency_kind dependency_override dependency_found dependency_target dependency_stage dependency_candidate
  resolve_latest_dependency "$dependency_name"
  IFS="$(printf '\t')" read -r dependency_tool dependency_os dependency_arch dependency_version dependency_filename dependency_sha dependency_url dependency_kind <<EOF
$DEPENDENCY_ROW
EOF
  [ "$dependency_tool:$dependency_os:$dependency_arch" = "$dependency_name:$TARGET_OS:$GO_ARCH" ] || fail '官方查询结果与目标平台不匹配。'
  case "$dependency_name" in go) dependency_override="${GO_BIN:-}";; fzf) dependency_override="${FZF_BIN:-}";; cloudflared) dependency_override="${CLOUDFLARED_BIN:-}";; esac
  if [ -n "$dependency_override" ]; then
    accept_latest_dependency "$dependency_name" "$dependency_override" "$dependency_version" || fail "显式 $dependency_name 路径不健康或版本过旧；保留该文件，请更新显式配置或取消该配置后重试。"
    return
  fi
  [ "$dependency_kind" != unsupported ] || fail "官方最新 $dependency_name $dependency_version 没有 $TARGET_OS/$GO_ARCH 资产；仅允许显式已验证原生工具，不下载其它架构。"
  dependency_found="$(command -v "$dependency_name" 2>/dev/null || true)"
  if accept_latest_dependency "$dependency_name" "$dependency_found" "$dependency_version"; then return; fi
  dependency_target="$DEPENDENCY_CACHE_ROOT/.tools/$dependency_name/$TARGET_OS-$GO_ARCH/$dependency_version"
  if [ "$dependency_name" = go ]; then dependency_candidate="$dependency_target/bin/go"; else dependency_candidate="$dependency_target/$dependency_name"; fi
  dependency_plain_path "$dependency_target" || fail '版本缓存为链接，未继续。'
  if accept_latest_dependency "$dependency_name" "$dependency_candidate" "$dependency_version"; then return; fi
  [ ! -e "$dependency_target" ] || fail '该版本缓存存在但不健康；原件保留，未覆盖。'
  case "$dependency_filename" in ''|*/*|*..*) fail '官方资产文件名无效。';; esac
  case "$dependency_url" in https://go.dev/dl/*|https://github.com/junegunn/fzf/releases/download/*|https://github.com/cloudflare/cloudflared/releases/download/*) ;; *) fail '依赖来源不在官方允许范围。';; esac
  ensure_transfer_tools
  mkdir -p "$DEPENDENCY_CACHE_ROOT/.tools" || fail '无法准备专属依赖缓存。'
  dependency_stage="$(mktemp -d "$DEPENDENCY_CACHE_ROOT/.tools/stage.XXXXXX")" || fail '无法建立依赖暂存目录。'
  log "来源｜$dependency_name ${dependency_version}｜$dependency_url → ${dependency_target}｜验证后切换"
  download_dependency "$dependency_url" "$dependency_stage/$dependency_filename"
  verify_tool_download "$dependency_stage/$dependency_filename" "$dependency_sha"
  case "$dependency_kind" in tar.gz) tar -xzf "$dependency_stage/$dependency_filename" -C "$dependency_stage" >> "$LOG_FILE" 2>&1 || fail '依赖归档解压失败。';; binary) cp "$dependency_stage/$dependency_filename" "$dependency_stage/$dependency_name";; *) fail '本平台不支持此归档格式。';; esac
  if [ "$dependency_name" = go ]; then dependency_candidate="$dependency_stage/go/bin/go"; else dependency_candidate="$dependency_stage/$dependency_name"; chmod u+x "$dependency_candidate"; fi
  accept_latest_dependency "$dependency_name" "$dependency_candidate" "$dependency_version" || fail '新依赖健康或版本检查失败，原工具保留。'
  mkdir -p "$(dirname -- "$dependency_target")" || fail '无法建立版本缓存父目录。'
  if [ "$dependency_name" = go ]; then mv "$dependency_stage/go" "$dependency_target" || fail 'SDK发布失败。'; else mkdir "$dependency_target" && mv "$dependency_candidate" "$dependency_target/$dependency_name" || fail '工具发布失败。'; fi
  if [ "$dependency_name" = go ]; then dependency_candidate="$dependency_target/bin/go"; else dependency_candidate="$dependency_target/$dependency_name"; fi
  accept_latest_dependency "$dependency_name" "$dependency_candidate" "$dependency_version" || fail '依赖发布后复检失败。'
  lc_cache_seal || fail '依赖恢复清单封存失败。'
}
# 选择模式后才强制检查最新，服务器模式不获取隧道版本。
prepare_latest_dependencies() {
  select_archive
  prepare_dependency_resolver
  ensure_latest_dependency go
  ensure_latest_dependency fzf
  if [ "$DEPLOY_MODE" = local ]; then ensure_latest_dependency cloudflared; fi
  DEPENDENCY_LATEST_READY=1
}
# 业务库只检查同模块路径的可用更新，更新需独立回归；失败不冒充已检查。
check_business_dependency_updates() {
  local dependency_source dependency_name dependency_copy dependency_report_code
  for dependency_name in backend qr; do
    if [ "$dependency_name" = backend ]; then dependency_source="$SERVER_ROOT"; else dependency_source="$DEPLOY_ROOT/公共组件/地址二维码"; fi
    [ -f "$dependency_source/go.mod" ] || continue
    dependency_copy="$DEPENDENCY_RUN_DIR/$dependency_name.mod"
    cp "$dependency_source/go.mod" "$dependency_copy" || fail '无法复制业务模块锁。'
    if [ -f "$dependency_source/go.sum" ]; then cp "$dependency_source/go.sum" "${dependency_copy%.mod}.sum" || fail '无法复制依赖摘要锁。'; fi
    log "业务库检查｜${dependency_name}｜仅报告现有模块路径更新；不执行go get/tidy，不检查换路径的新主版本。"
    cp "$dependency_source/go.mod" "$dependency_copy.original" || fail '无法保存模块原锁。'
    if [ -f "$dependency_source/go.sum" ]; then cp "$dependency_source/go.sum" "${dependency_copy%.mod}.sum.original" || fail '无法保存摘要原锁。'; fi
    if run_dependency_child "$dependency_copy.report" "$DEPENDENCY_RESOLVER" --module-report --go-bin "$GO_EXE" --module-dir "$dependency_source" --modfile "$dependency_copy" --timeout-seconds 30; then
      cat "$dependency_copy.report" | tee -a "$LOG_FILE"
    else
      dependency_report_code=$?
      cat "$dependency_copy.report" >> "$LOG_FILE"
      if [ "$dependency_report_code" -ge 128 ]; then exit "$dependency_report_code"; fi
      [ "$dependency_report_code" = 3 ] || fail '业务依赖检查的路径/源码验证失败，停止构建。'
      log '业务依赖更新检查未完成；继续按已回归锁构建，不声称业务库已最新。'
    fi
    cmp -s "$dependency_copy.original" "$dependency_source/go.mod" || fail '源模块锁发生漂移，未进入构建。'
    if [ -f "$dependency_source/go.sum" ]; then cmp -s "${dependency_copy%.mod}.sum.original" "$dependency_source/go.sum" || fail '源摘要锁发生漂移，未进入构建。'; fi
  done
}
# 构建也使用本轮modfile副本，前后核对源锁，禁止隐式改写业务依赖。
build_locked_module() {
  local dependency_source="$1" dependency_output="$2" dependency_package="$3" dependency_mod dependency_code=0
  dependency_mod="$(mktemp -d "$DEPENDENCY_RUN_DIR/build.XXXXXX")/module.mod" || return 1
  cp "$dependency_source/go.mod" "$dependency_mod" && cp "$dependency_source/go.mod" "$dependency_mod.original" || return 1
  if [ -f "$dependency_source/go.sum" ]; then cp "$dependency_source/go.sum" "${dependency_mod%.mod}.sum" && cp "$dependency_source/go.sum" "${dependency_mod%.mod}.sum.original" || return 1; fi
  (cd "$dependency_source" && GOTOOLCHAIN=local GOWORK=off exec "$GO_EXE" build -buildvcs=false -mod=readonly -modfile="$dependency_mod" -trimpath -o "$dependency_output" "$dependency_package") >> "$LOG_FILE" 2>&1 &
  DEPENDENCY_CHILD_PID=$!
  wait_for_build "${4:-后端}" || dependency_code=$?
  cmp -s "$dependency_source/go.mod" "$dependency_mod.original" || { log '源go.mod发生变化，未采用构建结果。'; return 1; }
  if [ -f "$dependency_source/go.sum" ]; then cmp -s "$dependency_source/go.sum" "${dependency_mod%.mod}.sum.original" || { log '源go.sum发生变化，未采用构建结果。'; return 1; }; fi
  return "$dependency_code"
}
main() {
  local entry
  entry="$(cd "$(dirname -- "$SCRIPT_ENTRY")" && pwd -P)/$(basename -- "$SCRIPT_ENTRY")" || return 1
  if [ "$SCRIPT_ENTRY" != "$entry" ]; then exec /bin/zsh "$entry" "$@"; fi
  if [ "${1:-}" = --session-child ]; then
    [ $# -eq 3 ] || return 2
    prepare_display_context
    run_session_child "$2" "$3"
    return
  fi
  if [ "${1:-}" = --session-guard ]; then
    [ $# -eq 2 ] || return 2
    prepare_display_context
    run_session_guard "$2"
    return
  fi
  show_script_intro_and_wait "$@" # 先说明影响范围并等待确认。
  check_platform # 拒绝不匹配的系统入口。
  check_source # 检查移植目录完整性。
  if [ "$STANDALONE_COMPAT" = 0 ]; then select_independent_jobsim_project || exit $?; fi # 验证独立 JobsIM 路径后才选择和接管部署。
  preselect_existing_mode || exit $? # 已有实例先只读选择；取消保留旧服务。
  reset_entry="$DEPLOY_ROOT/公共组件/数据库数据归零/启动.sh"
  reset_requested=0
  if /bin/sh "$reset_entry" --ask-deploy; then
    reset_requested=1
  else
    reset_choice=$?
    [ "$reset_choice" = 3 ] || return "$reset_choice"
  fi
  initialize_deployment_lifecycle # 串行接管同项目旧实例，再保存部署原点。
  start_session_guard # 独立监测部署Shell与所属终端父进程。
  initialize_runtime # 确认后创建工程内日志和运行目录。
  if [ -z "$DEPLOY_MODE" ]; then select_deployment_mode; else log "部署模式｜$DEPLOY_MODE"; fi # 首次准备选择器，已有模式只记录结果。
  initialize_business_runtime # 模式选定后建立业务目录。
  ensure_go # 仅Bootstrap：准备可运行官方元数据查询器的Go。
  prepare_latest_dependencies # 查询官方最新稳定版，验证后采纳外置版本缓存。
  configure_server # 配置账户，复用时按当前模式检查密码。
  prepare_selected_mode # 套用本轮监听及访问范围。
  check_business_dependency_updates # 只报告现有业务模块可用更新，独立回归后才更新。
  build_server # 使用临时modfile与readonly构建，源锁保持原样。
  prepare_debug_tls # 所有部署模式都为本轮 HTTPS 源站签发证书。
  checkpoint_deployment_lifecycle # 封存本次资源，供配对反部署校验恢复。
  record_session_runtime # 守护保存本轮运行资料的独立路径。
  run_selected_mode # 只启动选定的后端或后端加临时隧道。
}
main "$@"
