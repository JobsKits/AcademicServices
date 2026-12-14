#!/bin/sh
# 回到上一页前先读尽当前页的重复键和待处理回车。
academic_config_discard_pending() (
  [ -t 0 ] || return 0
  saved_input_tty="$(stty -g 2>/dev/null)" || return 2
  trap 'stty "$saved_input_tty" 2>/dev/null' EXIT
  trap 'exit 130' INT HUP TERM
  stty -icanon -echo min 0 time 2 || return 2
  discarded=0
  while [ "$discarded" -lt 128 ]; do
    pending="$(dd bs=1 count=1 2>/dev/null; printf '.')"
    [ "$pending" != . ] || return 0
    discarded=$((discarded + 1))
  done
  return 130
)

# 读取可返回的交互配置。标准输出仅返回实际按回车提交的文本。
academic_config_read() (
  prompt="$1"
  input_mode="${2:-visible}"
  if [ -t 2 ] && [ "${TERM:-dumb}" != dumb ] && [ -z "${NO_COLOR+x}" ] && [ "${PLAIN_OUTPUT:-0}" != 1 ]; then
    color=1
  else
    color=0
  fi
  if [ ! -t 0 ]; then
    [ "$input_mode" = visible ] || return 2
    printf '%s' "$prompt" >&2
    IFS= read -r answer || return 130
    printf '%s' "$answer"
    return 0
  fi
  saved_tty="$(stty -g 2>/dev/null)" || return 2
  trap 'stty "$saved_tty" 2>/dev/null' EXIT
  trap 'exit 130' INT HUP TERM
  stty -icanon -echo min 1 time 0 || return 2
  if [ "$color" = 1 ]; then printf '\033[1;31m%s（← 回到上一页配置）\033[0m' "$prompt" >&2
  else printf '%s（← 回到上一页配置）' "$prompt" >&2
  fi
  escape="$(printf '\033')"
  backspace="$(printf '\b')"
  delete="$(printf '\177')"
  eof="$(printf '\004')"
  linefeed='
'
  carriage="$(printf '\r')"
  answer=''
  while :; do
    key="$(dd bs=1 count=1 2>/dev/null; printf '.')"
    key="${key%.}"
    case "$key" in
      "$linefeed"|"$carriage") printf '\n' >&2; printf '%s' "$answer"; return 0 ;;
      ''|"$eof") printf '\n' >&2; return 130 ;;
      "$backspace"|"$delete")
        if [ -n "$answer" ]; then
          answer="${answer%?}"
          if [ "$input_mode" = visible ]; then printf '\b \b' >&2; fi
        fi
        ;;
      "$escape")
        stty min 0 time 2 || return 2
        first="$(dd bs=1 count=1 2>/dev/null; printf '.')"
        if [ "$first" = "$escape." ]; then
          first="$(dd bs=1 count=1 2>/dev/null; printf '.')"
        fi
        case "$first" in
          '[.'|'O.')
            ending=''
            case_end=''
            while :; do
              next="$(dd bs=1 count=1 2>/dev/null; printf '.')"
              next="${next%.}"
              case "$next" in
                ''|[[:alpha:]]|'~') case_end="$next"; break ;;
                *) ending="$ending$next" ;;
              esac
            done
            case "$case_end" in
              D|d)
                case "$ending" in *[!0-9\:\;]*) printf '\n' >&2; return 130 ;; esac
                academic_config_discard_pending || return $?
                printf '\n' >&2
                return 10
                ;;
              '') printf '\n' >&2; return 130 ;;
            esac
            ;;
          '.') printf '\n' >&2; return 130 ;;
        esac
        stty min 1 time 0 || return 2
        ;;
      *)
        answer="$answer$key"
        if [ "$input_mode" = visible ]; then printf '%s' "$key" >&2; fi
        ;;
    esac
  done
)
