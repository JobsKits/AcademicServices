"""Jobs 桌面客户端环境准备、打包与启动；以本文件位置寻址。"""
import argparse
import datetime
import importlib.util
import json
import os
import re
import shutil
import subprocess
import sys
import venv
from pathlib import Path

PROJECT = Path(__file__).resolve().parents[1]
DELIVERY = PROJECT.parent
ENV = PROJECT / ".build-venv"
DIST = DELIVERY / "Dist"
WORK = PROJECT / ".build"


# JOBS_INPUT_CHOICE_STYLE_BEGIN
# 只格式化输入提示，读取和取消仍由原 input 处理。
def jobs_prompt_render(message: str, *, intro: bool = False) -> str:
    import os
    import re
    import sys

    plain = re.sub(r"\x1b\[[0-9;:]*m", "", str(message))
    environment = os.environ
    if (not sys.stdin or not sys.stdout or not sys.stdin.isatty() or not sys.stdout.isatty()
            or "NO_COLOR" in environment or environment.get("PLAIN_OUTPUT") == "1"
            or environment.get("IS_SOURCETREE_RUNTIME") == "1"
            or any(key.upper().startswith(("SOURCETREE", "SOURCE_TREE")) for key in environment)):
        return plain
    if environment.get("TERM") == "dumb" or (not environment.get("TERM") and os.name != "nt"):
        return plain
    if os.name == "nt":
        import ctypes
        from ctypes import wintypes

        kernel = ctypes.WinDLL("kernel32", use_last_error=True)
        kernel.GetStdHandle.argtypes = [wintypes.DWORD]
        kernel.GetStdHandle.restype = wintypes.HANDLE
        kernel.GetConsoleMode.argtypes = [wintypes.HANDLE, ctypes.POINTER(wintypes.DWORD)]
        kernel.GetConsoleMode.restype = wintypes.BOOL
        mode = wintypes.DWORD()
        if not kernel.GetConsoleMode(kernel.GetStdHandle(-11), ctypes.byref(mode)) or not mode.value & 4:
            return plain
    elif not environment.get("TERM"):
        return plain
    color = "0;32" if intro else "1;31"
    return f"\x1b[{color}m{plain}\x1b[0m" if plain else plain
# JOBS_INPUT_CHOICE_STYLE_END

def confirm(message):
    try:
        if input(jobs_prompt_render(message)) != "":
            raise RuntimeError("已取消，未继续当前流程")
    except EOFError as error:
        raise RuntimeError("没有交互输入，流程停止；请双击平台入口") from error


def intro(mode, confirmed=False):
    if confirmed:
        return
    title = "生成安装包" if mode == "build" else "源码运行"
    print(jobs_prompt_render(f"知序桌面端 · {title}", intro=True))
    print(jobs_prompt_render("准备项目虚拟环境，缺少依赖时单独确认下载。日志在 .build/session.log。", intro=True))
    if mode == "build":
        print(jobs_prompt_render("清理旧 Dist，按时间建目录输出安装包。成功后打开目录并启动应用。", intro=True))
    if not sys.stdin.isatty():
        raise RuntimeError("请在交互终端运行。")
    try:
        while input(jobs_prompt_render("按回车继续，Ctrl+C 取消。")):
            pass
    except EOFError as error:
        raise RuntimeError("输入结束，已停止。") from error


def execute(args, **kwargs):
    print("执行：", " ".join(str(a) for a in args), flush=True)
    with subprocess.Popen([str(a) for a in args], stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, errors="replace", **kwargs) as process:
        for line in process.stdout:
            print(line, end="", flush=True)
        code = process.wait()
    if code:
        raise RuntimeError("命令失败，退出码 " + str(code))


def python_path():
    return ENV / ("Scripts/python.exe" if os.name == "nt" else "bin/python")


