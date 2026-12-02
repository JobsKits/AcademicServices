"""Deployment lifecycle checks: fake tools, a disposable loopback service, and a real PTY."""
from pathlib import Path
import http.client
import json
import os
import pty
import select
import shlex
import shutil
import signal
import socket
import ssl
import subprocess
import sys
import tempfile
import time
import unittest
import urllib.request

ROOT = next(parent for parent in Path(__file__).resolve().parents if (parent / '代码').is_dir() and (parent / '测试').is_dir())
DEPLOY = ROOT / '部署'
MAC_ENTRY = Path('MacOS/【MacOS】部署.command/【MacOS】部署.command')
MAC_SHORTCUT = Path('MacOS/【MacOS】双击部署（快捷入口）.command')


class ModeTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(prefix='知序 双模式 测试 ')
        # MacOS框架Python的启动器会二次exec；假工具直接使用已运行解释器，保持登记身份稳定。
        self.python_bin = subprocess.check_output(['ps', '-p', str(os.getpid()), '-o', 'comm='], text=True).strip()
        self.code_root = Path(self.temp.name) / '中文 空格 工程/代码/项目代码'
        self.root = self.code_root / '后端/后端代码'
        self.root.mkdir(parents=True)
        self.deploy_root = self.code_root.parent.parent / '部署'
        shutil.copytree(DEPLOY, self.deploy_root)
        (self.root / 'cmd/server').mkdir(parents=True)
        (self.root / 'go.mod').write_text('module fixture\ngo 1.27\n')
        (self.root / 'admin-web').mkdir()
        (self.root / 'admin-web/index.html').write_text('<title>管理端测试页</title>')
        (self.root / '.runtime').mkdir()
        self.port = self.free_port()
        (self.root / '.runtime/config.env').write_text(
            'APP_ENV=production\nLISTEN_ADDR=127.0.0.1:' + str(self.port)
            + '\nADMIN_PASSWORD=fixture-admin-password\nDEMO_CUSTOMER_PASSWORD=fixture-customer-password\nDATABASE_URL=\nCORS_ORIGINS=\n')
        self.tools = Path(self.temp.name) / '假工具 有空格'
        self.tools.mkdir()
        self.calls = Path(self.temp.name) / 'calls'
        self.calls.write_text('')
        self.write_tool('networksetup', """
import sys
assert sys.argv[1:] == ['-listallhardwareports']
print('Hardware Port: Wi-Fi')
print('Device: en77')
""")
        self.write_tool('ipconfig', """
import os, sys
assert sys.argv[1:] == ['getifaddr', 'en77']
print(os.environ.get('FIXTURE_WIFI_ADDRESS', '192.168.77.42'))
""")
        self.write_tool('curl', """
import os, sys, urllib.parse
args = sys.argv[1:]
if args and args[-1] == 'https://proxy.example.test/healthz':
    expected = ['--disable', '--proto', '=https', '--fail', '--silent',
                '--output', '/dev/null', '--max-time', '2', '--write-out', '%{http_code}', args[-1]]
    assert args == expected, args
    if os.environ.get('PROXY_CHECK_FAILED') == '1':
        sys.exit(60)
    print('200', end='')
    sys.exit(0)
public_health = {'https://academic-fixture.trycloudflare.com/healthz',
                 'https://fixture-changed.trycloudflare.com/healthz'}
if args and args[-1] in public_health:
    expected = ['--disable', '--fail', '--silent', '--output', '/dev/null',
                '--max-time', '2', '--write-out', '%{http_code}', args[-1]]
    assert args == expected, args
    print('200', end='')
    sys.exit(0)
for arg in args:
    if arg.startswith('https://192.168.77.42:'):
        address = urllib.parse.urlsplit(arg)
        index = 1 if args[0] == '--disable' else 0
        args[index:index] = ['--connect-to', f'{address.hostname}:{address.port}:127.0.0.1:{address.port}']
        break
os.execv('/usr/bin/curl', ['curl', *args])
""")
        fixture_entry = self.deploy_root / MAC_ENTRY
        entry_source = fixture_entry.read_text()
        for utility in ('networksetup', 'ipconfig'):
            entry_source = entry_source.replace('/usr/sbin/' + utility, shlex.quote(str(self.tools / utility)))
        fixture_entry.write_text(entry_source)
        self.write_tool('fzf', """
import json, os, sys
if os.environ.get('FZF_DEFAULT_OPTS') or os.environ.get('FZF_DEFAULT_OPTS_FILE') or os.environ.get('FZF_DEFAULT_COMMAND'): sys.exit(91)
if '--version' in sys.argv: print('0.75.0 fixture'); sys.exit(0)
if '--help' in sys.argv: print('--height --accept-nth'); sys.exit(0)
sys.stdin.read()
with open(os.environ['CALLS'], 'a') as f: f.write('fzf:' + json.dumps([os.environ.get('FZF_DEFAULT_OPTS'), os.environ.get('FZF_DEFAULT_OPTS_FILE')]) + '\\n')
mode = os.environ.get('FZF_OUT', 'local')
if any(arg.startswith('--prompt=浏览器访问') for arg in sys.argv):
    print('skip')
elif any(arg.startswith('--prompt=调试访问范围') for arg in sys.argv):
    print(mode)
elif mode in ('integration-private', 'integration-lan'):
    print('debug')
elif any(arg.startswith('--prompt=本地访问范围') for arg in sys.argv):
    print('quick' if mode == 'local' else mode)
else:
    print('local' if mode in ('private', 'lan') else mode)
sys.exit(int(os.environ.get('FZF_EXIT', '0')))
""")
        self.write_tool('go', """
import os, shutil, sys, time
if sys.argv[1:] == ['version']: print('go version go1.27.4 darwin/arm64'); sys.exit(0)
assert '-buildvcs=false' in sys.argv
with open(os.environ['CALLS'], 'a') as f: f.write('build\\n')
if os.path.basename(os.getcwd()) == '依赖版本': source = os.environ['RESOLVER_TEMPLATE']
elif os.path.basename(os.getcwd()) == '地址二维码':
    if os.environ.get('QR_BUILD_FAIL') == '1': sys.exit(29)
    source = os.environ['QR_TEMPLATE']
else:
    if os.environ.get('BACKEND_BUILD_DELAY'):
        with open(os.environ['CALLS'], 'a') as f: f.write('building:' + str(os.getpid()) + '\\n')
        time.sleep(int(os.environ['BACKEND_BUILD_DELAY']))
    if os.environ.get('BACKEND_BUILD_CODE'): sys.exit(int(os.environ['BACKEND_BUILD_CODE']))
    source = os.environ['SERVER_TEMPLATE']
shutil.copy2(source, sys.argv[sys.argv.index('-o') + 1])
""")
        self.write_tool('cloudflared', """
import os, pathlib, signal, sys, time
if '--version' in sys.argv: print('cloudflared version 2026.11.0 fixture'); sys.exit(0)
if '--help' in sys.argv: print('--url --config --no-autoupdate --origin-ca-pool --origin-server-name'); sys.exit(0)
assert '--config' in sys.argv
assert sys.argv[sys.argv.index('--url') + 1].startswith('https://127.0.0.1:')
ca = pathlib.Path(sys.argv[sys.argv.index('--origin-ca-pool') + 1])
assert ca.name == 'root-ca.pem' and ca.read_bytes().startswith(b'-----BEGIN CERTIFICATE-----')
assert '--no-tls-verify' not in sys.argv
assert not any(key.startswith('TUNNEL_') for key in os.environ)
with open(sys.argv[sys.argv.index('--config') + 1]) as config: assert config.read() == '{}\\n'
with open(os.environ['CALLS'], 'a') as f: f.write('tunnel:' + str(os.getpid()) + '\\n')
if os.environ.get('IGNORE_TERM') == '1': signal.signal(signal.SIGTERM, signal.SIG_IGN)
if os.environ.get('NO_URL') != '1': print('https://academic-fixture.trycloudflare.com', flush=True)
if os.environ.get('QR_CHANGE') == '1': time.sleep(1); print('https://fixture-changed.trycloudflare.com', flush=True)
if os.environ.get('FIXTURE_TUNNEL_EXIT') == '1': time.sleep(.3); sys.exit(17)
while True: time.sleep(.1)
""")
        self.write_tool('server-template', """
import http.server, os, pathlib, secrets, shutil, signal, socketserver, ssl, subprocess, sys, time

def openssl(*arguments):
    subprocess.run(['/usr/bin/openssl', *map(str, arguments)], check=True,
                   stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)

if sys.argv[1:2] == ['-prepare-debug-tls']:
    if '-deployment-origin-tls' in sys.argv:
        with open(os.environ['CALLS'], 'a') as f: f.write('server-origin-tls\\n')
    session = pathlib.Path(sys.argv[2])
    root = pathlib.Path(sys.argv[sys.argv.index('-local-ca-dir') + 1])
    session.mkdir(mode=0o700)
    root.mkdir(mode=0o700, exist_ok=True)
    root_pem, root_key = root / 'root-ca.pem', root / 'root-ca.key'
    if not root_pem.is_file():
        openssl('req', '-x509', '-newkey', 'rsa:2048',
                '-nodes', '-days', '1', '-subj', '/CN=Academic fixture root',
                '-addext', 'basicConstraints=critical,CA:TRUE',
                '-addext', 'keyUsage=critical,keyCertSign,cRLSign',
                '-addext', 'subjectKeyIdentifier=hash', '-keyout', root_key, '-out', root_pem)
    request = session / 'leaf.csr'
    extensions = session / 'extensions.cnf'
    extensions.write_text('basicConstraints=critical,CA:FALSE\\nextendedKeyUsage=serverAuth\\n'
                          'authorityKeyIdentifier=keyid,issuer\\n'
                          'subjectAltName=DNS:localhost,IP:127.0.0.1,IP:192.168.77.42\\n')
    openssl('req', '-new', '-newkey', 'rsa:2048',
            '-nodes', '-subj', '/CN=localhost', '-keyout', session / 'server.key', '-out', request)
    openssl('x509', '-req', '-in', request, '-CA', root_pem, '-CAkey', root_key,
            '-set_serial', secrets.randbits(63) + 1, '-days', '1', '-extfile', extensions,
            '-out', session / 'server.pem')
    openssl('x509', '-in', root_pem, '-outform', 'DER', '-out', session / 'root-ca.cer')
    shutil.copyfile(root_pem, session / 'root-ca.pem')
    request.unlink()
    extensions.unlink()
    sys.exit(0)

with open(os.environ['CALLS'], 'a') as f: f.write('server:' + str(os.getpid()) + '\\n')
if os.environ.get('APP_ENV') == 'debug':
    assert os.environ['DEMO_MODE'] == '0' and os.environ['PAYMENT_MODE'] == 'manual'
    assert 'DATABASE_URL' not in os.environ and not os.environ['CORS_ORIGINS']
    assert 'SHOP_PAYMENT_QR' not in os.environ and 'SMTP_HOST' not in os.environ
    assert os.environ['JOBS_IM_BASE_URL'].startswith('https://127.0.0.1:')
    assert os.environ['JOBS_IM_HOST_CHAT_TOKEN'] == 'fixture-token-for-private-debug-service'
    assert os.environ['DATA_DIR'].endswith('/academic')
    with open(os.environ['CALLS'], 'a') as f: f.write('debug-datadir:' + os.environ['DATA_DIR'] + '\\n')
elif os.environ.get('LAN_DEBUG_HTTPS') == '1':
    assert os.environ['APP_ENV'] == 'production' and os.environ['DEMO_MODE'] == '0' and os.environ['PAYMENT_MODE'] == 'mock'
    assert 'LOCAL_DEBUG_PASSWORDS' not in os.environ and not os.environ['CORS_ORIGINS']
    with open(os.environ['CALLS'], 'a') as f: f.write('lan-bind:' + os.environ['LISTEN_ADDR'] + '\\n')
if os.environ.get('SERVER_EXIT') == '1':
    print('data directory is already locked; fixture startup failure', flush=True)
    print('credentials: ' + os.environ['ADMIN_PASSWORD'] + ' ' + os.environ['DEMO_CUSTOMER_PASSWORD'], flush=True)
    sys.exit(19)
if os.environ.get('IGNORE_TERM') == '1': signal.signal(signal.SIGTERM, signal.SIG_IGN)
class Handler(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        self.send_response(200); self.end_headers(); self.wfile.write(b'{"status":"ok"}')
    def log_message(self, *args): pass
class Server(socketserver.TCPServer): allow_reuse_address=True
with Server(('127.0.0.1', int(os.environ['LISTEN_ADDR'].split(':')[-1])), Handler) as server:
    if os.environ.get('LOCAL_TLS_CERT'):
        context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
        context.load_cert_chain(os.environ['LOCAL_TLS_CERT'], os.environ['LOCAL_TLS_KEY'])
        server.socket = context.wrap_socket(server.socket, server_side=True)
    server.serve_forever(poll_interval=.1)
""")
        self.write_tool('qr-template', """
import os, pathlib, sys
out = pathlib.Path(sys.argv[sys.argv.index('--output-dir') + 1]); out.mkdir(exist_ok=True)
if '--expire' in sys.argv:
    (out / 'index.html').write_text('expired')
else:
    if os.environ.get('QR_GENERATE_FAIL') == '1': sys.exit(31)
    entries = [sys.argv[i+1] for i, arg in enumerate(sys.argv) if arg == '--entry']
    (out / 'index.html').write_text('\\n'.join(entries))
    (out / '01.svg').write_text('fixture-svg')
    print('本地二维码页面（浏览器打开）：' + str(out / 'index.html'), flush=True)
""")
        self.write_tool('resolver-template', """
import os, re, sys
args=sys.argv[1:]
if '--module-report' in args: print('fixture.invalid/dependency\\tv1.0.0\\tv1.0.1'); sys.exit(0)
if '--compare' in args:
    def version(value):
        value=value.removeprefix('go').removeprefix('v')
        if not re.fullmatch(r'[0-9]+\\.[0-9]+(?:\\.[0-9]+)?', value): sys.exit(2)
        parts=tuple(map(int,value.split('.'))); return parts+(0,)*(3-len(parts))
    result=version(args[args.index('--compare')+1])>=version(args[args.index('--at-least')+1])
    print('1' if result else '0'); sys.exit(0 if result else 1)
name=args[args.index('--tool')+1]
if name!='go' and '--minimum-go' in args: sys.exit(2)
with open(os.environ['CALLS'], 'a') as f: f.write('resolve:' + name + '\\n')
os_name=args[args.index('--os')+1]; arch=args[args.index('--arch')+1]
version={'go':'1.27.4','fzf':'0.75.0','cloudflared':'2026.11.0'}[name]
print('\\t'.join([name,os_name,arch,version,'fixture','a'*64,'https://go.dev/dl/fixture','binary']))
""")
        self.env = {**os.environ, 'GO_BIN': str(self.tools / 'go'), 'FZF_BIN': str(self.tools / 'fzf'),
                    'CLOUDFLARED_BIN': str(self.tools / 'cloudflared'), 'CALLS': str(self.calls),
                    'SERVER_TEMPLATE': str(self.tools / 'server-template'), 'QR_TEMPLATE': str(self.tools / 'qr-template'), 'RESOLVER_TEMPLATE': str(self.tools / 'resolver-template'), 'HOME': str(Path(self.temp.name).resolve() / 'home'), 'XDG_CACHE_HOME': str(Path(self.temp.name).resolve() / 'cache'), 'TERM': 'xterm',
                    'PATH': str(self.tools) + os.pathsep + os.environ['PATH'],
                    'FZF_DEFAULT_OPTS': '--filter=server --bind=start:execute(touch invalid)',
                    'FZF_DEFAULT_OPTS_FILE': '/not/a/real/file', 'TUNNEL_START_TIMEOUT': '15', 'TUNNEL_NAME': 'must-not-reach-cloudflared',
                    'TUNNEL_HOSTNAME': 'fixture.invalid', 'TUNNEL_TOKEN': 'synthetic-test-value', 'TUNNEL_CONFIG': '/not/a/user/file'}
        self.process = None
        self.master = None
        self.output = ''
        self.sessions = []

    @staticmethod
    def free_port():
        with socket.socket() as sock:
            sock.bind(('127.0.0.1', 0))
            return sock.getsockname()[1]

    def write_tool(self, name, source):
        target = self.tools / name
        target.write_text('#!' + self.python_bin + '\n' + source)
        target.chmod(0o755)

    def start(self, mode='local', *, controlling_terminal=False, terminal_parent=False,
              initial_input=b'\n\n\n', standalone=True, reuse_terminal_style=False,
              relative_entry=False, shortcut=False, **changes):
        master, slave = pty.openpty()
        self.master = master
        env = {**self.env, 'FZF_OUT': mode, **changes}
        entry = self.deploy_root / (MAC_SHORTCUT if shortcut else MAC_ENTRY)
        cwd = self.deploy_root.parent if relative_entry else Path('/')
        if relative_entry:
            entry = entry.relative_to(cwd)
        command = ['/bin/zsh', str(entry)]
        if standalone:
            command.append('--standalone')
        if controlling_terminal:
            setup = ('import fcntl, os, sys, termios; '
                     'fcntl.ioctl(0, termios.TIOCSCTTY, 0); '
                     'os.tcsetpgrp(0, os.getpgrp()); ')
            if reuse_terminal_style:
                # PTY has no renderer to answer OSC foreground/background queries.
                env.pop('NO_COLOR', None)
                setup += ("os.environ['JOBS_TERMINAL_STYLE_OWNER'] = str(os.getpid()); "
                          "os.environ['JOBS_TERMINAL_STYLE_TTY'] = os.ttyname(0); ")
            command = [sys.executable, '-c', setup + 'os.execvp(sys.argv[1], sys.argv[1:])', *command]
        if terminal_parent:
            command = [sys.executable, '-c',
                       'import subprocess, sys; '
                       'child = subprocess.Popen(sys.argv[1:]); '
                       'sys.exit(child.wait())', *command]
        self.process = subprocess.Popen(command,
                                        stdin=slave, stdout=slave, stderr=slave, cwd=cwd, env=env,
                                        start_new_session=True)
        os.close(slave)
        os.write(master, initial_input)
        self.sessions.append((self.process, master))
        return self.process

    def read_until(self, text=None, timeout=90, *, occurrences=1):
        deadline = time.monotonic() + timeout
        while time.monotonic() < deadline:
            ready, _, _ = select.select([self.master], [], [], .1)
            if ready:
                try: data = os.read(self.master, 65536)
                except OSError: data = b''
                if data: self.output += data.decode('utf-8', errors='replace')
            if text and self.output.count(text) >= occurrences: return
            if self.process.poll() is not None:
                if not text: return
                break
        if text: self.fail('Missing ' + text + '\n' + self.output)
        if self.process.poll() is None: self.fail('Process timeout\n' + self.output)

    def assert_children_stopped(self):
        for line in self.calls.read_text().splitlines():
            if line.startswith(('server:', 'tunnel:', 'jobsim-worker:')):
                with self.assertRaises(ProcessLookupError, msg=line): os.kill(int(line.split(':')[1]), 0)

    def child_pids(self):
        return [int(line.split(':')[1]) for line in self.calls.read_text().splitlines()
                if line.startswith(('server:', 'tunnel:', 'jobsim-worker:'))]

    def wait_until(self, predicate, description, timeout=20):
        deadline = time.monotonic() + timeout
        while time.monotonic() < deadline:
            if predicate():
                return
            time.sleep(.05)
        self.fail(description + '\n' + self.output)

    @staticmethod
    def process_running(pid):
        result = subprocess.run(['ps', '-p', str(pid), '-o', 'stat='],
                                capture_output=True, text=True)
        return result.returncode == 0 and not result.stdout.strip().startswith('Z')

    def assert_health(self):
        context = ssl.create_default_context(cafile=self.root / '.runtime/local-https-ca/root-ca.pem')
        with urllib.request.urlopen(f'https://127.0.0.1:{self.port}/healthz', context=context, timeout=2) as response:
            self.assertEqual(response.status, 200)

    def close_master(self):
        closed = self.master
        os.close(closed)
        self.sessions = [(process, None if master == closed else master)
                         for process, master in self.sessions]
        self.master = None

    def tearDown(self):
        for process, _ in self.sessions:
            if process.poll() is None:
                os.killpg(process.pid, signal.SIGKILL)
                process.wait()
        for line in self.calls.read_text().splitlines():
            if line.startswith(('server:', 'tunnel:', 'jobsim-worker:')):
                try: os.kill(int(line.split(':')[1]), signal.SIGKILL)
                except ProcessLookupError: pass
        # 失败清理也只终止本临时工程记录且身份仍匹配的会话进程。
        state = self.root / '.deployment-state/posix'
        for pid_file in [state / 'processes/wrapper.pid', state / 'processes/guard.pid',
                         *state.glob('sessions/session.*/guard.pid')]:
            identity_file = pid_file.with_suffix('.identity')
            if not pid_file.is_file() or not identity_file.is_file():
                continue
            guard_pid = int(pid_file.read_text().strip())
            current = subprocess.run(['ps', '-p', str(guard_pid), '-o', 'lstart=', '-o', 'args='],
                                     capture_output=True, text=True).stdout
            stable = subprocess.run(['/bin/ps', '-ww', '-p', str(guard_pid), '-o', 'lstart=', '-o', 'args='],
                                    env={**os.environ, 'LC_ALL': 'en_US.UTF-8', 'TZ': 'UTC'},
                                    capture_output=True, text=True).stdout
            is_fixture = (str(self.deploy_root / MAC_ENTRY) in current or
                          str((self.deploy_root / MAC_ENTRY).resolve()) in stable)
            if identity_file.read_text() in (current, 'v2 ' + stable) and is_fixture:
                try: os.kill(guard_pid, signal.SIGTERM)
                except ProcessLookupError: pass
        for _, master in self.sessions:
            if master is not None:
                try: os.close(master)
                except OSError: pass
        self.temp.cleanup()

    def test_01_read_only_check_and_plan(self):
        before = sorted(str(p.relative_to(self.code_root)) for p in self.code_root.rglob('*'))
        for arg in ('--check', '--plan'):
            result = subprocess.run(['zsh', str(self.deploy_root / MAC_ENTRY), arg], cwd='/', env=self.env, capture_output=True, text=True)
            self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertEqual(before, sorted(str(p.relative_to(self.code_root)) for p in self.code_root.rglob('*')))
        self.assertEqual(self.calls.read_text(), '')

    def install_jobsim_fixture(self, web_parent='项目代码'):
        repo = Path(self.temp.name) / 'JobsIM 独立中文 (副本)'
        launcher = repo / '部署/MacOS/Deployment/【MacOS】部署JobsIM.command/【MacOS】部署JobsIM.command'
        module = repo / '代码/项目代码/后端/Go/go.mod'
        widget = repo / '代码/项目代码' / web_parent / 'Web/Public/JobsIMHostChat.js'
        for resource in (launcher, module, widget):
            resource.parent.mkdir(parents=True)
        module.write_text('module jobsim/backend\n')
        widget.write_text('export const fixture = true;\n')
        self.write_tool('jobsim-template', """
import http.server, json, os, pathlib, ssl, subprocess, sys

assert sys.argv[1:4] == ['host-run', '--yes', '--state']
assert all(key not in os.environ for key in ('APP_ENV', 'DATABASE_URL', 'ADMIN_PASSWORD', 'DEMO_CUSTOMER_PASSWORD'))
state = pathlib.Path(sys.argv[4])
assert not any(state.iterdir())
tls = state / 'TLS'
tls.mkdir()
key, ca = tls / 'server.key', tls / 'ca.crt'
subprocess.run(['/usr/bin/openssl', 'req', '-x509', '-nodes', '-days', '1', '-newkey', 'rsa:2048',
                '-subj', '/CN=127.0.0.1', '-addext', 'subjectAltName=IP:127.0.0.1',
                '-keyout', str(key), '-out', str(ca)], check=True,
               stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)

token = 'fixture-token-for-private-debug-service'


class Handler(http.server.BaseHTTPRequestHandler):
    def do_POST(self):
        content = self.rfile.read(int(self.headers['Content-Length']))
        valid = (self.path == '/api/host-chat' and content == b'{"action":"health"}'
                 and self.headers['Authorization'] == 'Bearer ' + token)
        self.send_response(204 if valid else 403)
        self.end_headers()

    def do_GET(self):
        self.send_response(200 if self.path == '/JobsIMHostChat.js' else 404)
        self.send_header('Content-Type', 'text/javascript; charset=utf-8')
        self.end_headers()
        self.wfile.write(b'export const fixture = true;')


with http.server.ThreadingHTTPServer(('127.0.0.1', 0), Handler) as server:
    context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    context.load_cert_chain(ca, key)
    server.socket = context.wrap_socket(server.socket, server_side=True)
    receipt = state / 'host-chat-ready.json'
    draft = state / 'receipt.next'
    with draft.open('w') as output:
        json.dump({'url': f'https://127.0.0.1:{server.server_port}', 'caFile': str(ca), 'bearer': token}, output)
    draft.chmod(0o600)
    draft.rename(receipt)
    with open(os.environ['CALLS'], 'a') as output:
        output.write('jobsim-worker:' + str(os.getpid()) + '\\n')
    server.serve_forever(poll_interval=.1)
""")
        launcher.write_text('exec ' + shlex.quote(str(self.tools / 'jobsim-template')) + ' "$@"\n')
        launcher.chmod(0o755)
        return repo

    def test_jobsim_empty_and_invalid_paths_retry_before_accepting_valid_project(self):
        jobsim = self.install_jobsim_fixture().resolve()
        widget = jobsim / '代码/项目代码/项目代码/Web/Public/JobsIMHostChat.js'
        widget_source = widget.read_bytes()
        widget.unlink()
        legacy_widget = jobsim / '代码/项目代码/前端/Web/Public/JobsIMHostChat.js'
        legacy_widget.parent.mkdir(parents=True)
        legacy_widget.write_text('// stale legacy copy\n')
        before = (self.root / '.runtime/config.env').read_bytes()
        prompt = '从 Finder 拖入独立 JobsIM 项目根目录'
        self.start(standalone=False, initial_input=b'\n', NO_COLOR='1')
        self.read_until(prompt, timeout=10)
        os.write(self.master, b'\n')
        self.read_until(prompt, timeout=10, occurrences=2)
        os.write(self.master, (str(self.code_root.parent) + '\n').encode())
        self.read_until(prompt, timeout=10, occurrences=3)
        self.assertIsNone(self.process.poll(), self.output)
        self.assertIn('目录未通过 JobsIM 项目检查', self.output)
        self.assertNotIn('已识别 JobsIM 工程', self.output)
        self.assertEqual(self.calls.read_text(), '')
        self.assertEqual((self.root / '.runtime/config.env').read_bytes(), before)
        self.assertFalse((self.root / '.deployment-state').exists())

        os.write(self.master, (shlex.quote(str(jobsim)) + '\n').encode())
        self.read_until(prompt, timeout=10, occurrences=4)
        self.assertIn('缺少文件：' + str(widget), self.output)
        widget.write_bytes(widget_source)
        os.write(self.master, (shlex.quote(str(jobsim)) + '\n').encode())
        self.read_until('部署前数据库归零', timeout=10)
        self.assertIn('已识别 JobsIM 工程：' + str(jobsim), self.output)
        os.write(self.master, b'\x04')
        self.read_until(timeout=10)
        self.assertEqual(self.process.returncode, 130, self.output)
        self.assertEqual(self.calls.read_text(), '')
        self.assertEqual((self.root / '.runtime/config.env').read_bytes(), before)
        self.assertFalse((self.root / '.deployment-state').exists())

    def test_jobsim_path_retry_keeps_eof_and_interrupt_cancellation(self):
        before = (self.root / '.runtime/config.env').read_bytes()
        prompt = '从 Finder 拖入独立 JobsIM 项目根目录'
        for key, expected in ((b'\x04', (130,)), (b'\x03', (130, -signal.SIGINT))):
            with self.subTest(key=key):
                self.output = ''
                self.start(standalone=False, controlling_terminal=True, initial_input=b'\n\n', NO_COLOR='1')
                self.read_until(prompt, timeout=10, occurrences=2)
                os.write(self.master, key)
                self.read_until(timeout=10)
                self.assertIn(self.process.returncode, expected, self.output)
                self.assertNotIn('部署前数据库归零', self.output)
                self.assertEqual(self.calls.read_text(), '')
                self.assertEqual((self.root / '.runtime/config.env').read_bytes(), before)
                self.assertFalse((self.root / '.deployment-state').exists())
                self.close_master()

    def test_jobsim_online_rejects_non_https_before_build(self):
        jobsim = self.install_jobsim_fixture(web_parent='前端')
        initial_input = ('\n' + str(jobsim) + '\n\n').encode()
        self.start('online', standalone=False, initial_input=initial_input, JOBS_IM_BASE_URL='http://127.0.0.1:8443')
        self.read_until(timeout=10)
        self.assertNotEqual(self.process.returncode, 0, self.output)
        self.assertIn('请输入有效的 JobsIM HTTPS 根地址', self.output)
        self.assertNotIn('build', self.calls.read_text())
        self.assertEqual(self.child_pids(), [])

    def test_jobsim_debug_independent_tls_and_guard_reap_on_wrapper_death(self):
        jobsim = self.install_jobsim_fixture()
        temporary = Path(self.temp.name) / 'private states'
        temporary.mkdir()
        before = (self.root / '.runtime/config.env').read_bytes()
        initial_input = ('\n' + shlex.quote(str(jobsim)) + '\n\n').encode()
        self.start('integration-private', standalone=False, initial_input=initial_input,
                   TMPDIR=str(temporary), ACADEMIC_DEBUG_PORT=str(self.port))
        self.read_until('仅本机／模拟器｜API_BASE_URL', timeout=30)
        self.assertIn('独立 JobsIM 调试已就绪', self.output)
        self.assertIn('已识别 JobsIM 工程', self.output)
        self.assertIn('付款人 customer', self.output)
        self.assertNotIn('fixture-token-for-private-debug-service', self.output)
        self.assertEqual((self.root / '.runtime/config.env').read_bytes(), before)
        self.assertFalse((self.root / 'data').exists())
        children = self.child_pids()
        self.assertEqual(len(children), 2)
        self.assert_health()
        os.kill(self.process.pid, signal.SIGKILL)
        self.process.wait(timeout=5)
        self.wait_until(lambda: all(not self.process_running(pid) for pid in children),
                        'The Academic session guard must stop both debug processes')
        self.wait_until(lambda: not (self.root / '.deployment-state/operation-lock').exists(),
                        'Verified process cleanup must release the Academic deployment lock')

    def test_02_cancel_empty_unknown_multiline_and_failure(self):
        for mode, code in [('', '0'), ('unexpected', '0'), ('local\nserver', '0'), ('local', '130'), ('local', '2')]:
            with self.subTest(mode=mode, code=code):
                self.start(mode, FZF_EXIT=code)
                self.read_until()
                self.assertNotEqual(self.process.returncode, 0, self.output)
                self.assertNotIn('build', self.calls.read_text())
                self.assertFalse((self.root / 'data').exists())
                self.close_master(); self.process = None; self.output = ''

    def test_03_local_health_then_url_and_interrupt_cleanup(self):
        self.start(controlling_terminal=True, reuse_terminal_style=True)
        self.read_until('地址已生成不等于公网验收')
        notice = '关闭此运行终端，服务将结束'
        self.assertEqual(self.output.count(notice), 2, self.output)
        self.assertEqual(self.output.count('\x1b[1;31m' + notice + '\x1b[0m'), 2, self.output)
        main_log = next(p for p in (self.root / '.runtime/logs').glob('deploy-*.log') if not p.name.endswith(('.server.log', '.tunnel.log')))
        logged = main_log.read_text()
        self.assertEqual(logged.count(notice), 2)
        self.assertNotIn('\x1b', logged)
        calls = self.calls.read_text()
        self.assertIn('fzf:["", ""]', calls)
        qr_page = next((self.root / '.runtime').glob('access-qr.*/index.html'))
        self.assertIn('用户端|https://academic-fixture.trycloudflare.com/client/', qr_page.read_text())
        self.assertIn('管理端|https://academic-fixture.trycloudflare.com/admin/', qr_page.read_text())
        self.assertLess(calls.index('server:'), calls.index('tunnel:'))
        os.kill(self.process.pid, signal.SIGINT)
        self.read_until(timeout=10)
        self.assertEqual(self.process.returncode, 130, self.output)
        self.assertEqual(qr_page.read_text(), 'expired')
        # 运行结束时，本轮新增二维码必须进入最终归属清单。
        manifests = list((self.root / '.deployment-state').rglob('after.tsv'))
        self.assertTrue(any('access-qr.' in item.read_text() for item in manifests))
        self.assert_children_stopped()

    def test_04_occupied_non_http_port_never_published(self):
        with socket.socket() as occupied:
            occupied.bind(('127.0.0.1', self.port)); occupied.listen()
            self.start(); self.read_until()
            self.assertNotEqual(self.process.returncode, 0)
            self.assertIn('端口已有', self.output)
            self.assertNotIn('server:', self.calls.read_text())
            self.assertNotIn('tunnel:', self.calls.read_text())

    def test_05_url_timeout_reaps_children(self):
        self.start(NO_URL='1', TUNNEL_START_TIMEOUT='2'); self.read_until()
        self.assertIn('隧道地址等待超时', self.output)
        self.assert_children_stopped()

    def test_06_tunnel_exit_reaps_backend(self):
        self.start(FIXTURE_TUNNEL_EXIT='1'); self.read_until()
        self.assertNotEqual(self.process.returncode, 0)
        self.assert_children_stopped()

    def test_07_backend_exit_never_starts_tunnel(self):
        self.start(SERVER_EXIT='1'); self.read_until(timeout=90)
        self.assertIn('data directory is already locked', self.output)
        self.assertIn('后端启动诊断', self.output)
        self.assertIn('[已隐藏]', self.output)
        self.assertNotIn('fixture-admin-password', self.output)
        self.assertNotIn('fixture-customer-password', self.output)
        main_log = next(p for p in (self.root / '.runtime/logs').glob('deploy-*.log') if not p.name.endswith(('.server.log', '.tunnel.log')))
        self.assertIn('data directory is already locked', main_log.read_text())
        self.assertNotIn('fixture-admin-password', main_log.read_text())
        self.assertNotIn('fixture-customer-password', main_log.read_text())
        self.assertNotIn('tunnel:', self.calls.read_text())
        self.assert_children_stopped()

    def test_local_hangup_reaps_children(self):
        self.start()
        self.read_until('地址已生成不等于公网验收')
        os.kill(self.process.pid, signal.SIGHUP)
        self.read_until(timeout=30)
        self.assertEqual(self.process.returncode, 130, self.output)
        self.assert_children_stopped()

    def test_08_ignored_term_has_bounded_cleanup(self):
        # 等待地址完整输出后再测退出，避免信号落在启动展示尚未结束时。
        self.start(IGNORE_TERM='1'); self.read_until('地址已生成不等于公网验收')
        began = time.monotonic(); os.kill(self.process.pid, signal.SIGTERM)
        self.read_until(timeout=10)
        self.assertLess(time.monotonic() - began, 9)
        self.assert_children_stopped()

    def test_09_server_mode_never_starts_tunnel(self):
        self.start('server')
        base = f'https://127.0.0.1:{self.port}'
        self.read_until(base + '/admin/')
        self.assertIn(base + '/client/', self.output)
        self.assertNotIn(f'http://127.0.0.1:{self.port}/', self.output)
        self.assert_health()
        plain = http.client.HTTPConnection('127.0.0.1', self.port, timeout=2)
        try:
            with self.assertRaises((OSError, http.client.HTTPException)):
                plain.request('GET', '/healthz')
                plain.getresponse()
        finally:
            plain.close()
        self.assertNotIn('tunnel:', self.calls.read_text())
        os.killpg(self.process.pid, signal.SIGINT)
        self.read_until(timeout=8)
        self.assert_children_stopped()

    def test_server_proxy_publishes_only_verified_https(self):
        base = 'https://proxy.example.test'
        self.start('server', PUBLIC_BASE_URL=base)
        self.read_until(base + '/admin/')
        self.assertIn(base + '/client/', self.output)
        self.assertNotIn(f'http://127.0.0.1:{self.port}/', self.output)
        ca = self.root / '.runtime/local-https-ca/root-ca.pem'
        self.assertTrue(ca.is_file())
        self.assertIn('server-origin-tls', self.calls.read_text())
        self.assertIn(f'反向代理信任的公开 CA｜{ca.resolve()}', self.output)
        self.assertIn(f'反向代理 HTTPS 回源｜https://127.0.0.1:{self.port}', self.output)
        self.assert_health()
        plain = http.client.HTTPConnection('127.0.0.1', self.port, timeout=2)
        try:
            with self.assertRaises((OSError, http.client.HTTPException)):
                plain.request('GET', '/healthz')
                plain.getresponse()
        finally:
            plain.close()
        self.assertNotIn('tunnel:', self.calls.read_text())
        os.killpg(self.process.pid, signal.SIGINT)
        self.read_until(timeout=8)
        self.assert_children_stopped()

    def test_server_proxy_suppresses_unverified_public_url(self):
        base = 'https://proxy.example.test'
        self.start('server', PUBLIC_BASE_URL=base, PROXY_CHECK_FAILED='1')
        self.read_until('公网 HTTPS 尚未通过证书与健康检查')
        self.assertNotIn(base, self.output)
        self.assertIn(f'反向代理 HTTPS 回源｜https://127.0.0.1:{self.port}', self.output)
        self.assert_health()
        self.assertNotIn(f'http://127.0.0.1:{self.port}/', self.output)
        self.assertIn('server:', self.calls.read_text())
        self.assertNotIn('tunnel:', self.calls.read_text())
        os.killpg(self.process.pid, signal.SIGINT)
        self.read_until(timeout=8)
        self.assert_children_stopped()

    def test_lan_only_shows_real_port_and_leaves_config_unchanged(self):
        config = self.root / '.runtime/config.env'
        config_before = config.read_bytes()
        address = f'https://192.168.77.42:{self.port}'
        self.start('lan')
        self.read_until('本地二维码页面')
        self.assertIn(address + '/client/', self.output)
        self.assertIn(address + '/api/v1', self.output)
        self.assertIn(f'lan-bind:192.168.77.42:{self.port}', self.calls.read_text())
        self.assertNotIn('tunnel:', self.calls.read_text())
        self.assertNotIn('cloudflared', self.calls.read_text())
        qr = next((self.root / '.runtime').glob('access-qr.*/index.html'))
        self.assertIn('用户端|' + address + '/client/', qr.read_text())
        self.assertEqual(config.read_bytes(), config_before)
        os.kill(self.process.pid, signal.SIGHUP)
        self.read_until(timeout=10)
        self.assertEqual(self.process.returncode, 130, self.output)
        self.assertEqual(qr.read_text(), 'expired')
        self.assert_children_stopped()
        with socket.socket() as probe:
            self.assertNotEqual(probe.connect_ex(('127.0.0.1', self.port)), 0)

    def test_private_loopback_has_no_qr_and_shows_timed_progress(self):
        self.start('private', BACKEND_BUILD_DELAY='6')
        self.read_until('系统尚未验证本地 HTTPS 证书')
        self.assertIn('编译阶段｜后端｜进行中，已用', self.output)
        self.assertIn('编译阶段｜后端｜完成，用时', self.output)
        self.assertIn(f'https://127.0.0.1:{self.port}/client/', self.output)
        self.assertIn(f'https://127.0.0.1:{self.port}/admin/', self.output)
        self.assertIn(f'https://127.0.0.1:{self.port}/api/v1', self.output)
        self.assertNotIn('cloudflared', self.calls.read_text())
        self.assertNotIn('二维码工具', self.output)
        self.assertNotIn('server-origin-tls', self.calls.read_text())
        self.assertFalse(list((self.root / '.runtime').glob('access-qr.*')))
        self.assert_health()
        os.kill(self.process.pid, signal.SIGINT)
        self.read_until(timeout=10)
        self.assert_children_stopped()

    def test_build_failure_reports_elapsed_and_preserves_exit_code(self):
        self.start('private', BACKEND_BUILD_CODE='17')
        self.read_until(timeout=25)
        self.assertEqual(self.process.returncode, 17, self.output)
        self.assertIn('编译阶段｜后端｜失败（退出码 17），用时', self.output)
        self.assertNotIn('server:', self.calls.read_text())

    def test_build_interrupt_reaps_child_and_reports_elapsed(self):
        self.start('private', BACKEND_BUILD_DELAY='25')
        self.read_until('编译阶段｜后端｜进行中，已用')
        building = next(line for line in self.calls.read_text().splitlines() if line.startswith('building:'))
        pid = int(building.split(':')[1])
        os.kill(self.process.pid, signal.SIGTERM)
        self.read_until(timeout=10)
        self.assertEqual(self.process.returncode, 130, self.output)
        self.assertIn('编译阶段｜后端｜已取消，用时', self.output)
        self.assertFalse(self.process_running(pid))
        self.assertNotIn('server:', self.calls.read_text())

    def test_lan_refuses_nonprivate_wifi_address(self):
        self.start('lan', FIXTURE_WIFI_ADDRESS='203.0.113.9')
        self.read_until(timeout=10)
        self.assertNotEqual(self.process.returncode, 0, self.output)
        self.assertIn('没有可用的私网 IPv4', self.output)
        self.assertNotIn('server:', self.calls.read_text())
        self.assertNotIn('tunnel:', self.calls.read_text())

    def test_cancelling_lan_confirmation_preserves_previous_session(self):
        self.start('local')
        self.read_until('地址已生成不等于公网验收')
        previous = self.process
        old_children = self.child_pids()
        self.output = ''
        self.start('lan', initial_input=b'\ncancel\n')
        self.read_until(timeout=10)
        self.assertEqual(self.process.returncode, 130, self.output)
        self.assertEqual(old_children, self.child_pids())
        self.assertIsNone(previous.poll())
        self.assert_health()
        os.kill(previous.pid, signal.SIGINT)
        previous.wait(timeout=10)
        self.assert_children_stopped()


    def test_qr_address_change_replaces_previous_page(self):
        self.start(QR_CHANGE='1')
        self.read_until('fixture-changed.trycloudflare.com/admin/')
        deadline = time.monotonic() + 5
        pages = []
        while time.monotonic() < deadline:
            pages = list((self.root / '.runtime').glob('access-qr.*/index.html'))
            if pages:
                break
            time.sleep(.05)
        self.assertTrue(pages, self.output)
        qr_page = pages[0]
        while 'fixture-changed.trycloudflare.com' not in qr_page.read_text() and time.monotonic() < deadline:
            time.sleep(.05)
        self.assertIn('https://fixture-changed.trycloudflare.com/client/', qr_page.read_text())
        self.assertNotIn('academic-fixture.trycloudflare.com', qr_page.read_text())
        os.kill(self.process.pid, signal.SIGINT)
        self.read_until(timeout=10)
        self.assertEqual(qr_page.read_text(), 'expired')
        self.assert_children_stopped()

    def test_qr_build_failure_keeps_healthy_service(self):
        self.start(QR_BUILD_FAIL='1')
        self.read_until('地址已生成不等于公网验收')
        self.assertIsNone(self.process.poll(), self.output)
        self.assertIn('二维码辅助工具构建失败', self.output)
        self.assertIn('https://academic-fixture.trycloudflare.com/client/', self.output)
        os.kill(self.process.pid, signal.SIGINT)
        self.read_until(timeout=10)
        self.assert_children_stopped()

    def test_qr_failure_keeps_healthy_service(self):
        self.start(QR_GENERATE_FAIL='1')
        self.read_until('地址已生成不等于公网验收')
        self.assertIsNone(self.process.poll(), self.output)
        self.assertIn('二维码未生成', self.output)
        self.assertIn('https://academic-fixture.trycloudflare.com/client/', self.output)
        os.kill(self.process.pid, signal.SIGINT)
        self.read_until(timeout=10)
        self.assert_children_stopped()

    def test_10_quick_child_isolates_environment_parent_retained(self):
        config = self.root / '.runtime/empty-quick.yml'
        config.write_text('{}\n')
        session = self.root / '.runtime/manual-session'
        session.mkdir()
        subprocess.run([str(self.tools / 'server-template'), '-prepare-debug-tls', str(session / 'lan-tls'),
                        '-local-ca-dir', str(self.root / '.runtime/local-https-ca')], env=self.env, check=True)
        prefix = (DEPLOY / MAC_ENTRY).read_text().rsplit('main "$@"', 1)[0]
        script = self.root / 'child-env-fixture.zsh'
        script.write_text(prefix + '''
CLOUDFLARED_EXE="$CLOUDFLARED_BIN"
quick_config="$QUICK_CONFIG"
SESSION_DIR="$FIXTURE_SESSION"
LOCAL_URL=https://127.0.0.1:1
start_isolated_quick_child >/dev/null 2>&1 &
child_pid=$!
wait "$child_pid" || [ "$?" -eq 17 ]
[ "$TUNNEL_NAME" = must-not-reach-cloudflared ] && [ "$TUNNEL_CONFIG" = /not/a/user/file ] && [ "$TUNNEL_TOKEN" = synthetic-test-value ]
''')
        result = subprocess.run(['zsh', str(script)],
                                env={**self.env, 'FIXTURE_TUNNEL_EXIT': '1', 'QUICK_CONFIG': str(config),
                                     'FIXTURE_SESSION': str(session)}, capture_output=True, text=True, timeout=30)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn('tunnel:', self.calls.read_text())
        self.assert_children_stopped()

    def test_restart_stops_previous_session_before_new_service(self):
        self.start()
        self.read_until('地址已生成不等于公网验收')
        previous = self.process
        previous_children = self.child_pids()
        previous_qr = next((self.root / '.runtime').glob('access-qr.*/index.html'))
        config_before = (self.root / '.runtime/config.env').read_bytes()
        trust_root = self.root / '.runtime/local-https-ca/root-ca.pem'
        previous_root = trust_root.read_bytes()
        marker = self.root / 'data/customer-data.txt'
        marker.write_text('retained business data')
        self.output = ''
        self.start()
        self.read_until('地址已生成不等于公网验收', timeout=45)
        previous.wait(timeout=10)
        self.assertIsNone(self.process.poll(), self.output)
        self.wait_until(lambda: all(not self.process_running(pid) for pid in previous_children),
                        'Previous service and tunnel must stop before restart completes')
        self.assertEqual(previous_qr.read_text(), 'expired')
        self.assertEqual(config_before, (self.root / '.runtime/config.env').read_bytes())
        self.assertEqual(previous_root, trust_root.read_bytes())
        self.assertEqual(marker.read_text(), 'retained business data')
        self.assert_health()
        os.kill(self.process.pid, signal.SIGINT)
        self.read_until(timeout=10)
        self.assert_children_stopped()

    # 在真实 PTY 中交接旧相对路径部署，再验证新版跨语言及跨时区重启。
    def test_restart_across_terminal_locales_with_legacy_relative_owner(self):
        entry = self.deploy_root / MAC_ENTRY
        source = entry.read_text()
        canonicalization = '''  local entry
  entry="$(cd "$(dirname -- "$SCRIPT_ENTRY")" && pwd -P)/$(basename -- "$SCRIPT_ENTRY")" || return 1
  if [ "$SCRIPT_ENTRY" != "$entry" ]; then exec /bin/zsh "$entry" "$@"; fi
'''
        self.assertIn(canonicalization, source)
        legacy = source.replace(canonicalization, '', 1)
        legacy = legacy.removesuffix('main "$@"\n')
        # 原版登记继承启动终端的 locale，并保留原始相对 argv。
        legacy += '''lc_identity() { /bin/ps -p "$1" -o lstart= -o args= 2>/dev/null; }
main "$@"
'''
        entry.write_text(legacy)
        self.env.pop('TZ', None)
        self.start(relative_entry=True, LC_ALL='C.UTF-8', NO_COLOR='1')
        self.read_until('地址已生成不等于公网验收')
        previous = self.process
        previous_children = self.child_pids()
        lock = self.root / '.deployment-state/operation-lock'
        recorded = (lock / 'identity').read_text()
        self.assertFalse(recorded.startswith('v2 '), recorded)
        self.assertIn(f' /bin/zsh 部署/{MAC_ENTRY} --standalone', recorded)
        self.assertNotIn(str(entry), recorded)
        self.assert_health()

        replacement = entry.with_suffix('.next')
        replacement.write_text(source)
        replacement.chmod(entry.stat().st_mode & 0o777)
        replacement.replace(entry)
        self.output = ''
        self.start(shortcut=True, LC_ALL='zh_CN.UTF-8', TZ='America/Los_Angeles', NO_COLOR='1')
        self.read_until('地址已生成不等于公网验收', timeout=45)
        previous.wait(timeout=10)
        self.assertIn(f'正在停止上轮部署（PID {previous.pid}）', self.output)
        self.wait_until(lambda: all(not self.process_running(pid) for pid in previous_children),
                        'Previous service and tunnel must exit before the new deployment resumes')
        self.assert_health()

        previous = self.process
        self.assertTrue((lock / 'identity').read_text().startswith('v2 '))
        self.output = ''
        self.start(relative_entry=True, LC_ALL='C', TZ='Pacific/Auckland', NO_COLOR='1')
        self.read_until('地址已生成不等于公网验收', timeout=45)
        previous.wait(timeout=10)
        self.assertIn(f'正在停止上轮部署（PID {previous.pid}）', self.output)
        self.assert_health()
        os.kill(self.process.pid, signal.SIGINT)
        self.read_until(timeout=10)
        self.assert_children_stopped()

    def test_cancel_or_readonly_restart_keeps_previous_service(self):
        self.start()
        self.read_until('地址已生成不等于公网验收')
        previous = self.process
        previous_children = self.child_pids()
        lock_pid = self.root / '.deployment-state/operation-lock/pid'
        before_pid = lock_pid.read_bytes()
        for arg in ('--check', '--plan'):
            result = subprocess.run(['zsh', str(self.deploy_root / MAC_ENTRY), arg],
                                    cwd='/', env=self.env, capture_output=True, text=True, timeout=10)
            self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
            self.assertIsNone(previous.poll())
            self.assert_health()
        self.output = ''
        self.start(FZF_EXIT='130')
        self.read_until(timeout=10)
        self.assertNotEqual(self.process.returncode, 0, self.output)
        self.assertIsNone(previous.poll())
        self.assertEqual(lock_pid.read_bytes(), before_pid)
        self.assertTrue(all(self.process_running(pid) for pid in previous_children))
        self.assert_health()
        os.kill(previous.pid, signal.SIGINT)
        previous.wait(timeout=10)
        self.assert_children_stopped()

    def test_restart_guard_contention_preserves_previous_service(self):
        self.start()
        self.read_until('地址已生成不等于公网验收')
        previous = self.process
        children = self.child_pids()
        lock_pid = self.root / '.deployment-state/operation-lock/pid'
        before_pid = lock_pid.read_bytes()
        restart_guard = self.root / '.deployment-state/restart.guard'
        holder = subprocess.Popen(
            ['zsh', '-c', 'zmodload zsh/system || exit 1; '
             'zsystem flock -f held_fd "$1" || exit 1; '
             'printf "locked\\n"; read -r answer', 'fixture-lock-holder', str(restart_guard)],
            stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
        try:
            ready, _, _ = select.select([holder.stdout], [], [], 5)
            self.assertTrue(ready, 'The fixture must hold the native restart lock')
            self.assertEqual(holder.stdout.readline().strip(), 'locked')
            self.output = ''
            self.start()
            self.read_until(timeout=10)
            self.assertNotEqual(self.process.returncode, 0, self.output)
            self.assertIn('另一入口正在接管旧实例', self.output)
            self.assertIsNone(previous.poll())
            self.assertEqual(lock_pid.read_bytes(), before_pid)
            self.assertEqual(self.child_pids(), children)
            self.assert_health()
        finally:
            holder.terminate()
            holder.communicate(timeout=5)
        os.kill(previous.pid, signal.SIGINT)
        previous.wait(timeout=10)
        self.assert_children_stopped()

    def test_closing_controlling_terminal_stops_session(self):
        self.start(controlling_terminal=True)
        self.read_until('地址已生成不等于公网验收')
        children = self.child_pids()
        qr_page = next((self.root / '.runtime').glob('access-qr.*/index.html'))
        self.close_master()
        self.process.wait(timeout=15)
        self.wait_until(lambda: all(not self.process_running(pid) for pid in children),
                        'Closing the controlling PTY must stop owned service and tunnel')
        self.wait_until(lambda: not (self.root / '.deployment-state/operation-lock').exists(),
                        'Closing the terminal must release the deployment lock')
        self.assertEqual(qr_page.read_text(), 'expired')

    def test_killed_wrapper_is_reaped_by_guard_and_can_restart(self):
        self.start()
        self.read_until('地址已生成不等于公网验收')
        children = self.child_pids()
        qr_page = next((self.root / '.runtime').glob('access-qr.*/index.html'))
        os.kill(self.process.pid, signal.SIGKILL)
        self.process.wait(timeout=5)
        self.wait_until(lambda: all(not self.process_running(pid) for pid in children),
                        'The session guard must reap children when the wrapper is killed')
        self.wait_until(lambda: not (self.root / '.deployment-state/operation-lock').exists(),
                        'The dead wrapper lock must be released after owned children stop')
        self.assertEqual(qr_page.read_text(), 'expired')
        self.close_master()
        self.output = ''
        self.start()
        self.read_until('地址已生成不等于公网验收', timeout=45)
        self.assert_health()
        os.kill(self.process.pid, signal.SIGINT)
        self.read_until(timeout=10)

    def test_dead_terminal_parent_stops_session_without_hangup(self):
        self.start(terminal_parent=True)
        self.read_until('地址已生成不等于公网验收')
        children = self.child_pids()
        qr_page = next((self.root / '.runtime').glob('access-qr.*/index.html'))
        wrapper_pid = int((self.root / '.deployment-state/operation-lock/pid').read_text())
        self.assertNotEqual(wrapper_pid, self.process.pid)
        # 父进程没有控制终端，结束它不会产生PTY关窗信号；仅靠会话守护检测。
        os.kill(self.process.pid, signal.SIGKILL)
        self.process.wait(timeout=5)
        self.wait_until(lambda: not self.process_running(wrapper_pid),
                        'The session guard must stop the wrapper after its terminal parent dies')
        self.wait_until(lambda: all(not self.process_running(pid) for pid in children),
                        'The parent-death fallback must stop owned service and tunnel')
        self.wait_until(lambda: not (self.root / '.deployment-state/operation-lock').exists(),
                        'The parent-death fallback must release the deployment lock')
        self.assertEqual(qr_page.read_text(), 'expired')

    def test_guard_survives_wrapper_kill_during_graceful_cleanup(self):
        self.start(IGNORE_TERM='1')
        self.read_until('地址已生成不等于公网验收')
        children = self.child_pids()
        state = self.root / '.deployment-state/posix'
        session = next((state / 'sessions').iterdir())
        qr_page = next((self.root / '.runtime').glob('access-qr.*/index.html'))
        os.kill(self.process.pid, signal.SIGTERM)
        self.wait_until(lambda: (session / 'stopping').exists(),
                        'Graceful cleanup must announce its stopping phase', timeout=10)
        self.assertIsNone(self.process.poll(), 'Ignored TERM must leave a real cleanup window')
        os.kill(self.process.pid, signal.SIGKILL)
        self.process.wait(timeout=5)
        self.wait_until(lambda: all(not self.process_running(pid) for pid in children),
                        'The guard must survive a wrapper killed during graceful cleanup')
        self.wait_until(lambda: not (self.root / '.deployment-state/operation-lock').exists(),
                        'Interrupted graceful cleanup must still seal resources and unlock')
        self.assertEqual(qr_page.read_text(), 'expired')

    def test_unrelated_or_reused_lock_identity_is_never_stopped(self):
        self.start()
        self.read_until('地址已生成不等于公网验收')
        os.kill(self.process.pid, signal.SIGINT)
        self.read_until(timeout=10)
        self.close_master()
        stranger = subprocess.Popen(['sleep', '60'])
        try:
            identity = subprocess.check_output(['ps', '-p', str(stranger.pid), '-o', 'lstart=', '-o', 'args='], text=True)
            state = self.root / '.deployment-state/posix'
            lock = self.root / '.deployment-state/operation-lock'
            for saved_identity in (identity, 'previous-process-identity\n'):
                with self.subTest(saved_identity_matches=saved_identity == identity):
                    lock.mkdir(exist_ok=True)
                    (lock / 'pid').write_text(str(stranger.pid) + '\n')
                    (lock / 'identity').write_text(saved_identity)
                    (state / 'processes/wrapper.pid').write_text(str(stranger.pid) + '\n')
                    (state / 'processes/wrapper.identity').write_text(saved_identity)
                    self.output = ''
                    self.start()
                    self.read_until(timeout=10)
                    self.assertNotEqual(self.process.returncode, 0, self.output)
                    self.assertIsNone(stranger.poll(), 'An unrelated or reused PID must remain untouched')
                    self.assertEqual((lock / 'identity').read_text(), saved_identity)
                    self.assertEqual(len(self.child_pids()), 2, self.calls.read_text())
                    self.close_master()
        finally:
            stranger.terminate()
            stranger.wait(timeout=5)


if __name__ == '__main__':
    unittest.main(verbosity=2)
