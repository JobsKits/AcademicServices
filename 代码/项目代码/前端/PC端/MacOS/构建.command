#!/bin/zsh
set -euo pipefail
readonly SCRIPT_DIR="${0:A:h}"
# Waiting prompts use red bold only in an interactive terminal.
jobs_prompt_print() {
    if [ -t 0 ] && [ -t 1 ] && [ -z "${NO_COLOR+x}" ] &&
       [ -n "${TERM:-}" ] && [ "${TERM:-}" != dumb ] &&
       [ "${PLAIN_OUTPUT:-0}" != 1 ] && [ "${IS_SOURCETREE_RUNTIME:-0}" != 1 ] &&
       ! env | LC_ALL=C grep -iE '^(SOURCETREE|SOURCE_TREE)' >/dev/null; then
        printf '\033[1;31m%s\033[0m' "$1"
    else
        printf '%s' "$1"
    fi
}

jobs_intro_text() {
  if [[ -t 1 && -n "${TERM:-}" && "$TERM" != dumb && -z "${NO_COLOR+x}" &&
        "${PLAIN_OUTPUT:-0}" != 1 && "${IS_SOURCETREE_RUNTIME:-0}" != 1 ]]; then
    printf '\033[0;32m%s\033[0m\n' "$@"
  else
    printf '%s\n' "$@"
  fi
}
show_intro() {
  jobs_intro_text '知序 MacOS 原生客户端构建：使用本机 Swift 编译，读取相邻 Web 素材与原有许可字体，写入本工程 Dist，不安装依赖、不改系统配置。'
  if [[ "${1:-}" != '--build' ]]; then
    [[ -t 0 ]] || { print -u2 '非交互构建请使用 --build'; return 1; }
    local intro_input
    while true; do
      jobs_prompt_print '按回车继续，Ctrl+C 取消。' >&2
      IFS= read -r intro_input || exit 130
      [[ -z "$intro_input" ]] && break
    done
  fi
}
build_app() {
  local bundle="$SCRIPT_DIR/Dist/知序.app"
  [[ ! -L "$SCRIPT_DIR/Dist" && ! -L "$bundle" ]] || { print -u2 '拒绝符号链接输出'; return 1; }
  mkdir -p "$bundle/Contents/MacOS" "$bundle/Contents/Resources"
  xcrun swiftc -parse-as-library -swift-version 5 -O -target "$(uname -m)-apple-macosx13.0" "$SCRIPT_DIR"/Sources/*.swift -o "$bundle/Contents/MacOS/Zhixu"
  cp "$SCRIPT_DIR/Info.plist" "$bundle/Contents/Info.plist"
  cp -R "$SCRIPT_DIR/../Web/Assets/." "$bundle/Contents/Resources/"
  (
    cd "$SCRIPT_DIR"
    /usr/bin/shasum -a 256 Sources/*.swift Info.plist
  ) > "$bundle/Contents/Resources/SourceManifest.sha256"
  (
    cd "$SCRIPT_DIR/../Web/Assets"
    /usr/bin/shasum -a 256 -- **/*(.)
  ) > "$bundle/Contents/Resources/ResourceManifest.sha256"
  /usr/bin/codesign --force --sign - "$bundle"
  /usr/bin/codesign --verify --deep --strict "$bundle"
  print "构建完成：$bundle"
}
main() {
  show_intro "${1:-}"
  build_app
}
main "$@"
