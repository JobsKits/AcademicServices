#!/usr/bin/env python3
"""隔离验证反部署：仅操作临时工程，不安装依赖、不连接真实数据库。"""

from __future__ import annotations

import os
import importlib.util
import hashlib
from pathlib import Path
import pty
import re
import select
import shutil
import signal
import subprocess
import sys
import tempfile
import time
import unittest


ROOT = next(parent for parent in Path(__file__).resolve().parents
            if (parent / "代码").is_dir() and (parent / "测试").is_dir())
DEPLOY = ROOT / "部署"
PLATFORMS = ("MacOS", "Ubuntu", "Debian", "RockyLinux", "AlibabaCloudLinux", "Alpine", "FreeBSD")
BEGIN_LIFECYCLE = "# BEGIN JOBS DEPLOYMENT LIFECYCLE"
END_LIFECYCLE = "# END JOBS DEPLOYMENT LIFECYCLE"


def platform_entry(deploy, platform, *, undeploy=False):
    """定位真实平台实施脚本，不经过快捷入口。"""
    action = "反部署" if undeploy else "部署"
    suffix = "command" if platform == "MacOS" else "sh"
    name = f"【{platform}】{action}.{suffix}"
    return deploy / platform / name / name


def embedded_lifecycle(entry):
    """只提取标记内函数定义，绝不执行真实入口的 main。"""
    lines = entry.read_text(encoding="utf-8").splitlines()
    if lines.count(BEGIN_LIFECYCLE) != 1 or lines.count(END_LIFECYCLE) != 1:
        raise ValueError(f"生命周期内嵌标记缺失或重复：{entry}")
    begin, end = lines.index(BEGIN_LIFECYCLE), lines.index(END_LIFECYCLE)
    if begin >= end:
        raise ValueError(f"生命周期内嵌标记顺序错误：{entry}")
    block_lines = lines[begin + 1:end]
    # 部分平台把展示保护插入生命周期标记内；隔离测试仅加载原生生命周期函数。
    for first, last in (("# >>> Jobs terminal style protection v1 >>>",
                         "# <<< Jobs terminal style protection v1 <<<"),
                        ("# JOBS_INPUT_CHOICE_STYLE_BEGIN", "# JOBS_INPUT_CHOICE_STYLE_END")):
        if first not in block_lines and last not in block_lines:
            continue
        if block_lines.count(first) != 1 or block_lines.count(last) != 1:
            raise ValueError(f"展示保护标记缺失或重复：{entry}")
        first_index, last_index = block_lines.index(first), block_lines.index(last)
        if first_index >= last_index:
            raise ValueError(f"展示保护标记顺序错误：{entry}")
        block_lines = block_lines[:first_index] + block_lines[last_index + 1:]
    function_start = block_lines.index("lc_message() {")
    comments = [line for line in block_lines[:function_start] if line.strip()]
    if any(not line.startswith('#') for line in comments):
        raise ValueError(f"生命周期函数前混入未识别的执行逻辑：{entry}")
    block = "\n".join(comments + block_lines[function_start:]) + "\n"
    if sum(line.startswith('lc_') and '() {' in line for line in block.splitlines()) < 28:
        raise ValueError(f"生命周期函数数量不足：{entry}")
    for function in ("lc_context", "lc_begin", "lc_checkpoint", "lc_finalize", "lc_redeploy_matches", "lc_undeploy_main"):
        if f"\n{function}() {{" not in "\n" + block:
            raise ValueError(f"内嵌块缺少{function}：{entry}")
    if '\nmain "$@"' in block or "\nmain() {" in block:
        raise ValueError(f"内嵌块混入入口执行：{entry}")
    return block


