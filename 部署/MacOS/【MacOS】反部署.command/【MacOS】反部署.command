#!/bin/zsh
# 脚本自述：
# - 按原点清单恢复本工程程序、配置和新增工具；默认先校验备份数据再清源。
# - 仅处理归属明确且未后改的资源；旧部署、外部数据库和不明资源保留并报告。
# - --check/--plan只读；正常运行先展示内置自述，经fzf明确选择及回车复核后才执行。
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
      for (key in exitStarts) delete exitStarts[key]
      for (key in exitEnds) delete exitEnds[key]
      rest = visible; offset = 0
      while (match(rest, /(退出码|退出状态码|[Ee]xit [Cc]ode|命令返回)[[:space:]:=：为]*-?[0-9]+/)) {
        at = RSTART; size = RLENGTH; token = substr(rest, at, size)
        match(token, /-?[0-9]+$/); token = substr(token, RSTART)
        offset += at + size - 1
        exitStarts[offset - length(token) + 1] = (token + 0 == 0 ? "[1;32m" : "[1;31m")
        exitEnds[offset] = 1; rest = substr(visible, offset + 1)
      }
      output = ""; inURL = 0
      for (idx = 1; idx <= length(visible) + 1; idx++) {
        if (idx in urlStyles) {
          token = urlStyles[idx]; output = output token; urlTrack(token)
          if (inURL) output = output esc "[32;4m"
        }
        if (idx > length(visible)) break
        if (idx in urlStarts) { output = output esc "[32;4m"; inURL = 1 }
        if (!inURL && idx in exitStarts) output = output esc exitStarts[idx]
        output = output substr(visible, idx, 1)
        if (!inURL && idx in exitEnds) output = output esc "[0m" urlActive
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
PLATFORM_ID="MacOS"
lc_progress_pid=''
lc_progress_file=''
# BEGIN JOBS DEPLOYMENT LIFECYCLE
# 输出当前结果；经确认后的反部署同时留下纯文本审计。
lc_message() {
  lc_progress_stop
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
# 动画只写交互终端，绝不进入清单、管道或日志。
lc_progress_ready() {
  [ -t 0 ] && [ -t 1 ] && [ -t 2 ] && [ -n "${TERM:-}" ] && [ "$TERM" != dumb ] &&
    [ -z "${NO_COLOR+x}" ] && [ "${PLAIN_OUTPUT:-0}" != 1 ] && [ "${IS_SOURCETREE_RUNTIME:-0}" != 1 ] || return 1
  if command -v jobs_prompt_color_ready >/dev/null; then jobs_prompt_color_ready; fi
}
# 固定中文标签按双列预算，窄窗口依次保留时间、实际计数和旋转符。
lc_progress_draw() {
  local text="$1" short="$2" tiny="$3" size cols mark
  case "$lc_frame" in 0) mark='|' ;; 1) mark='/' ;; 2) mark='-' ;; *) mark='\' ;; esac
  lc_frame=$(( (lc_frame + 1) % 4 ))
  size="$(stty size <&2 2>/dev/null)" || size=''
  cols="${size##* }"
  case "$cols" in ''|0|*[!0-9]*) cols=${COLUMNS:-80} ;; esac
  case "$cols" in ''|0|*[!0-9]*) cols=80 ;; esac
  if [ "$cols" -le "$(( ${#text} * 2 + 2 ))" ]; then text="$short"; fi
  if [ "$cols" -le "$(( ${#text} + 2 ))" ]; then text="$tiny"; fi
  if [ "$cols" -le "$(( ${#text} + 2 ))" ]; then text=''; fi
  printf '\r\033[2K%s%s' "${text:+$text }" "$mark" >&2
}
# 计数由扫描子 Shell 更新。读盘、编译或下载暂时阻塞时，计时仍独立刷新。
lc_progress_loop() {
  local label="$1" started="$2" sample count='' elapsed now lc_frame=0
  trap - EXIT
  trap 'exit 0' INT HUP TERM
  while [ -f "$lc_progress_file" ] && kill -0 "$$" 2>/dev/null; do
    if IFS= read -r sample 2>/dev/null < "$lc_progress_file"; then
      case "$sample" in ''|*[!0-9]*) ;; *) count="$sample" ;; esac
    fi
    now="$(command date +%s)" || break
    elapsed=$((now - started))
    lc_progress_draw "$label｜进行中，已用 ${elapsed}s${count:+（已核对 $count 项）}" \
      "${elapsed}s${count:+  #$count}" "${elapsed}s" || break
    sleep 0.2 || break
  done
  # 宿主遭强制终止时没有机会走正常的退出清理。
  if ! kill -0 "$$" 2>/dev/null; then rm -f -- "$lc_progress_file"; fi
}
lc_progress_start() {
  lc_progress_ready && [ -n "$2" ] || return 0
  lc_progress_file="$(mktemp "${TMPDIR:-/tmp}/academic-progress.XXXXXXXX")" || return 0
  lc_progress_loop "$1" "$2" &
  lc_progress_pid=$!
}
lc_progress_stop() {
  [ -n "${lc_progress_pid:-}" ] || return 0
  # 通过移除本轮进度文件通知退出，不向可能被复用的 PID 发信号。
  rm -f -- "$lc_progress_file"
  wait "$lc_progress_pid" 2>/dev/null || :
  lc_progress_pid=''
  lc_progress_file=''
  printf '\r\033[2K' >&2 || :
}
# 按阶段报告耗时，保留原操作的退出状态。
lc_run_stage() {
  lc_progress_stop
  local lc_progress_pid='' lc_progress_file=''
  local lc_stage_group="$1" lc_preflight_stage="$2" lc_preflight_start lc_preflight_now lc_preflight_duration=''
  local lc_preflight_count=0 lc_preflight_next=5 lc_preflight_code=0
  shift 2
  lc_preflight_start="$(date +%s)" || lc_preflight_start=''
  lc_stage_message "${lc_stage_group}｜${lc_preflight_stage}｜开始" || :
  lc_progress_start "${lc_stage_group}｜${lc_preflight_stage}" "$lc_preflight_start"
  "$@" || lc_preflight_code=$?
  lc_progress_stop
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
  if [ -n "${lc_progress_file:-}" ] && [ -f "$lc_progress_file" ] && [ ! -L "$lc_progress_file" ]; then
    printf '%s\n' "$lc_preflight_count" > "$lc_progress_file" || :
  fi
  # 私有日志保留稀疏采样，终端只显示当前帧。
  [ -n "${LOG_FILE:-}" ] && [ -f "$LOG_FILE" ] && [ ! -L "$LOG_FILE" ] || return 0
  local lc_preflight_now lc_preflight_elapsed
  lc_preflight_now="$(date +%s)" || return 0
  lc_preflight_elapsed=$((lc_preflight_now - lc_preflight_start))
  [ "$lc_preflight_elapsed" -ge "$lc_preflight_next" ] || return 0
  lc_preflight_next=$((lc_preflight_elapsed + 5))
  printf '%s\n' "${lc_stage_group}｜${lc_preflight_stage}｜进行中，已用 ${lc_preflight_elapsed}s（已核对 $lc_preflight_count 项）" >> "$LOG_FILE" || :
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
  lc_progress_stop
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
  case "$1" in wrapper|server|tunnel) ;; *) return 1;; esac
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
    # 已登记的私有配置允许操作人改值；权限及文件类型仍必须一致。
    function private_config(row, fields) {
      split(row,fields,"\t")
      return fields[1]=="F" && length(fields[2])==64 && fields[2] ~ /^[0-9a-f]+$/ && fields[3]=="600"
    }
    function difference(path, module_lock_delta, migrated_delta, config_delta) {
      if (previous[path]==current[path]) return
      migrated_delta=migrated_runtime(path,previous[path],current[path])
      config_delta = path==".runtime/config.env" && private_config(previous[path]) && private_config(current[path])
      module_lock_delta = (previous[path]=="" && ((2,path) in module_locks) && substr(current[path],1,1)==module_locks[2,path]) ||
        (current[path]=="" && ((1,path) in module_locks) && substr(previous[path],1,1)==module_locks[1,path])
      if (!module_lock_delta && !migrated_delta && !config_delta &&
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
    if [ "$lc_rel" = .runtime/config.env ]; then
      if [ ! -O "$SERVER_ROOT/$lc_rel" ] || ! LC_ALL=C awk '
        /^($|#)/ { next }
        !/^(APP_ENV|LISTEN_ADDR|ADMIN_PASSWORD|DEMO_CUSTOMER_PASSWORD|DATABASE_URL|CORS_ORIGINS|GOPROXY|PUBLIC_BASE_URL|JOBS_IM_BASE_URL|JOBS_IM_HOST_CHAT_TOKEN|SHOP_PAYMENT_QR|SMTP_HOST|SMTP_PORT|SMTP_USERNAME|SMTP_PASSWORD|SMTP_FROM|SMTP_TLS_MODE)=/ { exit 1 }
      ' "$SERVER_ROOT/$lc_rel"; then
        lc_message '部署配置的归属或格式异常，保留文件并停止。'
        return 1
      fi
    fi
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
  if [ -f "$lc_archive/files/.runtime/config.env" ]; then
    # 新的后态可以记录当前配置，但不能把操作人的变更变成可撤回的产物。
    if [ ! -e "$LC_STATE/operator-config" ] && [ ! -L "$LC_STATE/operator-config" ]; then
      (set -C; printf '%s\n' "$lc_archive" > "$LC_STATE/operator-config") || return 1
    fi
    lc_message '已私密备份修改后的部署配置，并保留当前配置。'
  fi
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
      "$lc_log_rel" "$lc_log_rel.server.log" "$lc_log_rel.tunnel.log" "$lc_log_rel.jobsim.log" \
      "$lc_quick_rel" "$lc_qr_rel" || return 1
    awk -F '\t' -v log_path="$lc_log_rel" -v quick="$lc_quick_rel" -v qr="$lc_qr_rel" 'function owned() { return $4==log_path || $4==log_path ".server.log" || $4==log_path ".tunnel.log" || $4==log_path ".jobsim.log" || (quick!="" && $4==quick) || (qr!="" && ($4==qr || index($4,qr "/")==1)) } FILENAME==ARGV[1] { if (owned()) next; print; next } owned() {print}' "$LC_STATE/after.tsv" "$LC_STATE/finalize.tsv" | LC_ALL=C sort > "$LC_STATE/after.tsv.next" || return 1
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
  local prompt="$1" allow_back="${2:-0}" header='方向键/Tab选择，回车确认；Esc取消'
  set -- --height=45% --layout=reverse --border --no-multi --delimiter="$LC_TAB" --with-nth=2 --accept-nth=1 --prompt="$prompt" --bind='up:up,down:down,esc:abort,ctrl-c:abort'
  if [ "$allow_back" = 1 ]; then set -- "$@" --expect=left,shift-left,alt-left,ctrl-left,ctrl-shift-left,alt-shift-left,ctrl-alt-left,ctrl-alt-shift-left; header="$header；← 回到上一页配置"; fi
  FZF_DEFAULT_COMMAND= FZF_DEFAULT_OPTS= FZF_DEFAULT_OPTS_FILE= "$LC_FZF" "$@" --header="$header"
}
# 复用本系统已有健康选择器，反部署不下载工具。
lc_find_fzf() {
  if [ -n "${ZSH_VERSION:-}" ]; then setopt local_options no_nomatch; fi
  LC_FZF=''
  if [ "${1:-}" != --sealed-only ]; then
    LC_FZF="${FZF_BIN:-}"
    if [ -z "$LC_FZF" ]; then LC_FZF="$(command -v fzf 2>/dev/null || true)"; fi
    if [ -z "$LC_FZF" ]; then
      for lc_candidate in "$SERVER_ROOT"/.tools/deploy-fzf-*/fzf; do
        [ -x "$lc_candidate" ] || continue
        [ -z "$LC_FZF" ] || { lc_error '找到多份fzf，请用FZF_BIN指定本系统健康工具。'; return 1; }
        LC_FZF="$lc_candidate"
      done
    fi
  fi
  if [ -z "$LC_FZF" ] && [ -f "$LC_STATE/cache-origin/root" ] && [ -f "$LC_STATE/cache-origin/after.tsv" ]; then
    [ ! -L "$LC_STATE/cache-origin" ] && [ ! -L "$LC_STATE/cache-origin/root" ] &&
      [ ! -L "$LC_STATE/cache-origin/after.tsv" ] || return 1
    lc_cache_root || return 1
    [ ! -L "$LC_CACHE_ROOT/.tools" ] && [ ! -L "$LC_CACHE_ROOT/.tools/fzf" ] || return 1
    [ "$(cat "$LC_STATE/cache-origin/root")" = "$LC_CACHE_ROOT" ] || return 1
    local lc_relative lc_expected
    for lc_candidate in "$LC_CACHE_ROOT"/.tools/fzf/*/*/fzf; do
      [ -f "$lc_candidate" ] && [ -x "$lc_candidate" ] && [ ! -L "$lc_candidate" ] || continue
      [ ! -L "${lc_candidate%/*}" ] && [ ! -L "$(dirname -- "${lc_candidate%/*}")" ] || continue
      lc_relative="${lc_candidate#"$LC_CACHE_ROOT"/}"
      lc_expected="$(awk -F "$LC_TAB" -v path="$lc_relative" '$1=="F" && $4==path {print $2}' "$LC_STATE/cache-origin/after.tsv")"
      [ -n "$lc_expected" ] && [ "$(lc_hash "$lc_candidate")" = "$lc_expected" ] || continue
      if FZF_DEFAULT_COMMAND= FZF_DEFAULT_OPTS= FZF_DEFAULT_OPTS_FILE= "$lc_candidate" --help 2>/dev/null | grep -- '--accept-nth' >/dev/null; then LC_FZF="$lc_candidate"; break; fi
    done
  fi
  if [ -z "$LC_FZF" ] || [ ! -x "$LC_FZF" ]; then
    if [ "${1:-}" != --sealed-only ]; then lc_error '缺少健康fzf；未安装工具或删除数据。'; fi
    return 1
  fi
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
  local lc_keep_config=0
  if [ -e "$LC_STATE/operator-config" ] || [ -L "$LC_STATE/operator-config" ]; then
    lc_keep_config=1
    lc_message '保留操作人修改的部署配置：.runtime/config.env'
  fi
  lc_manifest "$SERVER_ROOT" "$LC_STATE/current.tsv" '.runtime .tools' || return 1
  while IFS="$LC_TAB" read -r lc_kind lc_digest lc_perm lc_rel; do
    if ! awk -F '\t' -v p="$lc_rel" '$4==p {found=1} END {exit !found}' "$LC_STATE/after.tsv"; then
      lc_message "保留封口后新增/共享对象：$lc_rel"; lc_conflicts=1
    fi
  done < "$LC_STATE/current.tsv"
  # 部署删除过的原对象也有恢复依据；当前仍缺失时恢复，后来新建的同名对象保留。
  while IFS="$LC_TAB" read -r lc_kind lc_digest lc_perm lc_rel; do
    lc_safe_relative "$lc_rel" || return 1
    if [ "$lc_keep_config" = 1 ] && [ "$lc_rel" = .runtime/config.env ]; then continue; fi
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
    if [ "$lc_keep_config" = 1 ] && [ "$lc_rel" = .runtime/config.env ]; then continue; fi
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
  [ "$lc_color" = 0 ] || printf '\033[1;32m'
  printf '知序服务｜%s 反部署\n' "${PLATFORM_ID:-Unix}"
  [ "$lc_color" = 0 ] || printf '\033[0;32m'
  printf '%s\n' '1、按部署前后清单恢复程序、配置及本项目专属缓存；外部数据库和系统共享依赖不自动删除。' '2、反部署可先使用独立归零入口处理数据库；跳过时保留业务数据。Esc / Ctrl+C取消。' '3、危险确认前不写业务；确认后审计见后端 .deployment-state/posix/operations.log。' '4、恢复记录与数据库处理结果见 .deployment-state/posix/。'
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
  . "$DEPLOY_ROOT/公共组件/配置导航.sh" || return $?
  local reset_requested=0 choice_status lc_authorization reset_entry="$DEPLOY_ROOT/公共组件/数据库数据归零/启动.sh"
  local page=introduction previous=introduction newline='
'
  while :; do
    choice_status=0
    case "$page" in
      introduction)
        while :; do
          jobs_prompt_output jobs_prompt_render '按回车继续，Ctrl+C 取消。' >&2
          IFS= read -r lc_intro || return 130
          [ -z "$lc_intro" ] && break
        done
        lc_validate_owner || return 1
        if [ -f "$LC_STATE/completed" ]; then lc_message '反部署已完成；审计与恢复副本仍保留，无重复删除。'; return 0; fi
        lc_find_fzf || return 1
        if [ ! -f "$LC_STATE/data-completed" ]; then
          [ ! -e "$LC_STATE/data-pending" ] || { lc_error '上一轮的数据事务未完成；请按旧收据恢复或核对，当前入口保留现场。'; return 1; }
          page=reset
        else
          previous=introduction
          page=operation
        fi
        ;;
      reset)
        /bin/sh "$reset_entry" --ask-undeploy-back || choice_status=$?
        case "$choice_status" in
          10) lc_show_intro; page=introduction; continue ;;
          0) reset_requested=1 ;;
          3) reset_requested=0 ;;
          *) return "$choice_status" ;;
        esac
        previous=reset
        page=operation
        ;;
      operation)
        lc_message "准确数据范围：$SERVER_ROOT/data；配置：$SERVER_ROOT/.runtime/config.env"
        if [ -f "$LC_STATE/cache-origin/root" ]; then lc_message "外置专属依赖范围：$(cat "$LC_STATE/cache-origin/root")/.tools 与 .runtime；仅按子收据精确恢复。"; fi
        lc_message '仅回收清单归属资源，原有与共享环境保留。'
        lc_message '将核验并停止本项目仍在运行的受管部署会话，等待退出后再执行已选操作。'
        lc_confirm="$(printf 'cancel\t取消（默认）\napply\t确认反部署\n' | lc_pick '危险操作确认 > ' 1)" || choice_status=$?
        case "$choice_status:${lc_confirm%%"$newline"*}" in
          0:left|1:left|0:*-left|1:*-left)
            academic_config_discard_pending < /dev/tty || return $?
            if [ "$previous" = introduction ]; then lc_show_intro; fi
            page="$previous"
            continue
            ;;
        esac
        case "$choice_status" in 0) ;; 1|130) return 130 ;; *) return "$choice_status" ;; esac
        [ "${lc_confirm#"$newline"}" = apply ] || return 130
        page=confirm
        ;;
      confirm)
        lc_authorization="$(academic_config_read '直接回车复核授权并执行；其它输入取消：')" || choice_status=$?
        case "$choice_status" in
          10) page=operation ;;
          0) [ -z "$lc_authorization" ] || return 130; break ;;
          *) return "$choice_status" ;;
        esac
        ;;
    esac
  done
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
# 按反部署脚本自身位置定位完整交付目录。
prepare_context() {
  setopt NO_NOMATCH
  local entry_dir
  entry_dir="$(CDPATH= cd -- "$(dirname -- "$SCRIPT_ENTRY")" && pwd -P)" || return 1
  DEPLOY_ROOT="$(CDPATH= cd -- "$entry_dir/../.." && pwd -P)" || return 1
  SERVER_ROOT="$(CDPATH= cd -- "$DEPLOY_ROOT/../代码/项目代码/后端/后端代码" && pwd -P)" || return 1
  [ "$(uname -s)" = Darwin ] || { printf '%s\n' '请使用本机系统对应的反部署入口。' >&2; return 1; }
}
# 执行本脚本内嵌的生命周期实现，展示固定自述并控制全部确认。
show_script_intro_and_wait() {
  prepare_context || return 1
  lc_undeploy_main "$@"
}
# 编排本脚本内嵌的备份与恢复流程。
main() {
  show_script_intro_and_wait "$@" # 复用固定自述、只读检查、fzf选择和恢复流程。
}
main "$@"