def jobs_package_source(official, mirror, sample, marker):
    """仅读取出口地区，测公共索引后再安装一次，保持原有版本锁和校验。"""
    import time

    def fetch(url, limit):
        try:
            response = subprocess.run(
                ["curl", "-q", "-fsSL", "--proto", "=https", "--proto-redir", "=https",
                 "--connect-timeout", "2", "--max-time", "4", "--max-filesize", str(limit), url],
                capture_output=True, timeout=6,
            )
        except (OSError, subprocess.TimeoutExpired):
            return b""
        if response.returncode in (130, -2):
            raise KeyboardInterrupt
        return response.stdout if not response.returncode else b""

    region = os.getenv("JOBS_DOWNLOAD_REGION", "").upper()
    if not region:
        trace = fetch("https://www.cloudflare.com/cdn-cgi/trace", 4096)
        codes = [row[4:] for row in trace.splitlines() if row.startswith(b"loc=")]
        region = codes[0].decode("ascii", "replace") if len(codes) == 1 else ""
    if region != "OVERSEAS" and (len(region) != 2 or not region.isascii() or not region.isalpha() or region in ("XX", "T1")):
        region = "unknown"
    best, fastest = "", 0
    for origin in ((mirror, official) if region == "CN" else (official,)):
        start = time.monotonic()
        payload = fetch(origin + sample, 1048576)
        elapsed = max(time.monotonic() - start, 0.001)
        if marker not in payload:
            continue
        speed = len(payload) / elapsed
        if speed > fastest:
            best, fastest = origin, speed
        if speed >= 32768 or (len(payload) < 16384 and elapsed < 1):
            break
    display_source = best or "未取得有效样本，沿用原配置"
    if (best.startswith(("https://", "http://")) and sys.stderr and sys.stderr.isatty()
            and "NO_COLOR" not in os.environ and os.getenv("TERM") not in (None, "", "dumb")
            and os.getenv("PLAIN_OUTPUT") != "1" and os.getenv("IS_SOURCETREE_RUNTIME") != "1"
            and not any(key.upper().startswith(("SOURCETREE", "SOURCE_TREE")) for key in os.environ)):
        display_source = f"\033[34;4m{best}\033[0m"
    print(f"下载出口 {region} · {display_source}", file=sys.stderr)
    return best


def jobs_pip_args(python):
    if any(key in os.environ for key in (
        "PIP_CONFIG_FILE", "PIP_INDEX_URL", "PIP_EXTRA_INDEX_URL", "PIP_FIND_LINKS", "PIP_NO_INDEX",
        "PIP_PROXY", "PIP_TRUSTED_HOST", "UV_INDEX", "UV_DEFAULT_INDEX", "UV_INDEX_URL", "UV_OFFLINE",
    )):
        return []
    try:
        config = subprocess.run([str(python), "-I", "-B", "-m", "pip", "config", "list"],
                                capture_output=True, timeout=8)
    except (OSError, subprocess.TimeoutExpired):
        return []
    if config.returncode in (130, -2):
        raise KeyboardInterrupt
    if config.returncode or any(key in config.stdout.lower() for key in (
        b"index-url", b"no-index", b"find-links", b"trusted-host", b"proxy",
    )):
        return []
    index = jobs_package_source("https://pypi.org/simple", "https://pypi.tuna.tsinghua.edu.cn/simple",
                                "/pip/", b".whl")
    return ["--index-url", index + "/"] if index else []


def ensure_environment(mode):
    requirements_name = "build-requirements.txt" if mode == "build" else "requirements.txt"
    project_metadata = (PROJECT / "pyproject.toml").read_text(encoding="utf-8")
    ranges = re.findall(
        r'^\s*requires-python\s*=\s*">=([0-9]+\.[0-9]+),<([0-9]+\.[0-9]+)"[ 	]*$',
        project_metadata,
        re.MULTILINE,
    )
    if len(ranges) != 1:
        raise RuntimeError("无法读取唯一有效的 Python 兼容范围")
    minimum, maximum = (tuple(map(int, part.split("."))) for part in ranges[0])
    if not minimum <= sys.version_info[:2] < maximum or sys.version_info.releaselevel != "final":
        raise RuntimeError(f"需要符合 pyproject.toml 中 >= {ranges[0][0]} 且 < {ranges[0][1]} 的稳定 Python")

    requested = {}
    for line in (PROJECT / requirements_name).read_text(encoding="utf-8").splitlines():
        requirement = line.strip()
        if not requirement or requirement.startswith("#"):
            continue
        match = re.fullmatch(r"([A-Za-z0-9_.-]+)==([A-Za-z0-9][A-Za-z0-9._+!-]*)", requirement)
        if not match or match[1] in requested:
            raise RuntimeError(f"{requirements_name} 必须逐行给出唯一的固定依赖版本")
        requested[match[1]] = match[2]
    if not requested:
        raise RuntimeError(f"{requirements_name} 没有可核验的固定依赖")

    current = python_path()
    if not current.exists():
        venv.EnvBuilder(with_pip=True, system_site_packages=True).create(ENV)
    index_args = None
    for name, version in requested.items():
        expected = name + "==" + version
        check = [
            current, "-c", "import importlib.metadata,sys; assert importlib.metadata.version(sys.argv[1]) == sys.argv[2]",
            name, version,
        ]
        probe = subprocess.run([str(argument) for argument in check], capture_output=True)
        if probe.returncode:
            confirm(f"缺少 {expected}。将在工程虚拟环境内补齐依赖。直接回车安装，任意字符取消：")
            if index_args is None:
                index_args = jobs_pip_args(current)
            execute([current, "-m", "pip", "install", *index_args, "--disable-pip-version-check", expected])
            execute(check)
    return current