class UndeploymentTests(unittest.TestCase):
    """运行真实生命周期函数，业务文件和选择器均来自独立临时目录。"""

    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(prefix="反部署 中文 空格 ")
        self.addCleanup(self.temp.cleanup)
        self.work = Path(self.temp.name).resolve()
        self.project = self.work / "改名工程 ! $ ` ' (测试)"
        self.server = self.project / "代码/项目代码/后端/后端代码"
        (self.server / "cmd/server").mkdir(parents=True)
        (self.server / "go.mod").write_text("module fixture\ngo 1.27\n", encoding="utf-8")
        self.deploy = self.project / "部署"
        shutil.copytree(DEPLOY, self.deploy)
        self.helper = self.work / "extracted-lifecycle.sh"
        self.helper.write_text(embedded_lifecycle(platform_entry(self.deploy, "MacOS", undeploy=True)), encoding="utf-8")
        self.tools = self.work / "假工具"
        self.tools.mkdir()
        self.backups = self.server.parent / "反部署备份"
        self.env = {**os.environ, "SERVER_ROOT": str(self.server),
                    "DEPLOY_ROOT": str(self.deploy), "PLATFORM_ID": "MacOS",
                    "LIFECYCLE_HELPER": str(self.helper),
                    "LOG_FILE": str(self.server / ".runtime/logs/deploy-fixture.log"),
                    "PATH": str(self.tools) + os.pathsep + os.environ["PATH"],
                    "TERM": "dumb", "NO_COLOR": "1", "LC_ALL": "C",
                    "FZF_DEFAULT_OPTS": "--filter=apply --bind=start:execute(touch forbidden)",
                    "FZF_DEFAULT_OPTS_FILE": "/not/a/user/file",
                    "FZF_DEFAULT_COMMAND": "touch forbidden"}
        for name in ("DATABASE_URL", "PGSERVICE", "PGPASSWORD"):
            self.env.pop(name, None)

    def run_shell(self, body, *, shell="sh", check=False, changes=None):
        script = self.work / ("fixture-" + shell + ".sh")
        script.write_text('set -eu\njobs_prompt_output() { "$@"; }\n. "$LIFECYCLE_HELPER"\n' + body + "\n", encoding="utf-8")
        result = subprocess.run([shell, str(script)], cwd="/", env={**self.env, **(changes or {})},
                                text=True, capture_output=True, timeout=30)
        if check:
            self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        return result

    def baseline(self):
        for directory in (".runtime/bin", ".runtime/logs", ".tools/shared", "data"):
            (self.server / directory).mkdir(parents=True, exist_ok=True)
        for file, text in {".runtime/bin/server": "original-program\n",
                           ".runtime/config.env": "DATABASE_URL=\nADMIN_PASSWORD=fixture-original\n",
                           ".runtime/logs/prior.log": "previous-log\n",
                           ".tools/shared/other-project": "shared-sdk\n",
                           "data/state.json": '{"fixture":"business-with-attachment"}\n'}.items():
            (self.server / file).write_text(text, encoding="utf-8")

    def create_deployment(self):
        return self.run_shell('''lc_begin
mkdir -p "$SERVER_ROOT/.runtime/bin" "$SERVER_ROOT/.runtime/logs" "$SERVER_ROOT/.tools/new-tool"
printf 'deployed-program\\n' > "$SERVER_ROOT/.runtime/bin/server"
printf 'DATABASE_URL=\\nADMIN_PASSWORD=fixture-deployed\\n' > "$SERVER_ROOT/.runtime/config.env"
printf 'owned-tool\\n' > "$SERVER_ROOT/.tools/new-tool/owned"
printf 'current-log\\n' > "$LOG_FILE"
lc_checkpoint
lc_finalize''', check=True)

    def inventory(self):
        return {str(path.relative_to(self.project)): path.read_bytes()
                for path in self.project.rglob("*") if path.is_file() and not path.is_symlink()}

    def selector(self, choices, *, exit_code=0):
        selection = self.tools / 'fzf'
        selection.write_text('#!' + sys.executable + '\n' + '''import os, pathlib, sys
if any(os.environ.get(name) for name in ('FZF_DEFAULT_OPTS', 'FZF_DEFAULT_OPTS_FILE', 'FZF_DEFAULT_COMMAND')):
    sys.exit(91)
if '--help' in sys.argv:
    print('--accept-nth --height')
    sys.exit(0)
sys.stdin.read()
counter = pathlib.Path(os.environ['SELECTOR_COUNTER'])
index = int(counter.read_text()) if counter.exists() else 0
counter.write_text(str(index + 1))
choices = os.environ['SELECTOR_CHOICES'].split('|')
print(choices[min(index, len(choices) - 1)])
sys.exit(int(os.environ['SELECTOR_EXIT']))
''', encoding='utf-8')
        selection.chmod(0o755)
        return {'FZF_BIN': str(selection), 'SELECTOR_COUNTER': str(self.tools / 'counter'),
                'SELECTOR_CHOICES': '|'.join(choices), 'SELECTOR_EXIT': str(exit_code)}

    def run_terminal(self, body, *, answers='\n\n\n', changes=None, shell='sh', when_prompt=None):
        script = self.work / 'terminal-fixture.sh'
        script.write_text('set -eu\njobs_prompt_output() { "$@"; }\n. "$LIFECYCLE_HELPER"\n' + body + '\n', encoding='utf-8')
        master, slave = pty.openpty()
        process = subprocess.Popen([shell, str(script)], cwd='/', env={**self.env, **(changes or {})},
                                   stdin=slave, stdout=slave, stderr=slave)
        os.close(slave)
        output = bytearray()
        try:
            sent = when_prompt is None
            if sent:
                os.write(master, answers.encode())
            deadline = time.monotonic() + 20
            while time.monotonic() < deadline:
                if select.select([master], [], [], .1)[0]:
                    try:
                        part = os.read(master, 65536)
                    except OSError:
                        break
                    if not part:
                        break
                    output.extend(part)
                    if not sent and when_prompt[0].encode() in output:
                        when_prompt[1]()
                        os.write(master, answers.encode())
                        sent = True
                elif process.poll() is not None:
                    break
            try:
                process.wait(timeout=1)
            except subprocess.TimeoutExpired:
                process.kill()
                self.fail('反部署隔离终端超时：' + output.decode(errors='replace'))
            self.assertTrue(sent, output.decode(errors='replace'))
        finally:
            if process.poll() is None:
                process.kill()
                process.wait()
            os.close(master)
        return process.returncode, output.decode(errors='replace')

    def test_01_all_platforms_embed_equivalent_portable_functions(self):
        self.assertTrue(self.helper.is_file())
        expected = self.helper.read_text()
        identity_start = "# 固定时间、字符集与列宽"
        identity_end = "# 用跨系统共享目录锁"

        def identity_functions(block):
            start = block.index(identity_start)
            return block[start:block.index(identity_end, start)]

        mac_identity = identity_functions(expected)
        unix_identity = identity_functions(embedded_lifecycle(platform_entry(self.deploy, "Ubuntu")))
        def lifecycle_without_navigation(block):
            return re.sub(r"(?ms)^lc_(?:pick|undeploy_main)\(\) \{\n.*?^\}\n", "", block)

        mac_confirmation = '直接回车复核授权并执行；其它输入取消：'
        other_confirmation = '按一次空格后回车复核授权；其它输入取消：'
        self.assertFalse((self.deploy / "公共组件/部署生命周期.sh").exists())
        for platform in PLATFORMS:
            for undeploy in (False, True):
                with self.subTest(platform=platform, undeploy=undeploy):
                    entry = platform_entry(self.deploy, platform, undeploy=undeploy)
                    block = embedded_lifecycle(entry)
                    confirmation = mac_confirmation if platform == 'MacOS' else other_confirmation
                    self.assertEqual(block.count(confirmation), 1)
                    if undeploy:
                        self.assertIn(f"academic_config_read '{confirmation}'", block)
                        expected_answer = '[ -z "$lc_authorization" ]' if platform == 'MacOS' else '[ "$lc_space" = \' \' ]'
                        self.assertIn(expected_answer, block)
                    if platform != 'MacOS':
                        self.assertEqual(identity_functions(block), unix_identity)
                        block = block.replace(unix_identity, mac_identity)
                        block = block.replace('for lc_role in wrapper server tunnel; do',
                                              'for lc_role in wrapper server tunnel jobsim; do')
                    if platform == 'MacOS' and not undeploy:
                        self.assertIn('in wrapper|server|tunnel|jobsim)', block)
                        block = block.replace('in wrapper|server|tunnel|jobsim)', 'in wrapper|server|tunnel)')
                    self.assertEqual(lifecycle_without_navigation(block), lifecycle_without_navigation(expected))
                    self.assertNotIn('公共组件/部署生命周期.sh', entry.read_text())
        for shell in ("sh", "bash", "zsh"):
            if not shutil.which(shell):
                continue
            result = self.run_shell('command -v lc_begin\ncommand -v lc_checkpoint\ncommand -v lc_undeploy_main', shell=shell)
            self.assertEqual(result.returncode, 0, result.stdout + result.stderr)

    def test_unix_process_identity_is_stable_and_checks_legacy_records(self):
        for platform in PLATFORMS:
            if platform == 'MacOS':
                continue
            shell = 'sh' if platform in ('Alpine', 'FreeBSD') else 'bash'
            for undeploy in (False, True):
                with self.subTest(platform=platform, undeploy=undeploy):
                    helper = self.work / '身份 中文 空格.sh'
                    helper.write_text(embedded_lifecycle(platform_entry(self.deploy, platform, undeploy=undeploy)))
                    self.run_shell(r'''
before="$(LC_ALL=C TZ=Asia/Shanghai COLUMNS=40 lc_identity "$$")"
after="$(LC_ALL=C.UTF-8 TZ=UTC0 COLUMNS=200 lc_identity "$$")"
[ "$before" = "$after" ]
case "$after" in 'v2 '*) ;; *) exit 1;; esac
legacy="$(LC_ALL=C TZ=Asia/Shanghai ps -p "$$" -o lstart= -o args=)"
LC_ALL=C TZ=Asia/Shanghai lc_identity_matches "$$" "$legacy" "$after"
if lc_identity_matches "$$" "$after forged" "$after"; then exit 1; fi
if lc_identity_matches "$$" "$legacy forged" "$after"; then exit 1; fi
# A ps build without the wide option must still use its supported POSIX form.
ps() {
  [ "$1" != -ww ] || return 1
  command ps "$@"
}
fallback="$(LC_ALL=C TZ=Asia/Shanghai COLUMNS=18 lc_identity "$$")"
case "$fallback" in 'v2 '*) ;; *) exit 1;; esac
[ "$fallback" = "$(LC_ALL=C.UTF-8 TZ=UTC0 COLUMNS=200 lc_identity "$$")" ]
''', shell=shell, check=True, changes={'LIFECYCLE_HELPER': str(helper)})

    def test_02_restore_original_program_config_and_keep_shared_tools(self):
        self.baseline()
        self.create_deployment()
        self.run_shell('lc_validate_owner\nlc_restore_resources', check=True)
        self.assertEqual((self.server / '.runtime/bin/server').read_text(), 'original-program\n')
        self.assertIn('fixture-original', (self.server / '.runtime/config.env').read_text())
        self.assertEqual((self.server / '.tools/shared/other-project').read_text(), 'shared-sdk\n')
        self.assertFalse((self.server / '.tools/new-tool').exists())
        self.assertTrue((self.server / 'data/state.json').is_file())
        self.run_shell('lc_validate_owner\nlc_restore_resources', check=True)

    def test_03_later_changes_remain_and_restoration_reports_incomplete(self):
        self.baseline()
        self.create_deployment()
        binary = self.server / '.runtime/bin/server'
        binary.write_text('later-user-program\n')
        result = self.run_shell('lc_validate_owner\nlc_restore_resources')
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(binary.read_text(), 'later-user-program\n')
        self.assertIn('保留', result.stdout + result.stderr)

    def test_04_unknown_file_in_preexisting_directory_is_preserved_and_reported(self):
        self.baseline()
        self.create_deployment()
        unknown = self.server / '.tools/shared/new-other-project'
        unknown.write_text('unowned-file\n')
        result = self.run_shell('lc_validate_owner\nlc_restore_resources')
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(unknown.read_text(), 'unowned-file\n')
        self.assertIn('保留', result.stdout + result.stderr)

    def test_05_corrupt_original_backup_stops_overwrite(self):
        self.baseline()
        self.create_deployment()
        original = self.server / '.deployment-state/posix/originals/.runtime/bin/server'
        original.write_text('corrupted-original\n')
        result = self.run_shell('lc_validate_owner\nlc_restore_resources')
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual((self.server / '.runtime/bin/server').read_text(), 'deployed-program\n')

    def test_06_symlink_resource_is_rejected_without_touching_target(self):
        self.baseline()
        self.create_deployment()
        outside = self.work / 'outside-program'
        outside.write_text('outside\n')
        binary = self.server / '.runtime/bin/server'
        binary.unlink()
        binary.symlink_to(outside)
        result = self.run_shell('lc_validate_owner\nlc_restore_resources')
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(outside.read_text(), 'outside\n')
        self.assertTrue(binary.is_symlink())

    def test_07_backup_contains_business_and_matching_config_before_source_clear(self):
        self.baseline()
        self.create_deployment()
        source = (self.server / 'data/state.json').read_bytes()
        config = (self.server / '.runtime/config.env').read_bytes()
        self.run_shell('lc_validate_owner\nlc_backup_and_clear_data backup', check=True)
        self.assertFalse((self.server / 'data').exists())
        destinations = [path for path in self.backups.iterdir() if path.is_dir()]
        self.assertEqual(len(destinations), 1)
        self.assertEqual((destinations[0] / 'data/state.json').read_bytes(), source)
        self.assertEqual((destinations[0] / 'config.env').read_bytes(), config)
        self.assertEqual(destinations[0].stat().st_mode & 0o777, 0o700)

    def test_08_failed_backup_preserves_source_and_resources(self):
        self.baseline()
        self.create_deployment()
        source = (self.server / 'data/state.json').read_bytes()
        result = self.run_shell('lc_validate_owner\ncp() { return 81; }\nlc_backup_and_clear_data backup')
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual((self.server / 'data/state.json').read_bytes(), source)
        self.assertEqual((self.server / '.runtime/bin/server').read_text(), 'deployed-program\n')
        self.assertFalse((self.server / '.deployment-state/posix/data-completed').exists())

    def test_09_source_change_during_backup_preserves_source_and_original_backup(self):
        self.baseline()
        self.create_deployment()
        before = (self.server / 'data/state.json').read_bytes()
        result = self.run_shell('''lc_validate_owner
cp() {
  command cp "$@" || return
  if [ "$1" = -pR ]; then printf 'changed-during-backup\\n' >> "$SERVER_ROOT/data/state.json"; fi
}
lc_backup_and_clear_data backup''')
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual((self.server / 'data/state.json').read_bytes(), before + b'changed-during-backup\n')
        backups = list(self.backups.glob('*/data/state.json'))
        self.assertEqual(len(backups), 1)
        self.assertEqual(backups[0].read_bytes(), before)
        self.assertFalse((self.server / '.deployment-state/posix/data-completed').exists())

    def test_10_external_database_or_active_marker_prevents_any_source_clear(self):
        for reason in ('database', 'marker'):
            with self.subTest(reason=reason):
                self.baseline()
                if reason == 'database':
                    (self.server / '.runtime/config.env').write_text('DATABASE_URL=postgres://synthetic.invalid/fixture\n')
                else:
                    (self.server / 'data/.server-lock').write_text('pid=' + str(os.getpid()) + '\nstarted=2026-11-04T00:00:00Z\n')
                result = self.run_shell('lc_context\nmkdir -p "$LC_STATE"\nlc_backup_and_clear_data backup')
                self.assertNotEqual(result.returncode, 0)
                self.assertTrue((self.server / 'data/state.json').is_file())
                self.assertFalse(self.backups.exists())
                if reason == 'database':
                    (self.server / '.runtime/config.env').write_text('DATABASE_URL=\n')

    def test_11_read_only_and_eof_do_not_write_or_stop_processes(self):
        self.baseline()
        self.create_deployment()
        before = self.inventory()
        for argument in ('--check', '--plan'):
            result = self.run_shell('lc_undeploy_main ' + argument)
            self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
            self.assertEqual(self.inventory(), before)
        result = self.run_shell('lc_undeploy_main')
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(self.inventory(), before)

    def test_12_failure_before_checkpoint_remains_recoverable_and_unlocks(self):
        result = self.run_shell('''lc_begin
mkdir -p "$SERVER_ROOT/.tools/partial"
printf 'download-interrupted\\n' > "$SERVER_ROOT/.tools/partial/archive"
lc_finalize''')
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertFalse((self.server / '.deployment-state/operation-lock').exists())
        self.run_shell('lc_validate_owner\nlc_restore_resources', check=True)
        self.assertFalse((self.server / '.tools/partial/archive').exists())

    def test_13_selector_cancel_empty_unknown_and_failure_do_not_write(self):
        self.baseline()
        self.create_deployment()
        before = self.inventory()
        for choices, exit_code in ((['cancel'], 0), ([''], 0), (['unknown'], 0),
                                   (['apply\ncancel'], 0), (['apply'], 2)):
            with self.subTest(choices=choices, exit_code=exit_code):
                (self.tools / 'counter').unlink(missing_ok=True)
                code, output = self.run_terminal('lc_undeploy_main',
                                                changes=self.selector(choices, exit_code=exit_code))
                self.assertNotEqual(code, 0, output)
                self.assertEqual(self.inventory(), before)
                self.assertFalse(self.backups.exists())

    def test_14_mac_requires_enter_before_undeploy_and_skip_preserves_data(self):
        self.baseline()
        self.create_deployment()
        before = self.inventory()
        shells = ['sh'] + (['zsh'] if shutil.which('zsh') else [])
        for shell in shells:
            for answers in ('\n保留\n \n', '\n保留\nCLEAR\n', '\n保留\n\x04'):
                with self.subTest(shell=shell, answers=repr(answers)):
                    (self.tools / 'counter').unlink(missing_ok=True)
                    code, output = self.run_terminal('lc_undeploy_main', answers=answers,
                                                    changes=self.selector(['apply']), shell=shell)
                    self.assertEqual(code, 130, output)
                    self.assertIn('直接回车复核授权并执行；其它输入取消', output)
                    self.assertEqual(self.inventory(), before)
                    self.assertFalse(self.backups.exists())
        (self.tools / 'counter').unlink(missing_ok=True)
        code, output = self.run_terminal('lc_undeploy_main', answers='\n \n\n',
                                        changes=self.selector(['apply']), shell=shells[-1])
        self.assertEqual(code, 0, output)
        self.assertEqual((self.server / 'data/state.json').read_text(), '{"fixture":"business-with-attachment"}\n')
        self.assertEqual((self.server / '.runtime/bin/server').read_text(), 'original-program\n')
        self.assertEqual(list(self.backups.glob('*/data/state.json')), [])
        self.assertTrue((self.server / '.deployment-state/posix/completed').is_file())
        before = self.inventory()
        code, output = self.run_terminal('lc_undeploy_main', answers='\n')
        self.assertEqual(code, 0, output)
        self.assertEqual(self.inventory(), before)

    def test_15_pid_identity_mismatch_never_signals_process(self):
        self.baseline()
        self.create_deployment()
        state = self.server / '.deployment-state/posix/processes'
        (state / 'server.pid').write_text(str(os.getpid()) + '\n')
        (state / 'server.identity').write_text('not-the-current-process-identity\n')
        result = self.run_shell('lc_validate_owner\nlc_stop_recorded')
        self.assertNotEqual(result.returncode, 0)
        self.assertIn('身份', result.stdout + result.stderr)
        self.assertTrue((self.server / 'data/state.json').is_file())

    def test_16_zsh_seals_runtime_and_tools_as_separate_trees(self):
        if not shutil.which('zsh'):
            self.skipTest('zsh is unavailable')
        self.run_shell('''lc_begin
mkdir -p "$SERVER_ROOT/.runtime/bin" "$SERVER_ROOT/.tools/tool"
printf 'binary\\n' > "$SERVER_ROOT/.runtime/bin/server"
printf 'tool\\n' > "$SERVER_ROOT/.tools/tool/binary"
lc_checkpoint
lc_finalize''', shell='zsh', check=True)
        manifest = (self.server / '.deployment-state/posix/after.tsv').read_text()
        self.assertIn('.runtime/bin/server', manifest)
        self.assertIn('.tools/tool/binary', manifest)

    def test_17_finalize_keeps_conflicting_previous_quick_config_outside_own_logs(self):
        self.baseline()
        quick = self.server / '.runtime/logs/quick-config.previous'
        quick.write_text('previous-config\n')
        self.run_shell('''lc_begin
printf 'current-log\\n' > "$LOG_FILE"
lc_checkpoint
printf 'outside-modification\\n' > "$SERVER_ROOT/.runtime/logs/quick-config.previous"
lc_finalize''', check=True)
        result = self.run_shell('lc_validate_owner\nlc_restore_resources')
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(quick.read_text(), 'outside-modification\n')

    def test_18_retry_keeps_original_confirmation_instead_of_rebackup_changed_source(self):
        self.baseline()
        self.create_deployment()
        before = (self.server / 'data/state.json').read_bytes()
        result = self.run_shell('''lc_validate_owner
cp() {
  command cp "$@" || return
  if [ "$1" = -pR ]; then printf 'later-change\\n' >> "$SERVER_ROOT/data/state.json"; fi
}
lc_backup_and_clear_data backup''')
        self.assertNotEqual(result.returncode, 0)
        stage = next(path for path in self.backups.iterdir() if path.is_dir())
        result = self.run_shell('lc_validate_owner\nlc_backup_and_clear_data backup')
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(len(list(self.backups.iterdir())), 1)
        self.assertEqual((stage / 'data/state.json').read_bytes(), before)
        self.assertEqual((self.server / 'data/state.json').read_bytes(), before + b'later-change\n')

    def test_19_interrupted_move_resumes_the_same_verified_backup(self):
        self.baseline()
        self.create_deployment()
        before = (self.server / 'data/state.json').read_bytes()
        result = self.run_shell('''lc_validate_owner
mv() {
  command mv "$@" || return
  if [ "$1" = "$SERVER_ROOT/data" ]; then return 88; fi
}
lc_backup_and_clear_data backup''')
        self.assertNotEqual(result.returncode, 0)
        self.assertFalse((self.server / 'data').exists())
        stage = next(path for path in self.backups.iterdir() if path.is_dir())
        self.assertEqual((stage / 'check-tree/data/state.json').read_bytes(), before)
        self.run_shell('lc_validate_owner\nlc_backup_and_clear_data backup', check=True)
        self.assertEqual(len(list(self.backups.iterdir())), 1)
        self.assertEqual((stage / 'data/state.json').read_bytes(), before)
        self.assertFalse((stage / 'check-tree/data').exists())

    def test_20_mac_full_deployment_exit_then_undeployment_retains_data(self):
        if sys.platform != 'darwin':
            self.skipTest('MacOS lifecycle integration requires MacOS')
        location = ROOT / '测试/部署/【测试】部署双模式.py/【测试】部署双模式.py'
        spec = importlib.util.spec_from_file_location('academic_mode_fixture', location)
        module = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(module)
        mode = module.ModeTests('test_03_local_health_then_url_and_interrupt_cleanup')
        mode.setUp()
        self.addCleanup(mode.tearDown)
        config_before = (mode.root / '.runtime/config.env').read_bytes()
        mode.start('private', NO_COLOR='1')
        mode.read_until(f'https://127.0.0.1:{mode.port}/admin/')
        self.assertIn('本机后端健康｜本次 PID ', mode.output)
        self.assertIn(f'https://127.0.0.1:{mode.port}/client/', mode.output)
        (mode.root / 'data/state.json').write_text('{"fixture":"session-business"}\n')
        mode.process.send_signal(signal.SIGTERM)
        mode.read_until()
        mode.assert_children_stopped()
        self.assertFalse((mode.root / '.deployment-state/operation-lock').exists())
        self.assertTrue((mode.root / '.deployment-state/posix/after.tsv').is_file())
        mode_helper = self.work / 'mode-extracted-lifecycle.sh'
        mode_helper.write_text(embedded_lifecycle(platform_entry(mode.deploy_root, 'MacOS', undeploy=True)), encoding='utf-8')
        code, output = self.run_terminal('lc_undeploy_main', answers='\n保留\n\n', changes={
            **self.selector(['apply']),
            'SERVER_ROOT': str(mode.root.resolve()), 'DEPLOY_ROOT': str(mode.deploy_root.resolve()),
            'LIFECYCLE_HELPER': str(mode_helper), 'HOME': mode.env['HOME'], 'XDG_CACHE_HOME': mode.env['XDG_CACHE_HOME']})
        self.assertEqual(code, 0, output)
        self.assertEqual((mode.root / '.runtime/config.env').read_bytes(), config_before)
        self.assertFalse((mode.root / '.runtime/bin/server').exists())
        self.assertEqual((mode.root / 'data/state.json').read_text(), '{"fixture":"session-business"}\n')
        self.assertFalse((mode.root.parent / '反部署备份').exists())
        self.assertFalse((mode.root / '.deployment-state/operation-lock').exists())

    def test_21_finalize_seals_current_log_and_child_logs(self):
        self.baseline()
        self.run_shell('''lc_begin
printf 'before-run\\n' > "$LOG_FILE"
lc_checkpoint
printf 'after-run\\n' >> "$LOG_FILE"
printf 'server-output\\n' > "$LOG_FILE.server.log"
printf 'tunnel-output\\n' > "$LOG_FILE.tunnel.log"
printf 'jobsim-output\\n' > "$LOG_FILE.jobsim.log"
lc_finalize''', check=True)
        self.run_shell('lc_begin\nlc_release_lock', check=True)
        self.run_shell('lc_validate_owner\nlc_restore_resources', check=True)

    def test_25_finalize_scans_only_owned_runtime_paths_and_keeps_external_changes(self):
        for shell in ('sh', 'bash', 'zsh'):
            if not shutil.which(shell):
                continue
            with self.subTest(shell=shell):
                server = self.work / ('selective-' + shell)
                server.mkdir()
                initial = self.work / ('initial-' + shell + '.tsv')
                changes = {'SERVER_ROOT': str(server),
                           'LOG_FILE': str(server / '.runtime/logs/current.log'),
                           'FIXTURE_INITIAL': str(initial)}
                self.run_shell('''mkdir -p "$SERVER_ROOT/.runtime/logs" "$SERVER_ROOT/.tools/shared"
printf 'original-sdk\\n' > "$SERVER_ROOT/.tools/shared/sdk"
printf 'original-config\\n' > "$SERVER_ROOT/.runtime/config.env"
lc_begin
printf 'before-run\\n' > "$LOG_FILE"
lc_checkpoint
cp "$LC_STATE/after.tsv" "$FIXTURE_INITIAL"
printf 'external-sdk\\n' > "$SERVER_ROOT/.tools/shared/sdk"
printf 'external-config\\n' > "$SERVER_ROOT/.runtime/config.env"
printf 'unowned-new-file\\n' > "$SERVER_ROOT/.runtime/unowned"
printf 'after-run\\n' >> "$LOG_FILE"
printf 'server-output\\n' > "$LOG_FILE.server.log"
printf 'tunnel-output\\n' > "$LOG_FILE.tunnel.log"
quick_config="$SERVER_ROOT/.runtime/logs/quick-config.fixture"
printf '{}\\n' > "$quick_config"
QR_OUTPUT="$SERVER_ROOT/.runtime/access-qr.fixture"
mkdir -p "$QR_OUTPUT/nested"
printf 'qr-output\\n' > "$QR_OUTPUT/nested/code.svg"
find() {
  case "$1" in
    "$LOG_FILE"|"$LOG_FILE.server.log"|"$LOG_FILE.tunnel.log"|"$quick_config"|"$QR_OUTPUT") command find "$@";;
    *) printf 'unexpected-unowned-scan:%s\\n' "$1" >&2; return 71;;
  esac
}
lc_hash() {
  case "$1" in
    "$LOG_FILE"|"$LOG_FILE.server.log"|"$LOG_FILE.tunnel.log"|"$quick_config"|"$QR_OUTPUT"/*)
      if command -v sha256sum >/dev/null 2>&1; then command sha256sum "$1" | awk '{print $1}'
      else command shasum -a 256 "$1" | awk '{print $1}'; fi;;
    *) printf 'unexpected-unowned-hash:%s\\n' "$1" >&2; return 72;;
  esac
}
lc_finalize''', shell=shell, changes=changes, check=True)
                state = server / '.deployment-state/posix'
                before = {row.split('\t', 3)[3]: row for row in initial.read_text().splitlines()}
                after = {row.split('\t', 3)[3]: row for row in (state / 'after.tsv').read_text().splitlines()}
                selected = {row.split('\t', 3)[3] for row in (state / 'finalize.tsv').read_text().splitlines()}
                self.assertEqual(selected, {
                    '.runtime/logs/current.log', '.runtime/logs/current.log.server.log',
                    '.runtime/logs/current.log.tunnel.log', '.runtime/logs/quick-config.fixture',
                    '.runtime/access-qr.fixture', '.runtime/access-qr.fixture/nested',
                    '.runtime/access-qr.fixture/nested/code.svg'})
                for path, row in before.items():
                    if path not in selected:
                        self.assertEqual(after[path], row, path)
                self.assertNotIn('.runtime/unowned', after)
                self.assertNotEqual(after['.runtime/logs/current.log'], before['.runtime/logs/current.log'])
                self.assertFalse((server / '.deployment-state/operation-lock').exists())
                result = self.run_shell('lc_validate_owner\nlc_restore_resources',
                                        shell=shell, changes=changes)
                self.assertNotEqual(result.returncode, 0)
                self.assertEqual((server / '.tools/shared/sdk').read_text(), 'external-sdk\n')
                self.assertEqual((server / '.runtime/config.env').read_text(), 'external-config\n')
                self.assertEqual((server / '.runtime/unowned').read_text(), 'unowned-new-file\n')

    def test_26_finalize_rejects_unsafe_paths_and_symlink_ancestors_without_resealing(self):
        self.baseline()
        self.create_deployment()
        after = self.server / '.deployment-state/posix/after.tsv'
        before = after.read_bytes()
        outside = self.work / 'outside-runtime'
        outside.mkdir()
        marker = outside / 'owned.log'
        marker.write_text('outside-unchanged\n')
        (self.server / '.runtime/linked').symlink_to(outside, target_is_directory=True)
        cases = (
            {'LOG_FILE': str(marker)},
            {'quick_config': str(self.server / '.tools/shared/other-project')},
            {'QR_OUTPUT': str(self.server / '.runtime/../data')},
            {'LOG_FILE': str(self.server / '.runtime/linked/owned.log')},
            {'quick_config': str(self.server / '.runtime/linked/owned.log')},
            {'QR_OUTPUT': str(self.server / '.runtime/linked/missing-directory')},
        )
        for changes in cases:
            with self.subTest(changes=changes):
                result = self.run_shell('lc_context\nlc_finalize_resources', changes=changes)
                self.assertNotEqual(result.returncode, 0, result.stdout + result.stderr)
                self.assertEqual(after.read_bytes(), before)
                self.assertEqual(marker.read_text(), 'outside-unchanged\n')

    def test_23_real_platform_undeployment_entries_read_existing_state_without_helper(self):
        for platform in PLATFORMS:
            with self.subTest(platform=platform):
                project = self.work / platform / '迁移 中文 空格 工程'
                server = project / '代码/项目代码/后端/后端代码'
                state = server / '.deployment-state/posix'
                state.mkdir(parents=True)
                (server / 'go.mod').write_text('module fixture\ngo 1.27\n')
                (server / 'data').mkdir()
                (server / 'data/state.json').write_text('{"keep":"legacy-business"}\n')
                (state.parent / 'owner').write_text('posix\n')
                (state / 'platform').write_text(platform + '\n')
                (state / 'before.tsv').write_text('')
                (state / 'after.tsv').write_text('')
                deploy = project / '部署'
                shutil.copytree(DEPLOY / platform, deploy / platform)
                self.assertFalse((deploy / '公共组件/部署生命周期.sh').exists())
                tools = project / '假平台命令'
                tools.mkdir()
                system = 'Darwin' if platform == 'MacOS' else 'FreeBSD' if platform == 'FreeBSD' else 'Linux'
                distro = {'Ubuntu': 'ubuntu', 'Debian': 'debian', 'RockyLinux': 'rocky',
                          'AlibabaCloudLinux': 'alinux', 'Alpine': 'alpine'}.get(platform, '')
                (tools / 'uname').write_text('#!/bin/sh\nif [ "$1" = -s ]; then printf "%s\\n" "$FIXTURE_SYSTEM"; else exec /usr/bin/uname "$@"; fi\n')
                (tools / 'sed').write_text('#!/bin/sh\nif [ "$#" = 3 ] && [ "$1" = -n ] && [ "$3" = /etc/os-release ]; then printf "%s\\n" "$FIXTURE_DISTRO"; else exec /usr/bin/sed "$@"; fi\n')
                for command in tools.iterdir():
                    command.chmod(0o755)
                env = {**self.env, 'PATH': str(tools) + os.pathsep + self.env['PATH'],
                       'FIXTURE_SYSTEM': system, 'FIXTURE_DISTRO': distro}
                shell = 'zsh' if platform == 'MacOS' else 'sh' if platform in ('Alpine', 'FreeBSD') else 'bash'
                entry = platform_entry(deploy, platform, undeploy=True)
                before = {str(p.relative_to(project)): p.read_bytes() for p in project.rglob('*') if p.is_file()}
                for argument in ('--check', '--plan'):
                    result = subprocess.run([shell, str(entry), argument], cwd='/', env=env,
                                            input='', text=True, capture_output=True, timeout=15)
                    self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
                    self.assertIn('检查通过', result.stdout + result.stderr)
                result = subprocess.run([shell, str(entry)], cwd='/', env=env,
                                        input='', text=True, capture_output=True, timeout=15)
                self.assertNotEqual(result.returncode, 0, result.stdout + result.stderr)
                self.assertIn('请在交互终端运行', result.stdout + result.stderr)
                self.assertEqual(before, {str(p.relative_to(project)): p.read_bytes()
                                          for p in project.rglob('*') if p.is_file()})

    def test_24_existing_posix_manifests_resume_and_restore_without_schema_changes(self):
        self.baseline()
        state = self.server / '.deployment-state/posix'
        originals = state / 'originals'
        originals.mkdir(parents=True)

        def manifest():
            rows = []
            for name in ('.runtime', '.tools'):
                root = self.server / name
                for path in (root, *root.rglob('*')):
                    mode = format(path.stat().st_mode & 0o7777, 'o')
                    kind = 'D' if path.is_dir() else 'F'
                    digest = '-' if kind == 'D' else hashlib.sha256(path.read_bytes()).hexdigest()
                    rows.append(f'{kind}\t{digest}\t{mode}\t{path.relative_to(self.server)}\n')
            return ''.join(sorted(rows))

        before = manifest()
        for name in ('.runtime', '.tools'):
            shutil.copytree(self.server / name, originals / name, copy_function=shutil.copy2)
        (state.parent / 'owner').write_text('posix\n')
        (state / 'platform').write_text('MacOS\n')
        (state / 'before.tsv').write_text(before)
        (self.server / '.runtime/bin/server').write_text('prior-deployed-program\n')
        after = manifest()
        (state / 'after.tsv').write_text(after)
        (state / 'status').write_text('ready\n')
        deploy_helper = self.work / 'deployment-extracted-lifecycle.sh'
        deploy_helper.write_text(embedded_lifecycle(platform_entry(self.deploy, 'MacOS')), encoding='utf-8')
        self.run_shell('lc_begin\nlc_checkpoint\nlc_finalize',
                       changes={'LIFECYCLE_HELPER': str(deploy_helper)}, check=True)
        self.assertEqual((state / 'before.tsv').read_text(), before)
        self.assertEqual((state / 'after.tsv').read_text(), after)
        self.run_shell('lc_validate_owner\nlc_restore_resources', check=True)
        self.assertEqual((self.server / '.runtime/bin/server').read_text(), 'original-program\n')
        self.assertEqual((self.server / '.tools/shared/other-project').read_text(), 'shared-sdk\n')
        self.assertTrue((self.server / 'data/state.json').is_file())
        self.assertFalse((self.server / '.runtime/logs/deploy-fixture.log').exists())
        self.assertFalse((self.server / '.runtime/logs/deploy-fixture.log.server.log').exists())
        self.assertFalse((self.server / '.runtime/logs/deploy-fixture.log.tunnel.log').exists())

    def test_27_redeploy_ignores_finder_metadata_without_resealing_old_manifests(self):
        """Finder新增、改写及移除元数据不应阻止重新部署或覆盖恢复依据。"""
        self.baseline()
        changed = self.server / '.tools/.DS_Store'
        removed = self.server / '.runtime/.DS_Store'
        changed.write_bytes(b'previous-finder-layout')
        removed.write_bytes(b'previous-runtime-layout')
        self.create_deployment()
        state = self.server / '.deployment-state/posix'
        manifests = {name: (state / name).read_bytes() for name in ('before.tsv', 'after.tsv')}
        changed.write_bytes(b'new-finder-layout')
        removed.unlink()
        for name in ('.tools/shared/.DS_Store', '.runtime/logs/.DS_Store'):
            (self.server / name).write_bytes(b'finder-created-after-deployment')
        contents = {str(path.relative_to(self.server)): path.read_bytes()
                    for name in ('.runtime', '.tools', 'data')
                    for path in (self.server / name).rglob('*') if path.is_file()}
        for shell in ('sh', 'bash', 'zsh'):
            if not shutil.which(shell):
                continue
            with self.subTest(shell=shell):
                self.run_shell('trap \'lc_release_lock\' EXIT\nlc_begin\nlc_release_lock',
                               shell=shell, check=True)
                self.assertEqual({name: (state / name).read_bytes() for name in manifests}, manifests)
                self.assertEqual({str(path.relative_to(self.server)): path.read_bytes()
                                  for name in ('.runtime', '.tools', 'data')
                                  for path in (self.server / name).rglob('*') if path.is_file()}, contents)
                self.assertFalse((state.parent / 'operation-lock').exists())

    def test_28_redeploy_still_rejects_real_changes_and_unsafe_metadata_names(self):
        """配置、SDK、未知程序和伪元数据仍拒绝，不把外部资源重新认领。"""
        self.baseline()
        self.create_deployment()
        state = self.server / '.deployment-state/posix'
        manifests = {name: (state / name).read_bytes() for name in ('before.tsv', 'after.tsv')}
        outside = self.work / 'outside-finder-target'
        outside.write_bytes(b'outside-original')
        cases = (
            ('sdk', '.tools/shared/other-project', 'file'),
            ('config', '.runtime/config.env', 'file'),
            ('program', '.runtime/bin/unknown-program', 'file'),
            ('unknown', '.runtime/unowned', 'file'),
            ('similar-name', '.tools/shared/.DS_Store.backup', 'file'),
            ('directory', '.tools/shared/.DS_Store', 'directory'),
            ('symlink', '.tools/shared/.DS_Store', 'symlink'),
        )
        for shell in ('sh', 'bash', 'zsh'):
            if not shutil.which(shell):
                continue
            for case, name, kind in cases:
                with self.subTest(shell=shell, case=case):
                    target = self.server / name
                    original = target.read_bytes() if target.is_file() else None
                    if kind == 'directory':
                        target.mkdir()
                    elif kind == 'symlink':
                        target.symlink_to(outside)
                    else:
                        target.write_bytes(b'new-or-externally-modified-content')
                    try:
                        result = self.run_shell('''if lc_begin; then
  lc_release_lock
else
  fixture_code=$?
  lc_release_lock
  exit "$fixture_code"
fi''', shell=shell)
                        self.assertNotEqual(result.returncode, 0, result.stdout + result.stderr)
                        if kind != 'symlink':
                            self.assertIn('部署前检查未通过', result.stdout + result.stderr)
                            self.assertNotIn('反部署未完成', result.stdout + result.stderr)
                        self.assertEqual({name: (state / name).read_bytes() for name in manifests}, manifests)
                        if kind == 'directory':
                            self.assertTrue(target.is_dir())
                        elif kind == 'symlink':
                            self.assertTrue(target.is_symlink())
                            self.assertEqual(target.readlink(), outside)
                        else:
                            self.assertEqual(target.read_bytes(), b'new-or-externally-modified-content')
                        self.assertEqual(outside.read_bytes(), b'outside-original')
                        self.assertFalse((state.parent / 'operation-lock').exists())
                    finally:
                        if original is not None:
                            target.write_bytes(original)
                        elif kind == 'directory':
                            target.rmdir()
                        else:
                            target.unlink()

    def test_29_redeploy_comparison_handles_empty_and_metadata_only_manifests(self):
        """空清单不吞掉下一份清单，非普通文件及非四列记录不能按元数据跳过。"""
        expected = self.work / 'expected.tsv'
        actual = self.work / 'actual.tsv'
        metadata = 'F\t' + 'a' * 64 + '\t644\t.tools/.DS_Store\n'
        program = 'F\t' + 'b' * 64 + '\t600\t.runtime/bin/server\n'
        directory = 'D\t-\t755\t.tools/.DS_Store\n'
        cases = (
            ('', '', True),
            ('', metadata, True),
            (metadata, '', True),
            (metadata, metadata.replace('a' * 64, 'c' * 64), True),
            ('', program, False),
            (program, '', False),
            (metadata, program, False),
            (program, metadata, False),
            ('', directory, False),
            ('', metadata.rstrip('\n') + '\textra\n', False),
        )
        for shell in ('sh', 'bash', 'zsh'):
            if not shutil.which(shell):
                continue
            for index, (before, after, matches) in enumerate(cases):
                with self.subTest(shell=shell, case=index):
                    expected.write_text(before, encoding='utf-8')
                    actual.write_text(after, encoding='utf-8')
                    result = self.run_shell('lc_redeploy_matches "$FIXTURE_EXPECTED" "$FIXTURE_ACTUAL"',
                                            shell=shell, changes={'FIXTURE_EXPECTED': str(expected),
                                                                  'FIXTURE_ACTUAL': str(actual)})
                    self.assertEqual(result.returncode == 0, matches, result.stdout + result.stderr)
                    self.assertEqual(expected.read_text(encoding='utf-8'), before)
                    self.assertEqual(actual.read_text(encoding='utf-8'), after)

    def test_30_redeploy_preserves_regenerated_programs_and_go_cache_before_accepting(self):
        """已知生成物变动先留校验副本，原点与上一轮封口都不能被改写。"""
        self.baseline()
        cache = self.server / '.tools/gobuildcache'
        (cache / 'ab').mkdir(parents=True)
        changed = cache / 'ab' / ('ab' + '1' * 62 + '-a')
        removed = cache / 'ab' / ('ab' + '2' * 62 + '-d')
        changed.write_bytes(b'old-cache-index')
        removed.write_bytes(b'old-cache-data')
        (cache / 'README').write_bytes(b'old-cache-description')
        (cache / 'trim.txt').write_bytes(b'old-trim-time')
        (self.server / '.runtime/bin/deployqr').write_bytes(b'previous-registered-qr')
        self.create_deployment()
        state = self.server / '.deployment-state/posix'
        manifests = {name: ((state / name).read_bytes(), (state / name).stat().st_mtime_ns)
                     for name in ('before.tsv', 'after.tsv')}
        originals = {str(path.relative_to(state / 'originals')): path.read_bytes()
                     for path in (state / 'originals').rglob('*') if path.is_file()}
        changed.write_bytes(b'new-cache-index')
        changed.chmod(0o600)
        removed.unlink()
        (cache / 'README').write_bytes(b'current-cache-description')
        (cache / 'trim.txt').write_bytes(b'current-trim-time')
        (cache / 'cd').mkdir()
        (cache / 'cd' / ('cd' + '3' * 62 + '-d')).write_bytes(b'new-cache-data')
        (self.server / '.runtime/bin/server').write_bytes(b'rebuilt-server')
        (self.server / '.runtime/bin/deployqr').write_bytes(b'rebuilt-qr')
        (cache / '.DS_Store').write_bytes(b'finder-layout')
        contents = {str(path.relative_to(self.server)): path.read_bytes()
                    for name in ('.runtime', '.tools', 'data')
                    for path in (self.server / name).rglob('*') if path.is_file()}
        for shell in ('sh', 'bash', 'zsh'):
            if not shutil.which(shell):
                continue
            with self.subTest(shell=shell):
                previous = set((state / 'redeploy-backups').glob('redeploy.*'))
                self.run_shell("trap 'lc_release_lock' EXIT\nlc_begin\nlc_release_lock",
                               shell=shell, check=True)
                created = set((state / 'redeploy-backups').glob('redeploy.*')) - previous
                self.assertEqual(len(created), 1)
                backup = created.pop()
                self.assertEqual(backup.stat().st_mode & 0o777, 0o700)
                self.assertTrue((backup / 'verified').is_file())
                self.assertEqual((backup / 'previous-after.tsv').read_bytes(), manifests['after.tsv'][0])
                current = {row.split('\t', 3)[3]: row.split('\t', 3)
                           for row in (backup / 'current.tsv').read_text().splitlines()}
                changes = {row.split('\t', 3)[3]: row.split('\t', 3)
                           for row in (backup / 'changes.tsv').read_text().splitlines()}
                missing = {row.split('\t', 3)[3]
                           for row in (backup / 'missing.tsv').read_text().splitlines()}
                self.assertIn(str(removed.relative_to(self.server)), missing)
                self.assertIn('.runtime/bin/server', changes)
                self.assertIn('.runtime/bin/deployqr', changes)
                self.assertIn('.tools/gobuildcache/cd', changes)
                for name, row in changes.items():
                    self.assertEqual(row, current[name])
                    if row[0] == 'F':
                        snapshot = backup / 'files' / name
                        self.assertTrue(snapshot.is_file(), name)
                        self.assertEqual(snapshot.read_bytes(), contents[name], name)
                        self.assertEqual(hashlib.sha256(snapshot.read_bytes()).hexdigest(), row[1], name)
                        self.assertEqual(format(snapshot.stat().st_mode & 0o7777, 'o'), row[2], name)
                self.assertEqual({name: ((state / name).read_bytes(), (state / name).stat().st_mtime_ns)
                                  for name in manifests}, manifests)
                self.assertEqual({str(path.relative_to(state / 'originals')): path.read_bytes()
                                  for path in (state / 'originals').rglob('*') if path.is_file()}, originals)
                self.assertEqual({str(path.relative_to(self.server)): path.read_bytes()
                                  for name in ('.runtime', '.tools', 'data')
                                  for path in (self.server / name).rglob('*') if path.is_file()}, contents)
                self.assertFalse((state.parent / 'operation-lock').exists())

    def test_redeploy_accepts_private_config_edits_without_reclaiming_them_on_undo(self):
        self.baseline()
        config = self.server / '.runtime/config.env'
        config.chmod(0o600)
        self.create_deployment()
        state = self.server / '.deployment-state/posix'
        old_after = (state / 'after.tsv').read_bytes()
        old_before = (state / 'before.tsv').read_bytes()
        original = state / 'originals/.runtime/config.env'
        original_bytes = original.read_bytes()
        edited = b'DATABASE_URL=postgres://127.0.0.1/fixture\nADMIN_PASSWORD=fixture-deployed\n'
        config.write_bytes(edited)
        for shell in ('sh', 'bash', 'zsh'):
            if shutil.which(shell):
                with self.subTest(shell=shell):
                    self.run_shell("trap 'lc_release_lock' EXIT\nlc_begin\nlc_release_lock", shell=shell, check=True)
        archive = Path((state / 'operator-config').read_text().strip())
        copy = archive / 'files/.runtime/config.env'
        self.assertEqual(copy.read_bytes(), edited)
        self.assertEqual(copy.stat().st_mode & 0o777, 0o600)
        self.assertEqual(archive.stat().st_mode & 0o777, 0o700)
        self.assertTrue((archive / 'verified').is_file())
        self.assertEqual((state / 'after.tsv').read_bytes(), old_after)
        self.assertEqual((state / 'before.tsv').read_bytes(), old_before)
        self.assertEqual(original.read_bytes(), original_bytes)
        self.run_shell('lc_begin\nlc_checkpoint\nlc_finalize', check=True)
        result = self.run_shell('lc_validate_owner\nlc_restore_resources')
        self.assertNotEqual(result.returncode, 0)
        self.assertIn('保留操作人修改的部署配置', result.stdout + result.stderr)
        self.assertEqual(config.read_bytes(), edited)
        self.assertEqual(original.read_bytes(), original_bytes)
        self.assertEqual((self.server / '.runtime/bin/server').read_text(), 'original-program\n')

    def test_redeploy_rejects_invalid_content_in_private_config(self):
        self.baseline()
        config = self.server / '.runtime/config.env'
        config.chmod(0o600)
        self.create_deployment()
        state = self.server / '.deployment-state/posix'
        after = (state / 'after.tsv').read_bytes()
        config.write_text('unexpected operator text\n')
        result = self.run_shell("trap 'lc_release_lock' EXIT\nlc_begin")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn('部署配置的归属或格式异常', result.stdout + result.stderr)
        self.assertFalse((state / 'operator-config').exists())
        self.assertEqual((state / 'after.tsv').read_bytes(), after)

    def test_31_redeploy_rejects_fake_cache_paths_and_generated_file_types(self):
        """缓存名单只接受指定结构和类型，不能凭目录前缀绕过资源保护。"""
        self.baseline()
        cache = self.server / '.tools/gobuildcache'
        (cache / 'ab').mkdir(parents=True)
        self.create_deployment()
        state = self.server / '.deployment-state/posix'
        manifests = {name: (state / name).read_bytes() for name in ('before.tsv', 'after.tsv')}
        (self.server / '.runtime/bin/server').write_bytes(b'valid-regenerated-output')
        outside = self.work / 'outside-generated-target'
        outside.write_bytes(b'outside-original')
        cases = (
            ('.runtime/bin/deployqr', 'file'),
            ('.tools/gobuildcache/unknown', 'file'),
            ('.tools/gobuildcache/ab/not-a-go-key-a', 'file'),
            ('.tools/gobuildcache/ab/' + 'cd' + '0' * 62 + '-a', 'file'),
            ('.tools/gobuildcache/ab/' + 'ab' + '0' * 62 + '-x', 'file'),
            ('.tools/gobuildcache/zz', 'directory'),
            ('.tools/gobuildcache/ab/nested', 'directory'),
            ('.tools/gobuildcache/ab/' + 'ab' + '4' * 62 + '-d', 'directory'),
            ('.tools/gobuildcache/ab/' + 'ab' + '5' * 62 + '-a', 'symlink'),
            ('.runtime/bin/server', 'directory'),
            ('.runtime/bin/server', 'symlink'),
        )
        for shell in ('sh', 'bash', 'zsh'):
            if not shutil.which(shell):
                continue
            for name, kind in cases:
                with self.subTest(shell=shell, name=name, kind=kind):
                    target = self.server / name
                    original = target.read_bytes() if target.is_file() else None
                    original_mode = target.stat().st_mode & 0o7777 if original is not None else None
                    if original is not None:
                        target.unlink()
                    if kind == 'directory':
                        target.mkdir()
                    elif kind == 'symlink':
                        target.symlink_to(outside)
                    else:
                        target.write_bytes(b'not-trusted-generated-content')
                    try:
                        result = self.run_shell('''if lc_begin; then
  lc_release_lock
else
  fixture_code=$?
  lc_release_lock
  exit "$fixture_code"
fi''', shell=shell)
                        self.assertNotEqual(result.returncode, 0, result.stdout + result.stderr)
                        self.assertFalse(list((state / 'redeploy-backups').glob('redeploy.*')))
                        self.assertEqual({name: (state / name).read_bytes() for name in manifests}, manifests)
                        self.assertEqual(outside.read_bytes(), b'outside-original')
                        if kind == 'directory':
                            self.assertTrue(target.is_dir())
                        elif kind == 'symlink':
                            self.assertTrue(target.is_symlink())
                        else:
                            self.assertEqual(target.read_bytes(), b'not-trusted-generated-content')
                        self.assertFalse((state.parent / 'operation-lock').exists())
                    finally:
                        if kind == 'directory':
                            target.rmdir()
                        else:
                            target.unlink()
                        if original is not None:
                            target.write_bytes(original)
                            target.chmod(original_mode)

    def test_32_redeploy_backup_failure_keeps_source_and_old_manifests(self):
        """副本写入失败或副本摘要不符时，生成物也不能未经保留就继续部署。"""
        self.baseline()
        self.create_deployment()
        state = self.server / '.deployment-state/posix'
        manifests = {name: (state / name).read_bytes() for name in ('before.tsv', 'after.tsv')}
        server = self.server / '.runtime/bin/server'
        server.write_bytes(b'rebuilt-but-not-yet-preserved')
        bodies = (
            '''cp() {
  case "$*" in *redeploy-backups*) return 74;; esac
  command cp "$@"
}''',
            '''cp() {
  command cp "$@" || return
  case "$*" in
    *redeploy-backups*/files/*)
      for fixture_destination do :; done
      printf 'corrupt-copy\\n' > "$fixture_destination";;
  esac
}''',
        )
        for shell in ('sh', 'bash', 'zsh'):
            if not shutil.which(shell):
                continue
            for index, body in enumerate(bodies):
                with self.subTest(shell=shell, failure=index):
                    result = self.run_shell(body + '''
if lc_begin; then
  lc_release_lock
else
  fixture_code=$?
  lc_release_lock
  exit "$fixture_code"
fi''', shell=shell)
                    self.assertNotEqual(result.returncode, 0, result.stdout + result.stderr)
                    self.assertEqual(server.read_bytes(), b'rebuilt-but-not-yet-preserved')
                    self.assertEqual({name: (state / name).read_bytes() for name in manifests}, manifests)
                    self.assertFalse(list((state / 'redeploy-backups').glob('redeploy.*/verified')))
                    self.assertFalse((state.parent / 'operation-lock').exists())

    def test_35_redeploy_keeps_cache_directory_modes_strict(self):
        """合法缓存目录的权限后改仍是外部变化，不随缓存文件一起放行。"""
        self.baseline()
        cache = self.server / '.tools/gobuildcache'
        bucket = cache / 'ab'
        bucket.mkdir(parents=True)
        self.create_deployment()
        state = self.server / '.deployment-state/posix'
        after = (state / 'after.tsv').read_bytes()
        (self.server / '.runtime/bin/server').write_bytes(b'known-generated-difference')
        for target in (cache, bucket):
            mode = target.stat().st_mode & 0o7777
            target.chmod(0o700 if mode != 0o700 else 0o750)
            try:
                result = self.run_shell("trap 'lc_release_lock' EXIT\nlc_begin")
                self.assertNotEqual(result.returncode, 0, result.stdout + result.stderr)
                self.assertEqual((state / 'after.tsv').read_bytes(), after)
                self.assertFalse(list((state / 'redeploy-backups').glob('redeploy.*')))
                self.assertFalse((state.parent / 'operation-lock').exists())
            finally:
                target.chmod(mode)

    def test_36_checkpoint_does_not_adopt_unknown_cache_objects(self):
        """运行中混入未知缓存文件时不能在新封口中把它认作本次生成物。"""
        self.baseline()
        (self.server / '.tools/gobuildcache/ab').mkdir(parents=True)
        self.create_deployment()
        state = self.server / '.deployment-state/posix'
        after = (state / 'after.tsv').read_bytes()
        unknown = self.server / '.tools/gobuildcache/ab/not-a-generated-object'
        unknown.write_bytes(b'external-content')
        result = self.run_shell("lc_context\nlc_acquire_lock\ntrap 'lc_release_lock' EXIT\nlc_checkpoint")
        self.assertNotEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertEqual((state / 'after.tsv').read_bytes(), after)
        self.assertEqual(unknown.read_bytes(), b'external-content')
        self.assertFalse((state.parent / 'operation-lock').exists())

    def test_37_first_deployment_rejects_unknown_cache_before_claiming_ownership(self):
        """初次原点也排除非标准缓存，拒绝后修正夹具仍可正常登记与封口。"""
        for shell in ('sh', 'bash', 'zsh'):
            if not shutil.which(shell):
                continue
            with self.subTest(shell=shell):
                server = self.work / ('new-cache-' + shell)
                for directory in ('.runtime/bin', '.tools/gobuildcache/ab', 'data'):
                    (server / directory).mkdir(parents=True)
                for name, content in {
                    '.runtime/bin/server': b'original-program',
                    '.runtime/config.env': b'original-config',
                    '.tools/gobuildcache/ab/' + 'ab' + '7' * 62 + '-a': b'known-cache-index',
                    '.tools/gobuildcache/custom-note': b'unrelated-user-note',
                    'data/state.json': b'{"fixture":"preserve-initial-data"}',
                }.items():
                    (server / name).write_bytes(content)
                changes = {'SERVER_ROOT': str(server),
                           'LOG_FILE': str(server / '.runtime/logs/new.log')}
                original = {str(path.relative_to(server)): (path.read_bytes(), path.stat().st_mode & 0o7777)
                            for name in ('.runtime', '.tools', 'data')
                            for path in (server / name).rglob('*') if path.is_file()}
                result = self.run_shell('''if lc_begin; then
  lc_release_lock
  exit 90
else
  fixture_code=$?
  lc_finalize
  exit "$fixture_code"
fi''', shell=shell, changes=changes)
                self.assertNotEqual(result.returncode, 0, result.stdout + result.stderr)
                self.assertNotEqual(result.returncode, 90, result.stdout + result.stderr)
                state = server / '.deployment-state/posix'
                for path in (state.parent / 'owner', state / 'before.tsv', state / 'after.tsv'):
                    self.assertFalse(path.exists(), path)
                self.assertFalse((state.parent / 'operation-lock').exists())
                self.assertEqual({str(path.relative_to(server)): (path.read_bytes(), path.stat().st_mode & 0o7777)
                                  for name in ('.runtime', '.tools', 'data')
                                  for path in (server / name).rglob('*') if path.is_file()}, original)
                (server / '.tools/gobuildcache/custom-note').unlink()
                self.run_shell('lc_begin\nlc_checkpoint\nlc_finalize',
                               shell=shell, changes=changes, check=True)
                self.assertTrue((state.parent / 'owner').is_file())
                self.assertTrue((state / 'before.tsv').is_file())
                self.assertTrue((state / 'after.tsv').is_file())
                self.assertEqual((server / 'data/state.json').read_bytes(), original['data/state.json'][0])
                self.assertFalse((state.parent / 'operation-lock').exists())

    def test_38_redeploy_archives_added_and_missing_empty_go_module_locks(self):
        """旧 Go 模块缓存的空锁及其新增或缺失父目录可通过复核。"""
        self.baseline()
        download = self.server / '.tools/gomodcache/cache/download/github.com'
        added = download / 'go-sql-driver/mysql/@v/v1.8.1.lock'
        removed = download / 'retired/example/v2/@v/v2.4.5.lock'
        removed.parent.mkdir(parents=True)
        removed.touch()
        self.create_deployment()
        state = self.server / '.deployment-state/posix'
        manifests = {name: ((state / name).read_bytes(), (state / name).stat().st_mtime_ns)
                     for name in ('before.tsv', 'after.tsv')}
        business = self.server / 'data/state.json'
        original_data = business.read_bytes()
        removed.unlink()
        for folder in removed.parents:
            if folder == download:
                break
            folder.rmdir()
        added.parent.mkdir(parents=True)
        added.touch()
        added.chmod(0o644)
        for shell in ('sh', 'bash', 'zsh'):
            if not shutil.which(shell):
                continue
            with self.subTest(shell=shell):
                previous = set((state / 'redeploy-backups').glob('redeploy.*'))
                self.run_shell("trap 'lc_release_lock' EXIT\nlc_begin\nlc_release_lock",
                               shell=shell, check=True)
                created = set((state / 'redeploy-backups').glob('redeploy.*')) - previous
                self.assertEqual(len(created), 1)
                archive = created.pop()
                self.assertTrue((archive / 'verified').is_file())
                for paths_file, lock in (('changes.tsv', added), ('missing.tsv', removed)):
                    recorded = {row.split('\t', 3)[3] for row in (archive / paths_file).read_text().splitlines()}
                    expected = {str(path.relative_to(self.server)) for path in (lock, *lock.parents)
                                if download in path.parents}
                    self.assertEqual(recorded, expected)
                archived_lock = archive / 'files' / added.relative_to(self.server)
                self.assertEqual(archived_lock.read_bytes(), b'')
                self.assertEqual(archived_lock.stat().st_mode & 0o777, 0o644)
                self.assertEqual(added.read_bytes(), b'')
                self.assertFalse(removed.exists())
                self.assertEqual(business.read_bytes(), original_data)
                self.assertEqual({name: ((state / name).read_bytes(), (state / name).stat().st_mtime_ns)
                                  for name in manifests}, manifests)
                self.assertFalse((state.parent / 'operation-lock').exists())

    def test_39_redeploy_rejects_other_go_module_cache_changes(self):
        """即使有合法空锁，也继续拦截模块内容、无关目录、类型及权限变化。"""
        self.baseline()
        versions = self.server / '.tools/gomodcache/cache/download/github.com/go-sql-driver/mysql/@v'
        versions.mkdir(parents=True)
        lock = versions / 'v1.8.1.lock'
        lock.touch()
        lock.chmod(0o644)
        versions.chmod(0o755)
        self.create_deployment()
        state = self.server / '.deployment-state/posix'
        manifests = {name: (state / name).read_bytes() for name in ('before.tsv', 'after.tsv')}
        outside = self.work / 'outside-module-cache'
        outside.write_bytes(b'')
        additional_lock = versions / 'v1.8.2.lock'
        additional_lock.touch()
        content_file = versions / 'v1.8.2.mod'
        invalid_lock = versions / 'v1.8.lock'
        unrelated_folder = versions.parent / 'unrelated'
        cases = (
            ('module-content', lambda: content_file.write_bytes(b'module original'), content_file.unlink),
            ('invalid-version', invalid_lock.touch, invalid_lock.unlink),
            ('unrelated-directory', unrelated_folder.mkdir, unrelated_folder.rmdir),
            ('nonempty-lock', lambda: lock.write_bytes(b'not a Go lock'), lambda: lock.write_bytes(b'')),
            ('lock-mode', lambda: lock.chmod(0o600), lambda: lock.chmod(0o644)),
            ('directory-mode', lambda: versions.chmod(0o700), lambda: versions.chmod(0o755)),
            ('directory-lock', lambda: (lock.unlink(), lock.mkdir()), lambda: (lock.rmdir(), lock.touch())),
            ('symlink-lock', lambda: (lock.unlink(), lock.symlink_to(outside)),
             lambda: (lock.unlink(), lock.touch())),
        )
        for name, change, restore in cases:
            with self.subTest(change=name):
                change()
                try:
                    result = self.run_shell("trap 'lc_release_lock' EXIT\nlc_begin")
                    self.assertNotEqual(result.returncode, 0, result.stdout + result.stderr)
                    self.assertFalse(list((state / 'redeploy-backups').glob('redeploy.*')))
                    self.assertEqual({file: (state / file).read_bytes() for file in manifests}, manifests)
                    self.assertEqual(outside.read_bytes(), b'')
                    self.assertFalse((state.parent / 'operation-lock').exists())
                finally:
                    restore()
                    lock.chmod(0o644)

    def test_33_finalize_empty_after_manifest_records_current_log(self):
        """空后态仍能封存第一条运行日志，第二输入不能被当成第一输入跳过。"""
        for shell in ('sh', 'bash', 'zsh'):
            if not shutil.which(shell):
                continue
            with self.subTest(shell=shell):
                server = self.work / ('empty-after-' + shell)
                server.mkdir()
                changes = {'SERVER_ROOT': str(server),
                           'LOG_FILE': str(server / '.runtime/logs/new.log')}
                self.run_shell('''lc_begin
lc_checkpoint
mkdir -p "$SERVER_ROOT/.runtime/logs"
printf 'first-log\\n' > "$LOG_FILE"
lc_finalize''', shell=shell, changes=changes, check=True)
                after = server / '.deployment-state/posix/after.tsv'
                rows = [row.split('\t', 3) for row in after.read_text().splitlines()]
                row = next(item for item in rows if item[3] == '.runtime/logs/new.log')
                self.assertEqual(row[0], 'F')
                self.assertEqual(row[1], hashlib.sha256(b'first-log\n').hexdigest())
                self.assertFalse((server / '.deployment-state/operation-lock').exists())

    def test_34_mac_rejected_preflight_does_not_reseal_previous_manifest(self):
        """实际Mac退出钩子只解锁被拒绝的部署，不重写旧后态或收录本轮日志。"""
        if sys.platform != 'darwin' or not shutil.which('zsh'):
            self.skipTest('MacOS failure integration requires MacOS and zsh')
        self.baseline()
        self.create_deployment()
        state = self.server / '.deployment-state/posix'
        manifests = {name: ((state / name).read_bytes(), (state / name).stat().st_mtime_ns)
                     for name in ('before.tsv', 'after.tsv')}
        (self.server / '.runtime/config.env').write_bytes(b'external-config-change')
        rejected_log = self.server / '.runtime/logs/rejected.log'
        rejected_log.write_bytes(b'preexisting-unowned-log')
        prefix = platform_entry(self.deploy, 'MacOS').read_text().rsplit('main "$@"', 1)[0]
        script = self.work / 'rejected-preflight.zsh'
        script.write_text(prefix + '''
SERVER_ROOT="$FIXTURE_SERVER"
DEPLOY_ROOT="$FIXTURE_DEPLOY"
LOG_FILE="$FIXTURE_LOG"
simulate_main() {
  initialize_deployment_lifecycle
  printf 'unexpected-success\\n'
}
simulate_main
''', encoding='utf-8')
        outside = self.work / 'outside-rejected-target'
        outside.write_bytes(b'outside-preserved')
        link = self.server / '.runtime/linked-unowned'
        for failure in ('manifest-difference', 'manifest-symlink'):
            with self.subTest(failure=failure):
                if failure == 'manifest-symlink':
                    link.symlink_to(outside)
                try:
                    result = subprocess.run(['zsh', str(script)], cwd='/', env={**self.env,
                        'FIXTURE_SERVER': str(self.server), 'FIXTURE_DEPLOY': str(self.deploy),
                        'FIXTURE_LOG': str(rejected_log)}, text=True, capture_output=True, timeout=20)
                    self.assertNotEqual(result.returncode, 0, result.stdout + result.stderr)
                    self.assertNotIn('unexpected-success', result.stdout + result.stderr)
                    self.assertEqual({name: ((state / name).read_bytes(), (state / name).stat().st_mtime_ns)
                                      for name in manifests}, manifests)
                    self.assertEqual(rejected_log.read_bytes(), b'preexisting-unowned-log')
                    self.assertEqual((self.server / '.runtime/config.env').read_bytes(), b'external-config-change')
                    self.assertEqual(outside.read_bytes(), b'outside-preserved')
                    self.assertFalse((state.parent / 'operation-lock').exists())
                    self.assertFalse((state.parent / 'restart-lock').exists())
                finally:
                    if link.is_symlink():
                        link.unlink()

    def test_progress_uses_one_line_and_rotates_while_counts_stall(self):
        for shell in ('zsh', 'bash', 'sh'):
            if not shutil.which(shell):
                continue
            with self.subTest(shell=shell):
                code, output = self.run_terminal(r"""
unset NO_COLOR
TERM=xterm
COLUMNS=150
scan() {
    i=0
    while [ "$i" -lt 32 ]; do lc_preflight_item_done; i=$((i+1)); done
    sleep 1.4
    return 17
}
lc_run_stage '部署预检' '测试扫描' scan
""", shell=shell, answers='')
                self.assertEqual(code, 17, output)
                frames = re.findall(r'\r\x1b\[2K部署预检｜测试扫描｜进行中，已用 (\d+)s（已核对 32 项） ([|/\\-])(?=\r)', output)
                self.assertEqual(set(ch for _, ch in frames), set('|/-\\'), output)
                self.assertGreaterEqual(int(frames[-1][0]), 1, output)
                self.assertIn('\r\x1b[2K部署预检｜测试扫描｜失败（退出码 17）', output)
                self.assertFalse(any('进行中' in part and '\n' in part for part in output.split('\r')), output)

    def test_40_mac_reset_choice_shows_timed_preflight_before_menu(self):
        """按 e 后可见真实资源复核进度，完成才打开归零菜单。"""
        if sys.platform != 'darwin' or not shutil.which('zsh'):
            self.skipTest('MacOS deployment progress integration requires MacOS and zsh')
        self.baseline()
        for index in range(48):
            (self.server / '.tools/shared' / f'fixture-{index:02d}').write_text('既有资源\n')
        reset_program = self.server / '.runtime/bin/server'
        reset_program.write_text('''#!/bin/sh
# 交互式归零当前部署的业务数据库 [fzf menu]
# 归零后恢复项目默认数据。在归零菜单用 ↑/↓、回车，按 Esc 或 Ctrl+C 可取消。
# 请输入全大写 YES 确认（区分大小写，Ctrl+C 取消）：
# 已核验本机 PostgreSQL 19，正在启动原实例。
case "$1" in
  -reset-deployed-database)
    printf '%s\\n' 'fixture: database reset menu'
    exit "${FIXTURE_RESET_RESULT:-0}" ;;
  *) exit 91 ;;
esac
''', encoding='utf-8')
        reset_program.chmod(0o755)
        self.run_shell('lc_begin\nlc_checkpoint\nlc_finalize', check=True)
        entry = platform_entry(self.deploy, 'MacOS')
        prefix = entry.read_text().rsplit('main "$@"', 1)[0]
        entry.write_text(prefix + '''
date() {
  if [ "${1:-}" = +%s ]; then
    local fixture_now
    IFS= read -r fixture_now < "$FIXTURE_CLOCK"
    printf '%s\\n' "$((fixture_now + 6))" > "$FIXTURE_CLOCK"
    printf '%s\\n' "$fixture_now"
  else
    command date "$@"
  fi
}
preselect_existing_mode() { return 0; }
start_session_guard() {
  printf '%s\\n' 'fixture: next deploy step'
  exit 0
}
main "$@"
''', encoding='utf-8')
        clock = self.work / 'preflight-clock'
        state = self.server / '.deployment-state/posix'
        original = {name: (state / name).read_bytes() for name in ('before.tsv', 'after.tsv')}
        business = self.server / 'data/state.json'
        business_before = business.read_bytes()
        stage = '部署预检｜核对上次部署资源｜'
        stop_confirmation = '按回车确认停机并继续；输入任意字符取消：'
        acknowledgment = '已收到归零选择，先完成部署预检，再打开数据库归零菜单。'
        opening = '部署预检完成，正在准备打开数据库归零菜单。'
        reset_menu = 'fixture: database reset menu'
        next_step = 'fixture: next deploy step'
        cases = (
            ('reset', '\ne\n\n', 0, False, 0),
            ('cancel-reset', '\ne\n\n', 130, False, 130),
            ('skip-reset', '\n\n', 0, False, 0),
            ('reject-preflight', '\ne\n\n', 0, True, 1),
        )
        for name, answers, reset_code, reject, expected_code in cases:
            with self.subTest(case=name):
                if reject:
                    (self.server / '.runtime/config.env').write_bytes(b'external-change')
                clock.write_text('100\n', encoding='utf-8')
                code, output = self.run_terminal('zsh "$FIXTURE_ENTRY" --standalone', answers=answers, changes={
                    'FIXTURE_ENTRY': str(entry), 'FIXTURE_CLOCK': str(clock),
                    'FIXTURE_RESET_RESULT': str(reset_code),
                    'GO_BIN': str(self.tools / 'unexpected-go'),
                })
                self.assertEqual(code, expected_code, output)
                self.assertIn(stage + '开始', output)
                self.assertNotIn(stage + '进行中', output)
                self.assertNotIn('\x1b[2K', output)
                if 'e' in answers:
                    self.assertIn('将核验本项目的部署会话。', output)
                    self.assertIn(stop_confirmation, output)
                    self.assertIn(acknowledgment, output)
                    self.assertLess(output.index(stop_confirmation), output.index(acknowledgment), output)
                    self.assertLess(output.index(acknowledgment), output.index(stage + '开始'), output)
                else:
                    self.assertNotIn(stop_confirmation, output)
                    self.assertIn('已跳过数据库归零，正在进行部署预检。', output)
                if reject:
                    self.assertIn('部署前检查未通过', output)
                    failed = re.search(re.escape(stage) + r'失败（退出码 1），用时 (\d+)s', output)
                    self.assertIsNotNone(failed, output)
                    self.assertLess(output.index(stage + '开始'), failed.start(), output)
                    self.assertNotIn(opening, output)
                    self.assertNotIn(reset_menu, output)
                else:
                    finished = re.search(re.escape(stage) + r'完成，用时 (\d+)s', output)
                    self.assertIsNotNone(finished, output)
                    self.assertLess(output.index(stage + '开始'), finished.start(), output)
                    self.assertGreaterEqual(int(finished[1]), 5, output)
                    if 'e' in answers:
                        self.assertIn(opening, output)
                        self.assertIn(reset_menu, output)
                        self.assertLess(finished.end(), output.index(opening), output)
                        self.assertLess(output.index(opening), output.index(reset_menu), output)
                    else:
                        self.assertNotIn(reset_menu, output)
                self.assertEqual(next_step in output, expected_code == 0, output)
                self.assertEqual(business.read_bytes(), business_before)
                self.assertEqual({file: (state / file).read_bytes() for file in original}, original)
                self.assertFalse((state.parent / 'operation-lock').exists())
                self.assertFalse((state.parent / 'restart-lock').exists())

    def test_mac_standalone_reset_stops_owned_deployment_only_after_enter(self):
        """从真实快捷入口确认停机，取消前保留旧进程，进入归零后保持互斥。"""
        if sys.platform != 'darwin' or not shutil.which('zsh'):
            self.skipTest('MacOS reset shortcut integration requires MacOS and zsh')
        self.baseline()
        reset_program = self.server / '.runtime/bin/server'
        reset_program.write_text('''#!/bin/sh
# 交互式归零当前部署的业务数据库 [fzf menu]
# 归零后恢复项目默认数据。在归零菜单用 ↑/↓、回车，按 Esc 或 Ctrl+C 可取消。
# 请输入全大写 YES 确认（区分大小写，Ctrl+C 取消）：
# 已核验本机 PostgreSQL 19，正在启动原实例。
set -eu
[ "$1" = -reset-deployed-database ]
[ "${ACADEMIC_RESET_ALLOW_MISSING_DATA:-}" = 0 ]
[ -f "$FIXTURE_OLD_STOPPED" ]
IFS= read -r owner < .deployment-state/operation-lock/pid
[ "$owner" != "$FIXTURE_OLD_PID" ]
kill -0 "$owner"
printf '%s\\n' 'fixture: database reset menu under operation lock'
exit 130
''', encoding='utf-8')
        reset_program.chmod(0o755)
        self.run_shell('lc_begin\nlc_checkpoint\nlc_finalize', check=True)
        entry = platform_entry(self.deploy, 'MacOS')
        prefix = entry.read_text().rsplit('main "$@"', 1)[0]
        entry.write_text(prefix + '''
if [ "${FIXTURE_OLD_WRAPPER:-0}" = 1 ]; then
  prepare_display_context
  lc_context && lc_acquire_lock && lc_record_process wrapper "$$" || exit 91
  trap 'lc_release_lock || exit 92; : > "$FIXTURE_OLD_STOPPED"; exit 0' TERM
  printf '%s\\n' 'fixture old deployment ready'
  while :; do sleep 0.1; done
fi
main "$@"
''', encoding='utf-8')
        state = self.server / '.deployment-state/posix'
        lock = state.parent / 'operation-lock'
        restart_guard = state.parent / 'restart.guard'
        preserved = {path: (path.read_bytes(), path.stat().st_mtime_ns) for path in (
            state / 'before.tsv', state / 'after.tsv', self.server / 'data/state.json',
            self.server / '.runtime/config.env',
        )}
        changes = {
            'FIXTURE_RESET_SHORTCUT': str(self.deploy / 'MacOS/数据库数据归零.command'),
            'FIXTURE_OLD_STOPPED': str(self.work / 'old-wrapper-stopped'),
            'GO_BIN': str(self.tools / 'unexpected-go'),
        }
        old = subprocess.Popen(['/bin/zsh', str(entry), '--standalone'], cwd='/',
                               env={**self.env, **changes, 'FIXTURE_OLD_WRAPPER': '1'},
                               stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
        try:
            self.assertTrue(select.select([old.stdout], [], [], 10)[0], '旧会话夹具未就绪')
            self.assertEqual(old.stdout.readline().strip(), b'fixture old deployment ready')
            changes['FIXTURE_OLD_PID'] = str(old.pid)
            stop_confirmation = '按回车确认停机并继续；输入任意字符取消：'
            reset_menu = 'fixture: database reset menu under operation lock'

            def check_pending():
                self.assertIsNone(old.poll())
                self.assertEqual((lock / 'pid').read_text().strip(), str(old.pid))
                self.assertFalse(restart_guard.exists())

            for name, answer in (('cancel', 'cancel\n'), ('eof', '\x04'), ('confirm', '\n')):
                with self.subTest(action=name):
                    code, output = self.run_terminal(
                        'exec /bin/sh "$FIXTURE_RESET_SHORTCUT"', answers=answer, changes=changes,
                        when_prompt=(stop_confirmation, check_pending),
                    )
                    self.assertEqual(code, 130, output)
                    self.assertIn('学术服务平台｜归零前停机确认', output)
                    if name != 'confirm':
                        check_pending()
                        self.assertNotIn('正在停止上轮部署', output)
                        self.assertNotIn(reset_menu, output)
                    else:
                        self.assertIn('正在停止上轮部署', output)
                        self.assertIn(reset_menu, output)
                        self.assertLess(output.index('正在停止上轮部署'), output.index(reset_menu), output)
                        self.assertEqual(old.wait(timeout=5), 0, output)
                        self.assertFalse(lock.exists())
                    self.assertEqual(
                        {path: (path.read_bytes(), path.stat().st_mtime_ns) for path in preserved},
                        preserved,
                    )
        finally:
            if old.poll() is None:
                old.terminate()
                try:
                    old.wait(timeout=5)
                except subprocess.TimeoutExpired:
                    old.kill()
                    old.wait()
            old.stdout.close()

    def test_reset_danger_prompt_colors_only_interactive_output(self):
        """用真实归零程序和模拟选择器验证提示、旧程序重建和输入边界。"""
        go = os.environ.get('GO_BIN') or shutil.which('go')
        if not go:
            self.skipTest('归零提示验证需要可用的 Go SDK')
        backend = ROOT / '代码/项目代码/后端/后端代码'
        built = self.work / 'fresh-reset-server'
        result = subprocess.run([go, 'build', '-mod=readonly', '-buildvcs=false', '-o', str(built), './cmd/server'],
                                cwd=backend, capture_output=True, text=True, timeout=180,
                                env={**os.environ, 'GOPROXY': 'off', 'GOSUMDB': 'off', 'GOWORK': 'off',
                                     'GOTOOLCHAIN': 'local', 'GOTELEMETRY': 'off', 'GOCACHE': str(self.work / 'build')})
        self.assertEqual(result.returncode, 0, result.stderr)
        self.baseline()
        initial = (b'{"schema":2,"services":[{},{},{}],"cases":{},"receipts":{"fixture":{}},'
                   b'"products":{},"shop_orders":{},"shop_receipts":{},"shop_audit":[]}')
        business = self.server / 'data/state.json'
        installed = self.server / '.runtime/bin/server'
        selector = self.tools / 'reset-fzf'
        selector.write_text('''#!/bin/sh
case " $* " in
  *' --version '*) printf '%s\\n' fixture ;;
  *' --filter=reset-probe '*) cat ;;
  *' --prompt=确认词不匹配 '*) cat >/dev/null; printf '\\n%s\\n' '重新输入确认词' ;;
  *) cat >/dev/null; printf '%s\\n' '不备份直接归零' ;;
esac
''', encoding='utf-8')
        selector.chmod(0o700)
        compiler = self.tools / 'reset-go'
        compiler.write_text('''#!/bin/sh
while [ "$#" -gt 1 ] && [ "$1" != -o ]; do shift; done
[ "$#" -gt 1 ] || exit 91
printf '%s\\n' 'fixture: rebuilding stale reset program'
exec cp "$FIXTURE_GO_BINARY" "$2"
''', encoding='utf-8')
        compiler.chmod(0o700)
        prompt = '不备份将永久清除业务数据。请输入全大写 YES 确认（区分大小写，Ctrl+C 取消）：'
        marked = '\x1b[1;31m' + prompt + '\x1b[0m'
        reset = self.deploy / '公共组件/数据库数据归零/启动.sh'
        for name, flags, answers, color, status in (
            ('stale program', '', 'yes\n YES \nYES\n', True, 0),
            ('empty NO_COLOR', 'export NO_COLOR=', '\x04', False, 130),
            ('dumb terminal', 'export TERM=dumb', '\x04', False, 130),
        ):
            with self.subTest(name=name):
                business.write_bytes(initial)
                if name == 'stale program':
                    installed.write_text('''#!/bin/sh
# 交互式归零当前部署的业务数据库 [fzf menu]
# 归零后恢复项目默认数据。在归零菜单用 ↑/↓、回车，按 Esc 或 Ctrl+C 可取消。
# 已核验本机 PostgreSQL 19，正在启动原实例。
exit 92
''', encoding='utf-8')
                    installed.chmod(0o700)
                else:
                    shutil.copy2(built, installed)
                code, output = self.run_terminal('unset NO_COLOR PLAIN_OUTPUT IS_SOURCETREE_RUNTIME\n' + flags +
                    '\nexec /bin/sh "$FIXTURE_RESET" --standalone "$SERVER_ROOT"', answers=answers,
                    when_prompt=(marked if color else prompt, lambda: self.assertEqual(business.read_bytes(), initial)),
                    changes={'TERM': 'xterm-256color', 'FZF_BIN': str(selector), 'GO_BIN': str(compiler),
                             'GOMODCACHE': str(self.work / 'empty-modules'), 'FIXTURE_GO_BINARY': str(built),
                             'FIXTURE_RESET': str(reset)})
                self.assertEqual(code, status, output)
                self.assertEqual('fixture: rebuilding stale reset program' in output, color, output)
                self.assertEqual(output.count(marked), 3 if color else 0, output)
                self.assertEqual(business.read_bytes() == initial, status == 130)

    def test_41_bulk_manifest_preserves_resource_rows_across_batches(self):
        """分批读取不改变目录、内容摘要、权限与含特殊字符的路径。"""
        self.baseline()
        for index in range(72):
            root = '.runtime/logs' if index % 2 == 0 else '.tools/shared'
            file = self.server / root / f"文件 '{index:02d}' ! $.bin"
            file.write_bytes(bytes([index]) * (index + 1))
            file.chmod(0o600 | (index % 8))
        expected = []
        for root in (self.server / '.runtime', self.server / '.tools'):
            for item in (root, *root.rglob('*')):
                kind = 'D' if item.is_dir() else 'F'
                digest = '-' if kind == 'D' else hashlib.sha256(item.read_bytes()).hexdigest()
                mode = format(item.stat().st_mode & 0o7777, 'o')
                expected.append(f'{kind}\t{digest}\t{mode}\t{item.relative_to(self.server)}\n'.encode())
        manifest = self.work / 'inventory.tsv'
        self.run_shell('lc_context\nlc_manifest "$SERVER_ROOT" "$FIXTURE_MANIFEST" ".runtime .tools"',
                       check=True, changes={'FIXTURE_MANIFEST': str(manifest)})
        self.assertEqual(manifest.read_bytes(), b''.join(sorted(expected)))
        self.assertFalse(list(self.work.glob('inventory.tsv.*')))

    def test_42_relocated_session_archives_only_registered_unsealed_outputs(self):
        """迁移中的未封存会话只放行身份和旧绝对路径都匹配的产物。"""
        self.baseline()
        legacy = self.project / '代码/后端/后端代码'
        legacy.parent.mkdir(parents=True)
        self.server.rename(legacy)
        self.run_shell('''lc_begin
log="$SERVER_ROOT/.runtime/logs/deploy-20261129-172616-$$.log"
qr="$SERVER_ROOT/.runtime/access-qr.SdS2B7"
qr_bin="$SERVER_ROOT/.runtime/bin/deployqr"
printf 'checkpoint log\\n' > "$log"
printf 'fixture encoder\\n' > "$qr_bin"
chmod 700 "$qr_bin"
mkdir "$qr"
lc_checkpoint
session="$LC_STATE/sessions/session.SdS2B7"
mkdir -p "$session"
: > "$session/stopping"
printf '%s\\n' "$log" > "$session/log-path"
printf '%s\\n' "$log.quick-config" > "$session/quick-path"
printf '%s\\n' "$qr" > "$session/qr-path"
printf '%s\\n' "$qr_bin" > "$session/qr-bin"
cp "$LC_STATE/processes/wrapper.pid" "$LC_STATE/processes/wrapper.identity" "$session/"
sleep 10 &
fixture_guard=$!
printf '%s\\n' "$fixture_guard" > "$LC_STATE/processes/guard.pid"
lc_identity "$fixture_guard" > "$LC_STATE/processes/guard.identity"
kill -TERM "$fixture_guard"
wait "$fixture_guard" 2>/dev/null || :
cp "$LC_STATE/processes/guard.pid" "$LC_STATE/processes/guard.identity" "$session/"
lc_release_lock''', check=True, changes={'SERVER_ROOT': str(legacy)})
        legacy.rename(self.server)
        self.assertFalse(legacy.exists())
        state = self.server / '.deployment-state/posix'
        receipt = state / 'sessions/session.SdS2B7'
        log = Path((receipt / 'log-path').read_text().strip()).relative_to(legacy)
        qr = Path((receipt / 'qr-path').read_text().strip()).relative_to(legacy)
        original = {name: ((state / name).read_bytes(), (state / name).stat().st_mtime_ns)
                    for name in ('before.tsv', 'after.tsv')}
        data = self.server / 'data/state.json'
        data_before = data.read_bytes()
        contents = {
            log: b'checkpoint log\nlate stopping log\n',
            log.with_suffix('.log.server.log'): b'late server log\n',
            **{qr / name: name.encode() for name in ('01.svg', '01.png', '02.svg', '02.png', 'display.log', 'index.html')},
        }
        for path, payload in contents.items():
            (self.server / path).write_bytes(payload)
            (self.server / path).chmod(0o600)
        try_preflight = "trap 'lc_release_lock' EXIT\nlc_begin\nlc_release_lock"
        unregistered = self.server / qr / 'unregistered.svg'
        config = self.server / '.runtime/config.env'
        original_config = config.read_bytes()
        for name, change, restore in (
            ('unregistered QR', unregistered.touch, unregistered.unlink),
            ('configuration change', lambda: config.write_bytes(b'changed'), lambda: config.write_bytes(original_config)),
            ('missing session marker', (receipt / 'stopping').unlink, (receipt / 'stopping').touch),
        ):
            with self.subTest(case=name):
                change()
                try:
                    result = self.run_shell(try_preflight, shell='zsh')
                    self.assertNotEqual(result.returncode, 0, result.stdout + result.stderr)
                    self.assertIn('部署前检查未通过', result.stderr)
                    self.assertFalse(list((state / 'redeploy-backups').glob('redeploy.*')))
                    self.assertEqual({file: ((state / file).read_bytes(), (state / file).stat().st_mtime_ns)
                                      for file in original}, original)
                finally:
                    restore()
        program = self.server / '.runtime/bin/server'
        original_program = program.read_bytes()
        rebuilt_program = b'new server binary awaiting ordinary checkpoint\n'
        program.write_bytes(rebuilt_program)
        self.run_shell(try_preflight, shell='zsh', check=True)
        (archive,) = (state / 'redeploy-backups').glob('redeploy.*')
        self.assertTrue((archive / 'verified').is_file())
        changes = {Path(row.split('\t', 3)[3]) for row in (archive / 'changes.tsv').read_text().splitlines()}
        self.assertEqual(changes, contents.keys() | {program.relative_to(self.server)})
        recovered_rows = (archive / 'recovered.tsv').read_bytes().splitlines(keepends=True)
        self.assertEqual({Path(row.decode().split('\t', 3)[3].rstrip('\n')) for row in recovered_rows}, contents.keys())
        self.assertEqual((archive / 'previous-after.tsv').read_bytes(), original['after.tsv'][0])
        self.assertEqual({path: (archive / 'files' / path).read_bytes() for path in contents}, contents)
        self.assertEqual((archive / 'files' / program.relative_to(self.server)).read_bytes(), rebuilt_program)
        recovered = (state / 'after.tsv').read_bytes()
        expected = {row.rsplit(b'\t', 1)[1]: row for row in original['after.tsv'][0].splitlines(keepends=True)}
        expected.update({row.rsplit(b'\t', 1)[1]: row for row in recovered_rows})
        self.assertEqual(recovered, b''.join(sorted(expected.values())))
        before = state / 'before.tsv'
        self.assertEqual((before.read_bytes(), before.stat().st_mtime_ns), original['before.tsv'])
        program.write_bytes(original_program)
        self.run_shell(try_preflight, shell='zsh', check=True)
        self.assertEqual(list((state / 'redeploy-backups').glob('redeploy.*')), [archive])
        self.assertEqual((state / 'after.tsv').read_bytes(), recovered)
        self.assertEqual({path: (self.server / path).read_bytes() for path in contents}, contents)
        self.assertEqual(data.read_bytes(), data_before)
        self.assertFalse((state.parent / 'operation-lock').exists())

    def test_22_mac_unwrapped_failure_finalizes_and_releases_lock(self):
        if sys.platform != 'darwin':
            self.skipTest('MacOS failure integration requires MacOS')
        entry = DEPLOY / 'MacOS/【MacOS】部署.command/【MacOS】部署.command'
        prefix = entry.read_text().rsplit('main "$@"', 1)[0]
        script = self.work / 'unwrapped-failure.zsh'
        script.write_text(prefix + '''
SERVER_ROOT="$FIXTURE_SERVER"
DEPLOY_ROOT="$FIXTURE_DEPLOY"
LOG_FILE="$SERVER_ROOT/.runtime/logs/deploy-unwrapped.log"
simulate_main() {
  initialize_deployment_lifecycle
  initialize_runtime
  false
  printf 'unexpected-success\\n'
}
simulate_main
''')
        result = subprocess.run(['zsh', str(script)], cwd='/', env={**self.env,
            'FIXTURE_SERVER': str(self.server), 'FIXTURE_DEPLOY': str(self.deploy)},
            text=True, capture_output=True, timeout=20)
        self.assertNotEqual(result.returncode, 0)
        self.assertNotIn('unexpected-success', result.stdout)
        self.assertFalse((self.server / '.deployment-state/operation-lock').exists(), result.stdout + result.stderr)
        self.assertTrue((self.server / '.deployment-state/posix/after.tsv').is_file())
        self.run_shell('lc_validate_owner\nlc_restore_resources', check=True)


if __name__ == "__main__":
    print("反部署隔离测试：只使用临时工程／假选择器；不安装依赖、不连接真实数据库。", flush=True)
    unittest.main(verbosity=2)
