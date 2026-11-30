#!/bin/sh
# 脚本自述：数据库数据归零入口，将交互交给学术服务平台共用脚本。

# 从当前入口定位共用目录，保留终端输入和退出码。
main() {
  script_root="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd -P)" || return 1
  exec /bin/sh "$script_root/../公共组件/数据库数据归零/启动.sh"
}

main