def checked_dist():
    if DIST.is_symlink() or DIST.name != "Dist" or DIST.parent != DELIVERY or DIST.resolve() == PROJECT:
        raise RuntimeError("拒绝清理异常 Dist 路径")
    if not DIST.exists():
        return
    for shortcut in (DELIVERY / "知序.app", DELIVERY / "知序.dmg"):
        if shortcut.is_symlink():
            try:
                shortcut.resolve().relative_to(DIST.resolve())
            except ValueError as error:
                raise RuntimeError("快捷入口指向其它应用，拒绝改动") from error
            shortcut.unlink()
        elif shortcut.exists():
            raise RuntimeError("快捷入口同名真实文件存在，拒绝覆盖")
    for name in ("知序.exe.lnk", "知序.zip.lnk"):
        shortcut = DELIVERY / name
        if shortcut.exists():
            # 本构建器只管理随自身清单登记且哈希一致的快捷方式。
            import hashlib
            manifest = WORK / "shortcuts.json"
            known = json.loads(manifest.read_text()) if manifest.exists() else {}
            if hashlib.sha256(shortcut.read_bytes()).hexdigest() != known.get(name):
                raise RuntimeError("现有快捷方式未获本应用清单确认，拒绝覆盖")
            shortcut.unlink()
    shutil.rmtree(DIST)
    if DIST.exists():
        raise RuntimeError("旧产物未成功清除")


def shortcut_windows(executable, package, stamp):
    import hashlib
    script = WORK / "shortcut.ps1"
    script.write_text('param($Link,$Target,$Directory)\n$w=New-Object -ComObject WScript.Shell\n$s=$w.CreateShortcut($Link)\n$s.TargetPath=$Target\n$s.WorkingDirectory=$Directory\n$s.Save()\n', encoding="utf-8-sig")
    manifest = {}
    for name, target in (("知序.exe.lnk", executable), ("知序.zip.lnk", package)):
        link = DELIVERY / name
        if link.exists():
            raise RuntimeError("快捷入口同名真实文件存在")
        execute(["powershell.exe", "-NoProfile", "-File", script, link, target, stamp])
        manifest[name] = hashlib.sha256(link.read_bytes()).hexdigest()
    (WORK / "shortcuts.json").write_text(json.dumps(manifest), encoding="utf-8")


def build(current):
    if sys.platform not in ("darwin", "win32"):
        raise RuntimeError("安装包须在MacOS或Windows目标平台本机生成")
    if sys.platform == "darwin" and not shutil.which("hdiutil"):
        raise RuntimeError("缺少MacOS系统hdiutil，停止构建")
    checked_dist()
    stamp = DIST / datetime.datetime.now().strftime("%Y.%m.%d %H-%M-%S")
    stamp.mkdir(parents=True)
    args = [current, "-m", "PyInstaller", "--noconfirm", "--windowed", "--noupx", "--name", "Zhixu", "--paths", PROJECT / "src", "--add-data", str(PROJECT / "src/zhixu/Assets") + os.pathsep + "zhixu/Assets", "--distpath", stamp, "--workpath", WORK / "work", "--specpath", WORK / "spec"]
    # Homebrew等非wheel布局不能依赖上游Hook隐式发现平台插件；按Qt真实插件根显式打包。
    plugin_root = Path(subprocess.check_output([str(current), "-c", "from PySide6.QtCore import QLibraryInfo; print(QLibraryInfo.path(QLibraryInfo.PluginsPath))"], text=True).strip())
    plugin_destination = "PySide6/plugins" if os.name == "nt" else "PySide6/Qt/plugins"
    platform_file = "qwindows.dll" if os.name == "nt" else "libqcocoa.dylib"
    if not (plugin_root / "platforms" / platform_file).is_file():
        raise RuntimeError("缺少本机Qt平台插件：" + str(plugin_root / "platforms" / platform_file))
    for group in ("platforms", "imageformats", "iconengines"):
        for plugin in sorted((plugin_root / group).glob("*")):
            if plugin.is_file() and plugin.suffix.lower() in (".dll", ".dylib", ".so"):
                if group != "platforms" and "svg" not in plugin.name.lower():
                    continue
                args += ["--add-binary", str(plugin) + os.pathsep + plugin_destination + "/" + group]
    if sys.platform == "darwin":
        args += ["--osx-bundle-identifier", "asia.zhixu.desktop"]
    args += [PROJECT / "src/entry.py"]
    execute(args, cwd=PROJECT)
    freeze = subprocess.check_output([str(current), "-m", "pip", "freeze"], text=True)
    (stamp / "构建依赖快照.txt").write_text(freeze, encoding="utf-8")
    if sys.platform == "darwin":
        app = stamp / "Zhixu.app"
        if not (app / "Contents/MacOS/Zhixu").is_file() or not (app / "Contents/Frameworks/zhixu/Assets/brand.svg").is_file():
            raise RuntimeError("APP入口或包内品牌资源缺失")
        smoke_image = WORK / "frozen-smoke.png"
        smoke_image.unlink(missing_ok=True)
        smoke_env = dict(os.environ, ZHIXU_DATA_DIR=str(WORK / "smoke-data"))
        smoke_env.pop("PYTHONPATH", None)
        smoke_env.pop("VIRTUAL_ENV", None)
        execute([app / "Contents/MacOS/Zhixu", "--screenshot", smoke_image], env=smoke_env, cwd=WORK)
        if not smoke_image.exists() or not smoke_image.stat().st_size:
            raise RuntimeError("安装包首次界面验证失败，不发布快捷入口")
        dmg = stamp / "Zhixu.dmg"
        execute(["hdiutil", "create", "-volname", "Zhixu", "-srcfolder", app, "-ov", "-format", "UDZO", dmg])
        if not dmg.exists() or not dmg.stat().st_size:
            raise RuntimeError("DMG未生成")
        for name, target in (("知序.app", app), ("知序.dmg", dmg)):
            (DELIVERY / name).symlink_to(target.relative_to(DELIVERY))
        execute(["open", "-R", dmg])
        execute(["open", "-n", app])
    else:
        executable = stamp / "Zhixu/Zhixu.exe"
        if not executable.exists():
            raise RuntimeError("EXE未生成")
        package = Path(shutil.make_archive(str(stamp / "Zhixu"), "zip", root_dir=stamp, base_dir="Zhixu"))
        shortcut_windows(executable, package, stamp)
        subprocess.Popen(["explorer.exe", str(stamp)])
        subprocess.Popen([str(executable)], cwd=executable.parent)
    print("成功：本次产物位于 " + str(stamp))


def main():
    parser = argparse.ArgumentParser(description="知序桌面端开发与打包工具")
    parser.add_argument("mode", choices=["run", "build", "check"])
    parser.add_argument("--entry-confirmed", action="store_true", help="外层入口已展示自述并取得本次回车确认")
    options = parser.parse_args()
    if options.mode == "check":
        print(json.dumps({"project": str(PROJECT), "python": sys.version, "pyside": importlib.util.find_spec("PySide6") is not None, "dist_symlink": DIST.is_symlink()}, ensure_ascii=False, indent=2))
        return 0
    intro(options.mode, options.entry_confirmed)
    WORK.mkdir(exist_ok=True)
    # 内层直调同样保留日志；外层设置标记时由平台入口统一落盘。
    if not os.getenv("ZHIXU_ENTRY_LOGGING"):
        class Tee:
            def __init__(self, terminal, log):
                self.terminal, self.log = terminal, log
            def write(self, content):
                display = content
                if (self.terminal.isatty() and os.name != "nt" and os.getenv("TERM") not in ("", None, "dumb")
                        and "NO_COLOR" not in os.environ and os.getenv("PLAIN_OUTPUT") != "1"
                        and os.getenv("IS_SOURCETREE_RUNTIME") != "1"):
                    def highlight(match):
                        tone = 32 if int(match[2]) == 0 else 31
                        return f"{match[1]}\x1b[{tone}m{match[2]}\x1b[0m"
                    display = re.sub(r"(退出码[：: ]+)(-?\d+)", highlight, content)
                self.terminal.write(display)
                self.log.write(content)
            def flush(self):
                self.terminal.flush()
                self.log.flush()
        logfile = (WORK / "session.log").open("w", encoding="utf-8")
        sys.stdout = Tee(sys.stdout, logfile)
        sys.stderr = Tee(sys.stderr, logfile)
    current = ensure_environment(options.mode)
    if options.mode == "build":
        build(current)
    else:
        environment = dict(os.environ, PYTHONPATH=str(PROJECT / "src"))
        execute([current, "-m", "zhixu.app"], env=environment, cwd=PROJECT)
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except (RuntimeError, OSError, KeyboardInterrupt) as error:
        print("失败：" + str(error), file=sys.stderr)
        raise SystemExit(1)
