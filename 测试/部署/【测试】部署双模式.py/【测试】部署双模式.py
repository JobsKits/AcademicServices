"""Deployment lifecycle checks: fake tools, a disposable loopback service, and a real PTY."""
from pathlib import Path
import hashlib
import http.client
import json
import os
import pty
import re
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
from urllib.parse import quote

ROOT = next(parent for parent in Path(__file__).resolve().parents if (parent / '代码').is_dir() and (parent / '测试').is_dir())
DEPLOY = ROOT / '部署'
MAC_ENTRY = Path('MacOS/【MacOS】部署.command/【MacOS】部署.command')
MAC_SHORTCUT = Path('MacOS/【MacOS】双击部署（快捷入口）.command')


def qr_file_url(path):
    return 'file://' + ''.join(c if '一' <= c <= '鿿' else quote(c) for c in path.resolve().as_posix())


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
            + '\nADMIN_PASSWORD=fixture-admin-password\nDEMO_CUSTOMER_PASSWORD=fixture-customer-password\nDATABASE_URL=postgres://fixture@database.invalid/academic\nCORS_ORIGINS=\n')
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
public = urllib.parse.urlsplit(args[-1]) if args else None
if public and public.hostname in {'academic-fixture.trycloudflare.com', 'fixture-changed.trycloudflare.com'}:
    assert public.path in {'/healthz', '/client/', '/admin/'}, args
    limit = args[args.index('--max-time') + 1]
    assert 0 < float(limit) <= 3
    expected = ['--disable', '--proto', '=https', '--fail', '--silent', '--output', '/dev/null',
                '--max-time', limit, '--write-out', '%{http_code}', args[-1]]
    assert args == expected, args
    assert not any(key in os.environ for key in ('CURL_CA_BUNDLE', 'SSL_CERT_FILE', 'SSL_CERT_DIR'))
    if os.environ.get('FIXTURE_DNS_FAILURE'): sys.exit(6)
    if public.path == '/client/':
        with open(os.environ['CALLS'], 'a') as f: f.write('probe:' + public.hostname + '\\n')
        if os.environ.get('PASS_ON_RECHECK'):
            from pathlib import Path
            logs = Path(os.environ['PASS_ON_RECHECK'])
            if not any('倒计时 0 秒' in p.read_text() for p in logs.glob('deploy-*.log')):
                # 模拟一个超出倒计时才返回的成功响应，不能跳过最终复检。
                import time
                time.sleep(2.2)
        if os.environ.get('PUBLIC_CHECK_FAILED') == '1': sys.exit(60)
        if os.environ.get('FIRST_DOMAIN_FAILED') and public.hostname.startswith('academic-'): sys.exit(60)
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
choices = sys.stdin.read().splitlines()
with open(os.environ['CALLS'], 'a') as f: f.write('fzf:' + json.dumps([os.environ.get('FZF_DEFAULT_OPTS'), os.environ.get('FZF_DEFAULT_OPTS_FILE')]) + '\\n')
mode = os.environ.get('FZF_OUT', 'local')
if any(arg.startswith('--prompt=Tunnel 未就绪') for arg in sys.argv):
    assert not any(k in os.environ for k in ('ADMIN_PASSWORD','DATABASE_URL','JOBS_IM_HOST_CHAT_TOKEN'))
    with open(os.environ['CALLS'], 'a') as f: f.write('recovery:' + ','.join(choices) + '\\n')
    if os.environ.get('FIXTURE_TUNNEL_FZF'):
        sys.stdin.seek(0)
        os.execv(os.environ['FIXTURE_TUNNEL_FZF'], [os.environ['FIXTURE_TUNNEL_FZF'], *sys.argv[1:]])
    if os.environ.get('FIXTURE_RECOVERY_ERROR'): sys.exit(2)
    print(os.environ.get('FIXTURE_RECOVERY_CHOICE', 'local'))
elif any(arg.startswith('--prompt=运行菜单') for arg in sys.argv):
    with open(os.environ['CALLS'], 'a') as f: f.write('runtime-fzf\\n')
    if os.environ.get('FIXTURE_RUNTIME_FZF'):
        # 运行菜单使用真实 PTY 和键位，前置部署继续使用确定性夹具。
        sys.stdin.seek(0)
        os.execv(os.environ['FIXTURE_RUNTIME_FZF'], [os.environ['FIXTURE_RUNTIME_FZF'], *sys.argv[1:]])
    print('result')
elif any(arg.startswith('--prompt=本地调试访问方式') for arg in sys.argv):
    assert choices == ['integration-lan\t局域网 IP（同网真机，默认）',
                       'integration-tunnel\t局域网 IP ＋ 临时 HTTPS 域名（Cloudflare Tunnel）'], choices
    print(mode)
elif mode in ('integration-lan', 'integration-tunnel'):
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
assert sys.argv[sys.argv.index('--protocol') + 1] == 'http2'
host = '192.168.77.42' if os.environ.get('FZF_OUT') == 'integration-tunnel' else '127.0.0.1'
assert sys.argv[sys.argv.index('--url') + 1].startswith('https://' + host + ':')
assert sys.argv[sys.argv.index('--origin-server-name') + 1] == 'localhost'
ca = pathlib.Path(sys.argv[sys.argv.index('--origin-ca-pool') + 1])
assert ca.name == 'root-ca.pem' and ca.read_bytes().startswith(b'-----BEGIN CERTIFICATE-----')
assert '--no-tls-verify' not in sys.argv
assert not any(key.startswith('TUNNEL_') for key in os.environ)
with open(sys.argv[sys.argv.index('--config') + 1]) as config: assert config.read() == '{}\\n'
with open(os.environ['CALLS'], 'a') as f: f.write('tunnel:' + str(os.getpid()) + '\\n')
if os.environ.get('IGNORE_TERM') == '1': signal.signal(signal.SIGTERM, signal.SIG_IGN)
if os.environ.get('NO_URL') != '1':
    previous = pathlib.Path(os.environ['CALLS']).read_text().count('tunnel:')
    host = 'fixture-changed' if previous > 1 and os.environ.get('FIRST_DOMAIN_FAILED') else 'academic-fixture'
    print('https://' + host + '.trycloudflare.com', flush=True)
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
    if os.environ.get('FZF_OUT') in ('integration-lan', 'integration-tunnel'):
        assert sys.argv[sys.argv.index('-lan-ip') + 1] == '192.168.77.42'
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
    if '-lan-ip' in sys.argv: shutil.copyfile(session / 'server.pem', session / 'loopback.pem')
    shutil.copyfile(root_pem, session / 'root-ca.pem')
    request.unlink()
    extensions.unlink()
    sys.exit(0)

is_test = os.environ.get('APP_ENV') == 'debug' or os.environ.get('DEMO_MODE') == '1' or os.environ.get('LAN_DEBUG_HTTPS') == '1'
assert os.environ.get('ACADEMIC_DEPLOYMENT_ADMIN_PREFILL') == ('1' if is_test else '0')
with open(os.environ['CALLS'], 'a') as f: f.write('server:' + str(os.getpid()) + '\\n')
if os.environ.get('APP_ENV') == 'debug':
    assert os.environ['DEMO_MODE'] == '0' and os.environ['PAYMENT_MODE'] == 'manual'
    assert min(len(os.environ[name]) for name in ('ADMIN_PASSWORD', 'DEMO_CUSTOMER_PASSWORD')) >= 12
    assert os.environ['ADMIN_PASSWORD'] != os.environ['DEMO_CUSTOMER_PASSWORD']
    if os.environ.get('ACADEMIC_DEBUG_DATABASE_URL'):
        assert os.environ['DATABASE_URL'] == 'postgres://fixture@debug-database.invalid/academic_debug'
        assert os.environ['ACADEMIC_DEPLOYMENT_STORAGE'] == 'isolated'
        assert 'ACADEMIC_DEBUG_POSTGRES_ROOT' not in os.environ
    else:
        assert 'DATABASE_URL' not in os.environ
        assert os.environ['ACADEMIC_DEPLOYMENT_STORAGE'] == 'registered-isolated'
        assert os.environ['ACADEMIC_DEBUG_POSTGRES_ROOT'] == os.environ['ACADEMIC_FIXTURE_ROOT']
    assert not os.environ['CORS_ORIGINS']
    assert os.environ['LAN_DEBUG_HTTPS'] == '1' and os.environ['LISTEN_ADDR'].startswith('192.168.77.42:')
    assert 'SHOP_PAYMENT_QR' not in os.environ and 'SMTP_HOST' not in os.environ
    assert os.environ['JOBS_IM_BASE_URL'].startswith('https://127.0.0.1:')
    assert os.environ['JOBS_IM_HOST_CHAT_TOKEN'] == 'fixture-token-for-private-debug-service'
    assert os.environ['DATA_DIR'].endswith('/academic')
    assert os.path.basename(os.environ['JOBS_IM_WIDGET_FILE']) == 'JobsIMHostChat.js'
    assert len(os.environ['JOBS_IM_WIDGET_SHA256']) == 64
    with open(os.environ['CALLS'], 'a') as f: f.write('debug-datadir:' + os.environ['DATA_DIR'] + '\\n')
elif os.environ.get('LAN_DEBUG_HTTPS') == '1':
    assert os.environ['APP_ENV'] == 'production' and os.environ['DEMO_MODE'] == '0' and os.environ['PAYMENT_MODE'] == 'mock'
    assert 'LOCAL_DEBUG_PASSWORDS' not in os.environ and not os.environ['CORS_ORIGINS']
    for name in ('ADMIN_PASSWORD', 'DEMO_CUSTOMER_PASSWORD'):
        assert len(os.environ[name]) == 32 and int(os.environ[name], 16)
    assert os.environ['ADMIN_PASSWORD'] != os.environ['DEMO_CUSTOMER_PASSWORD']
    with open(os.environ['CALLS'], 'a') as f: f.write('lan-bind:' + os.environ['LISTEN_ADDR'] + '\\n')
elif os.environ.get('DEMO_MODE') == '1' and os.environ.get('FZF_OUT') == 'local':
    assert os.environ['DATA_DIR'].endswith('/tunnel-demo')
    assert os.environ['DATABASE_URL'] == 'postgres://fixture@debug-database.invalid/academic_debug'
    assert os.environ['ACADEMIC_DEPLOYMENT_STORAGE'] == 'isolated'
    assert all(key not in os.environ for key in ('SHOP_PAYMENT_QR', 'SMTP_HOST'))
    assert len(os.environ['DEMO_CUSTOMER_PASSWORD']) == 36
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
    assert '--terminal-parts' in sys.argv
    assert not any(k in os.environ for k in ('ADMIN_PASSWORD', 'DEMO_CUSTOMER_PASSWORD', 'ACADEMIC_DEBUG_ADMIN_PREFILL_KEY', 'ACADEMIC_DEPLOYMENT_ADMIN_PREFILL'))
    if '--lan-browser' in sys.argv:
        assert all('192.168.77.42' in entry for entry in entries)
    from urllib.parse import quote
    print('file://' + ''.join(c if '一' <= c <= '鿿' else quote(c) for c in (out / 'index.html').resolve().as_posix()))
    if '--ansi' in sys.argv:
        for number, entry in enumerate(entries, 1):
            print(str(number) + '\\t二维码像素-' + entry.split('|')[0])
""")
        self.write_tool('resolver-template', """
import os, re, sys
args=sys.argv[1:]
# 依赖更新有独立测试。这里不以伪造的候选打断部署和运行菜单的回归。
if '--module-report' in args: sys.exit(0)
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
                    'ACADEMIC_DEBUG_DATABASE_URL': 'postgres://fixture@debug-database.invalid/academic_debug',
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
            if env.get('FIXTURE_RUNTIME_FZF') or env.get('FIXTURE_TUNNEL_FZF'):
                setup += 'termios.tcsetwinsize(0, (40, 132)); '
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

    def wait_for_qr_page(self):
        runtime = self.root / '.runtime'
        self.wait_until(lambda: any(runtime.glob('access-qr.*/index.html')),
                        '启动后的独立二维码阅读文件尚未生成')
        return next(runtime.glob('access-qr.*/index.html'))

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

    def install_jobsim_fixture(self, with_service=False, *, automatic=False):
        fixture_root = Path(self.temp.name).resolve()
        repo = fixture_root / ('JobsIM/JobsIMKits' if automatic else '组件副本 (独立)')
        widget = repo / 'Web/JobsIMHostChat.js'
        for filename in ('Web/JobsIMHostChat.js', 'Web/DirectChat.js', 'Web/ChatRoom.js',
                         'Flutter/JobsIMHostChat/pubspec.yaml',
                         'Flutter/JobsIMHostChat/lib/jobsim_direct_chat.dart',
                         'Flutter/JobsIMHostChat/lib/jobsim_chat_room.dart'):
            resource = repo / filename
            resource.parent.mkdir(parents=True, exist_ok=True)
            resource.write_text('// fixture\n')
        (repo / 'jobsim-kits.json').write_text(json.dumps({
            'schema': 'jobsim-kits-v1', 'webSHA256': hashlib.sha256(widget.read_bytes()).hexdigest(),
        }))
        if not with_service and not automatic:
            return repo
        self.write_tool('jobsim-template', """
import http.server, json, os, pathlib, ssl, subprocess, sys

assert sys.argv[1:4] == ['host-run', '--yes', '--state']
assert all(key not in os.environ for key in ('APP_ENV', 'DATABASE_URL', 'ADMIN_PASSWORD', 'DEMO_CUSTOMER_PASSWORD',
                                          'ACADEMIC_DEBUG_DATABASE_URL', 'ACADEMIC_DEBUG_POSTGRES_ROOT',
                                          'ACADEMIC_DEBUG_ADMIN_PREFILL_KEY'))
state = pathlib.Path(sys.argv[4])
assert not any(state.iterdir())
if os.environ.get('JOBSIM_LAUNCH_FIXTURE') == '1':
    assert all(key not in os.environ for key in ('JOBS_IM_HTTPS_PORT', 'JOBS_IM_NATS_URL', 'JOBS_IM_NATS_TOKEN_FILE'))
    with open(os.environ['CALLS'], 'a') as calls: calls.write('jobsim-worker:' + str(os.getpid()) + '\\n')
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
        self.send_response(200 if self.path == '/api/bootstrap' else 404)
        self.send_header('Content-Type', 'application/json')
        self.end_headers()
        self.wfile.write(b'{"deploymentId":"fixture-debug-host"}')


with http.server.ThreadingHTTPServer(('127.0.0.1', 0), Handler) as server:
    context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    context.load_cert_chain(ca, key)
    server.socket = context.wrap_socket(server.socket, server_side=True)
    receipt = state / 'host-chat-ready.json'
    draft = state / 'receipt.next'
    with draft.open('w') as output:
        json.dump({'url': f'https://127.0.0.1:{server.server_port}', 'caFile': str(ca), 'bearer': token, 'deploymentId': 'fixture-debug-host'}, output)
    draft.chmod(0o600)
    draft.rename(receipt)
    server.serve_forever(poll_interval=.1)
""")
        if automatic:
            checkout = repo.parent
            module = checkout / '代码/项目代码/后端/Go/go.mod'
            module.parent.mkdir(parents=True)
            module.write_text('module jobsim.fixture\n')
            launcher = checkout / '部署/MacOS/【MacOS】部署.command/【MacOS】部署.command'
            launcher.parent.mkdir(parents=True)
            launcher.write_text('#!/bin/zsh\nexec ' + shlex.quote(str(self.tools / 'jobsim-template')) + ' "$@"\n')
            launcher.chmod(0o755)
            return repo
        state = Path(self.temp.name).resolve() / 'JobsIM independent state'
        state.mkdir(mode=0o700)
        self.jobsim_process = subprocess.Popen(
            [str(self.tools / 'jobsim-template'), 'host-run', '--yes', '--state', str(state)],
            stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        self.addCleanup(self.jobsim_process.wait, 5)
        self.addCleanup(self.jobsim_process.terminate)
        self.jobsim_ready = state / 'host-chat-ready.json'
        self.wait_until(self.jobsim_ready.is_file, 'The independent TLS fixture did not publish readiness')
        return repo

    def test_jobsim_empty_and_invalid_paths_retry_before_accepting_valid_project(self):
        jobsim = self.install_jobsim_fixture().resolve()
        widget = jobsim / 'Web/JobsIMHostChat.js'
        widget_source = widget.read_bytes()
        widget.unlink()
        legacy_widget = jobsim / '代码/项目代码/前端/Web/Public/JobsIMHostChat.js'
        legacy_widget.parent.mkdir(parents=True)
        legacy_widget.write_text('// stale legacy copy\n')
        before = (self.root / '.runtime/config.env').read_bytes()
        prompt = '请输入或拖入JobsIMKits组件文件夹。'
        self.start(standalone=False, initial_input=b'\n', NO_COLOR='1')
        self.read_until(prompt, timeout=10)
        os.write(self.master, b'\n')
        self.read_until(prompt, timeout=10, occurrences=2)
        self.assertRegex(self.output, prompt + r'\r?\n')
        os.write(self.master, (str(self.code_root.parent) + '\n').encode())
        self.read_until(prompt, timeout=10, occurrences=3)
        self.assertIsNone(self.process.poll(), self.output)
        self.assertIn('请选择学术服务项目之外的 JobsIMKits 组件目录', self.output)
        self.assertNotIn('已识别 JobsIMKits', self.output)
        self.assertEqual(self.calls.read_text(), '')
        self.assertEqual((self.root / '.runtime/config.env').read_bytes(), before)
        self.assertFalse((self.root / '.deployment-state').exists())

        os.write(self.master, (shlex.quote(str(jobsim)) + '\n').encode())
        self.read_until(prompt, timeout=10, occurrences=4)
        self.assertIn('JobsIMKits 组件缺失或含符号链接：' + str(widget), self.output)
        widget.write_bytes(widget_source)
        os.write(self.master, (shlex.quote(str(jobsim)) + '\n').encode())
        self.read_until('部署前数据库归零', timeout=10)
        self.assertIn('已识别 JobsIMKits：' + str(jobsim), self.output)
        os.write(self.master, b'\x04')
        self.read_until(timeout=10)
        self.assertEqual(self.process.returncode, 130, self.output)
        self.assertEqual(self.calls.read_text(), '')
        self.assertEqual((self.root / '.runtime/config.env').read_bytes(), before)
        self.assertFalse((self.root / '.deployment-state').exists())

    def test_jobsim_path_retry_keeps_eof_and_interrupt_cancellation(self):
        before = (self.root / '.runtime/config.env').read_bytes()
        prompt = '请输入或拖入JobsIMKits组件文件夹。'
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

    def test_jobsim_directory_aliases_resolve_before_kit_verification(self):
        kits = self.install_jobsim_fixture().resolve()
        shortcuts = Path(self.temp.name).resolve() / '模拟桌面 有空格'
        shortcuts.mkdir()
        alias = shortcuts / "JobsIMKits 替身 '目录'"
        nested = shortcuts / '指向替身的替身'
        academic = shortcuts / '指向学术项目'
        file_alias = shortcuts / '指向普通文件'
        missing = shortcuts / '将被移除的目录'
        missing.mkdir()
        broken = shortcuts / '已失效的替身'
        symlink = shortcuts / '目录符号链接'
        symlink.symlink_to(kits, target_is_directory=True)
        cycle = shortcuts / '循环链接'
        cycle.symlink_to(cycle.name)
        targets = ((kits, alias), (alias, nested), (self.code_root.parent.parent, academic),
                   (kits / 'Web/JobsIMHostChat.js', file_alias), (missing, broken))
        subprocess.run(['/usr/bin/osascript', '-l', 'JavaScript', '-',
                        *(str(path) for pair in targets for path in pair)], check=True, text=True, input='''
ObjC.import('Foundation');
function run(argv) {
    for (let index = 0; index < argv.length; index += 2) {
        const source = $.NSURL.fileURLWithPath(argv[index]);
        const alias = $.NSURL.fileURLWithPath(argv[index + 1]);
        const data = source.bookmarkDataWithOptionsIncludingResourceValuesForKeysRelativeToURLError(
            $.NSURLBookmarkCreationSuitableForBookmarkFile, $(), $(), undefined);
        if (!$.NSURL.writeBookmarkDataToURLOptionsError(data, alias, 0, undefined)) {
            throw new Error('Could not create Finder alias fixture');
        }
    }
}
''')
        missing.rmdir()
        prompt = '请输入或拖入JobsIMKits组件文件夹。'
        before = (self.root / '.runtime/config.env').read_bytes()
        for selection in (alias, nested, symlink):
            with self.subTest(selection=selection.name):
                self.output = ''
                self.start(standalone=False, controlling_terminal=True, initial_input=b'\n', NO_COLOR='1')
                self.read_until(prompt, timeout=10)
                if selection == alias:
                    for number, invalid in enumerate((broken, file_alias, cycle, academic), 2):
                        os.write(self.master, (shlex.quote(str(invalid)) + '\n').encode())
                        self.read_until(prompt, timeout=10, occurrences=number)
                        self.assertNotIn('已识别 JobsIMKits', self.output)
                    self.assertIn('找不到可用的目录', self.output)
                    self.assertIn('请选择学术服务项目之外的 JobsIMKits 组件目录', self.output)
                path_input = str(selection) if selection == alias else shlex.quote(str(selection))
                os.write(self.master, (path_input + '\n').encode())
                self.read_until('部署前数据库归零', timeout=10)
                self.assertIn('已识别 JobsIMKits：' + str(kits), self.output)
                os.write(self.master, b'\x04')
                self.read_until(timeout=10)
                self.assertEqual(self.process.returncode, 130, self.output)
                self.assertEqual((self.root / '.runtime/config.env').read_bytes(), before)
                self.assertFalse((self.root / '.deployment-state').exists())
                self.close_master()

    def test_jobsim_empty_mode_result_reports_cancellation_before_takeover(self):
        jobsim = self.install_jobsim_fixture()
        state = self.root / '.deployment-state'
        state.mkdir()
        self.start('', standalone=False, initial_input=b'\n', NO_COLOR='1')
        self.read_until('请输入或拖入JobsIMKits组件文件夹。', timeout=10)
        os.write(self.master, (shlex.quote(str(jobsim)) + '\n').encode())
        self.read_until('未选定部署方式，已取消本次部署。', timeout=10)
        self.read_until(timeout=10)
        self.assertEqual(self.process.returncode, 130, self.output)
        self.assertIn('已识别 JobsIMKits', self.output)
        self.assertNotIn('build', self.calls.read_text())
        self.assertEqual(list(state.iterdir()), [])
        self.assertFalse((self.root / '.runtime/logs').exists())

    def test_jobsim_online_rejects_non_https_before_build(self):
        jobsim = self.install_jobsim_fixture()
        initial_input = ('\n' + str(jobsim) + '\n\n').encode()
        self.start('online', standalone=False, initial_input=initial_input, JOBS_IM_BASE_URL='http://127.0.0.1:8443')
        self.read_until(timeout=10)
        self.assertNotEqual(self.process.returncode, 0, self.output)
        self.assertIn('请输入有效的 JobsIM HTTPS 根地址', self.output)
        self.assertNotIn('build', self.calls.read_text())
        self.assertEqual(self.child_pids(), [])

    def test_jobsim_debug_independent_tls_and_guard_reap_on_wrapper_death(self):
        jobsim = self.install_jobsim_fixture(with_service=True)
        temporary = Path(self.temp.name) / 'private states'
        temporary.mkdir()
        before = (self.root / '.runtime/config.env').read_bytes()
        initial_input = ('\n' + shlex.quote(str(jobsim)) + '\n\n\n').encode()
        self.start('integration-lan', standalone=False, initial_input=initial_input,
                   TMPDIR=str(temporary), ACADEMIC_DEBUG_PORT=str(self.port), ACADEMIC_JOBSIM_READY_FILE=str(self.jobsim_ready))
        self.read_until(f'https://192.168.77.42:{self.port}/api/v1')
        self.assertIn('连接独立 JobsIM 调试实例', self.output)
        self.assertIn('已识别 JobsIMKits', self.output)
        self.assert_role_blocks(self.output, 12)
        self.assertNotIn('fixture-token-for-private-debug-service', self.output)
        self.assertNotIn('tunnel:', self.calls.read_text())
        self.assertEqual((self.root / '.runtime/config.env').read_bytes(), before)
        self.assertFalse((self.root / 'data').exists())
        children = self.child_pids()
        self.assertEqual(len(children), 1)
        self.assert_health()
        os.kill(self.process.pid, signal.SIGKILL)
        self.process.wait(timeout=5)
        self.wait_until(lambda: all(not self.process_running(pid) for pid in children),
                        'The Academic session guard must stop only the Academic process')
        self.wait_until(lambda: not (self.root / '.deployment-state/operation-lock').exists(),
                        'Verified process cleanup must release the Academic deployment lock')
        self.assertIsNone(self.jobsim_process.poll(), 'The independent JobsIM fixture must remain running')

    def test_jobsim_debug_launches_owned_instance_from_one_component_selection(self):
        jobsim = self.install_jobsim_fixture(automatic=True)
        copied_kits = Path(self.temp.name) / '复制后的组件包'
        shutil.copytree(jobsim, copied_kits)
        temporary = Path(self.temp.name) / 'private states'
        temporary.mkdir()
        initial_input = ('\n' + shlex.quote(str(copied_kits)) + '\n\n\n').encode()
        self.start('integration-lan', standalone=False, initial_input=initial_input,
                   JOBSIM_LAUNCH_FIXTURE='1', TMPDIR=str(temporary), ACADEMIC_DEBUG_PORT=str(self.port),
                   ACADEMIC_DEBUG_DATABASE_URL='', DATABASE_URL='postgres://fixture@unrelated.invalid/jobsim',
                   ACADEMIC_FIXTURE_ROOT=str(self.root.resolve()),
                   JOBS_IM_HTTPS_PORT='9443', JOBS_IM_NATS_URL='nats://127.0.0.1:4222', JOBS_IM_NATS_TOKEN_FILE='/fixture/other-token')
        self.read_until(f'https://192.168.77.42:{self.port}/api/v1')
        self.assertNotIn('请输入或拖入已启动的 JobsIM', self.output)
        self.assertNotIn('专用调试 PostgreSQL', self.output)
        self.assertIn('正在启动本轮 JobsIM 宿主调试实例', self.output)
        self.assertIn('连接独立 JobsIM 调试实例', self.output)
        self.assert_role_blocks(self.output, 12)
        qr_url = qr_file_url(self.wait_for_qr_page())
        self.assertIn(qr_url, self.output)
        debug_log, = (path for path in (self.root / '.runtime/logs').glob('deploy-*.log') if path.name.count('.') == 1)
        self.assertEqual(debug_log.stat().st_mode & 0o777, 0o600)
        saved_output = debug_log.read_text()
        self.assert_role_blocks(saved_output, 12)
        self.assertIn(qr_url, saved_output)
        self.assertNotIn('\x1b', saved_output)
        self.assertNotIn('fixture-token-for-private-debug-service', self.output)
        self.assert_health()
        children = self.child_pids()
        self.assertEqual(len(children), 2, self.calls.read_text())
        jobsim_log = next((self.root / '.runtime/logs').glob('*.jobsim.log'))
        self.assertEqual(jobsim_log.stat().st_mode & 0o777, 0o600)
        os.kill(self.process.pid, signal.SIGKILL)
        self.process.wait(timeout=5)
        self.wait_until(lambda: all(not self.process_running(pid) for pid in children),
                        'The session guard must stop the owned JobsIM and Academic processes')
        self.wait_until(lambda: not (self.root / '.deployment-state/operation-lock').exists(),
                        'The session guard must release the Academic deployment lock')

    def test_jobsim_debug_without_matching_checkout_stops_without_second_path_prompt(self):
        jobsim = self.install_jobsim_fixture()
        (self.root / '.deployment-state').mkdir()
        initial_input = ('\n' + shlex.quote(str(jobsim)) + '\n\n').encode()
        self.start('integration-lan', standalone=False, initial_input=initial_input)
        self.read_until()
        self.assertNotEqual(self.process.returncode, 0, self.output)
        self.assertIn('找不到与已选组件匹配的 JobsIM 部署入口', self.output)
        self.assertNotIn('请输入或拖入已启动的 JobsIM', self.output)
        self.assertNotIn('build', self.calls.read_text())

    def test_02_cancel_empty_unknown_multiline_and_failure(self):
        for mode, code in [('', '0'), ('unexpected', '0'), ('local\nserver', '0'), ('local', '130'), ('local', '2')]:
            with self.subTest(mode=mode, code=code):
                self.start(mode, FZF_EXIT=code)
                self.read_until()
                self.assertNotEqual(self.process.returncode, 0, self.output)
                self.assertNotIn('build', self.calls.read_text())
                self.assertFalse((self.root / 'data').exists())
                self.close_master(); self.process = None; self.output = ''

    def assert_role_blocks(self, output, length, *, color=False):
        lines = output.splitlines()
        for label, account in [('付款人', 'customer'), ('协调人员', 'admin')]:
            prefix, reset = ('\x1b[32m', '\x1b[0m') if color else ('', '')
            title = f'{prefix}【{label}】{reset}'
            self.assertEqual(lines.count(title), 1, label)
            index = lines.index(title)
            self.assertEqual(lines[index + 1], f'{prefix}账户：{account}{reset}')
            password = rf'{re.escape(prefix)}密码：[0-9a-f]{{{length}}}{re.escape(reset)}'
            self.assertTrue(re.fullmatch(password, lines[index + 2]), f'{label}密码格式不正确')

    def test_tunnel_menu_tickets_are_scoped_to_each_page(self):
        # 只调用实际页面选择逻辑，票据请求与浏览器均由本地夹具接收。
        source = (self.deploy_root / MAC_ENTRY).read_text()
        def function(name):
            start = source.index(name + '() {')
            return source[start:source.index('\n}', start) + 2]
        self.write_tool('issue-fixture', """
import json, os, sys
args = sys.argv[1:]
if '--request' not in args:
    assert args[-1] in ('https://fixture.invalid/client/', 'https://fixture.invalid/admin/')
    sys.exit(0)
assert sys.stdin.read().strip() == 'header = "Authorization: Bearer ' + 'c'*64 + '"'
assert 'X-Academic-Admin-Origin: https://fixture.invalid' in args
assert 'c'*64 not in ' '.join(args)
route = args[-1].removeprefix('https://127.0.0.1:8180/api/v1/deployment/')
assert route in ('customer-prefill/issue', 'admin-prefill/issue')
value = 'a' if route.startswith('admin') else 'b'
print(json.dumps({'ticket': 'bad' if os.getenv('BAD_TICKET') else value * 64}))
""")
        self.write_tool('browser-fixture', """
import os, sys
assert sys.argv[1:] == ['-'] and not os.environ.get('ACADEMIC_DEBUG_ADMIN_PREFILL_KEY')
action = sys.stdin.read().strip()
for route, account, value in [('client', 'customer', 'b'), ('admin', 'admin', 'a')]:
    if action == f'open location "https://fixture.invalid/{route}/#academic-{account}={value * 64}"':
        with open(os.environ['CALLS'], 'a') as log: log.write(route + '\\n')
        sys.exit(0)
sys.exit(1)
""")
        opener = function('open_academic_page').replace('/usr/bin/curl', 'issue-fixture')
        opener = opener.replace('/usr/bin/osascript', 'browser-fixture')
        run = '\n'.join([
            'set -eu; setopt PIPE_FAIL',
            function('clear_deployment_browser_environment'), opener,
            'open_deployment_target() { print -r -- "$2" >> "$CALLS"; }',
            'open_academic_page https://fixture.invalid client',
            'open_academic_page https://fixture.invalid admin',
            'BAD_TICKET=1 open_academic_page https://fixture.invalid client',
            'open_academic_page https://127.0.0.1:8180 admin',
            'unset ACADEMIC_DEBUG_ADMIN_PREFILL_KEY',
            'open_academic_page https://fixture.invalid client',
        ])
        env = {**self.env, 'LOCAL_URL': 'https://127.0.0.1:8180', 'SESSION_DIR': self.temp.name,
               'ACADEMIC_DEBUG_ADMIN_PREFILL_KEY': 'c' * 64}
        result = subprocess.run(['/bin/zsh', '-fc', run], capture_output=True, env=env, timeout=10)
        self.assertEqual(result.returncode, 0)
        self.assertEqual(result.stdout + result.stderr, b'')
        self.assertEqual(self.calls.read_text().splitlines(), [
            'client', 'admin', 'https://fixture.invalid/client/', 'https://127.0.0.1:8180/admin/',
            'https://fixture.invalid/client/',
        ])

    def assert_result_order(self, *markers):
        offset = 0
        for marker in markers:
            found = self.output.find(marker, offset)
            self.assertGreaterEqual(found, 0, f'缺失或顺序错误的部署结果 {marker}')
            offset = found + len(marker)

    def test_03_local_health_then_url_and_interrupt_cleanup(self):
        self.start(controlling_terminal=True, reuse_terminal_style=True)
        notice = '关闭此运行终端，服务将结束'
        self.read_until('#entry-2')
        self.assert_result_order('/client/', '二维码像素-用户端', '#entry-1', '/admin/', '二维码像素-管理端', '#entry-2')
        self.assertEqual(self.output.count(notice), 1, self.output)
        self.assertEqual(self.output.count('\x1b[1;31m' + notice + '\x1b[0m'), 1, self.output)
        main_log = next(p for p in (self.root / '.runtime/logs').glob('deploy-*.log') if not p.name.endswith(('.server.log', '.tunnel.log')))
        self.wait_until(lambda: 'https://academic-fixture.trycloudflare.com/admin/' in main_log.read_text(),
                        '二维码展示后未写入部署结论')
        logged = main_log.read_text()
        self.assertEqual(logged.count(notice), 1)
        self.assertNotIn('二维码像素', logged)
        self.assertNotIn('\x1b', logged)
        for label, route in [('用户端', 'client'), ('管理端', 'admin')]:
            address = f'https://academic-fixture.trycloudflare.com/{route}/'
            self.assertEqual(self.output.count(address), 1, self.output)
            self.assertEqual(logged.count(address), 1, logged)
            self.assertIn(f'\x1b[1;33m{label}\x1b[0m', self.output)
            self.assertIn(f'\x1b[32;4m{address}\x1b[0m', self.output)
        calls = self.calls.read_text()
        self.assertIn('fzf:["", ""]', calls)
        qr_page = self.wait_for_qr_page()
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

    def test_joint_tunnel_uses_https_without_publishing_the_independent_jobsim(self):
        jobsim = self.install_jobsim_fixture(with_service=True)
        temporary = Path(self.temp.name) / 'private states'
        temporary.mkdir()
        initial_input = ('\n' + shlex.quote(str(jobsim)) + '\n\n\n\n').encode()
        self.start('integration-tunnel', standalone=False, initial_input=initial_input,
                   TMPDIR=str(temporary), ACADEMIC_DEBUG_PORT=str(self.port), ACADEMIC_JOBSIM_READY_FILE=str(self.jobsim_ready))
        self.read_until('https://academic-fixture.trycloudflare.com/admin/')
        self.assertIn('连接独立 JobsIM 调试实例', self.output)
        self.assertIn('无需导入本机 CA', self.output)
        self.assertNotIn(f'https://192.168.77.42:{self.port}', self.output)
        self.assertNotIn('本机浏览器｜用户端', self.output)
        self.assertEqual(self.output.count('关闭此运行终端，服务将结束'), 1)
        self.assertNotIn(f'https://192.168.77.42:{self.port}/client/', self.output)
        self.assertNotIn('fixture-token-for-private-debug-service', self.output)
        self.assert_health()
        os.kill(self.process.pid, signal.SIGINT)
        self.read_until(timeout=10)
        self.assert_children_stopped()
        self.assertIsNone(self.jobsim_process.poll())

    def test_joint_tunnel_failure_keeps_lan_https(self):
        lib = self.code_root / '前端/移动端/Flutter/lib'
        lib.mkdir(parents=True)
        for name in ('main.dart', 'main_coordinator.dart'):
            (lib / name).touch()
        jobsim = self.install_jobsim_fixture(with_service=True)
        temporary = Path(self.temp.name) / 'private states'
        temporary.mkdir()
        initial_input = ('\n' + shlex.quote(str(jobsim)) + '\n\n\n\n').encode()
        self.start('integration-tunnel', standalone=False, initial_input=initial_input,
                   controlling_terminal=True, reuse_terminal_style=True,
                   TMPDIR=str(temporary), ACADEMIC_DEBUG_PORT=str(self.port), ACADEMIC_JOBSIM_READY_FILE=str(self.jobsim_ready),
                   NO_URL='1', FIXTURE_TUNNEL_EXIT='1')
        address = f'https://192.168.77.42:{self.port}'
        self.read_until(address + '/api/v1')
        self.assertIn('保留本轮局域网 HTTPS', self.output)
        for route in ('client', 'admin'):
            self.assertIn(f'https://127.0.0.1:{self.port}/{route}/', self.output)
        menu = next(line for line in self.calls.read_text().splitlines() if line.startswith('recovery:'))
        self.assertNotIn('继续等待', menu)
        self.assertIn('退回局域网部署', menu)
        self.assertNotIn('https://academic-fixture.trycloudflare.com/client/', self.output)
        self.assertNotIn(f'{address}/client/', self.output)
        self.assertIn('已确认退回局域网部署', self.output)
        self.assertEqual(self.output.count('关闭此运行终端，服务将结束'), 1)
        self.assert_role_blocks(self.output, 16, color=True)
        qr_page = self.wait_for_qr_page()
        for number in (1, 2):
            self.assertIn('\x1b[32;4m' + qr_file_url(qr_page) + f'#entry-{number}\x1b[0m', self.output)
        self.assert_result_order('本机浏览器｜用户端', '/client/', '【付款人】', '二维码像素-用户端',
                                 '#entry-1', '付款人端｜flutter run', '本机浏览器｜管理端', '/admin/',
                                 '【协调人员】', '二维码像素-管理端', '#entry-2', '协调人员端｜flutter run')
        self.assertIn(f'用户端|{address}/client/', qr_page.read_text())
        self.assert_health()
        os.kill(self.process.pid, signal.SIGINT)
        self.read_until(timeout=10)
        self.assert_children_stopped()
        self.assertIsNone(self.jobsim_process.poll())

    def test_04_occupied_non_http_port_never_published(self):
        with socket.socket() as occupied:
            occupied.bind(('127.0.0.1', self.port)); occupied.listen()
            self.start(); self.read_until()
            self.assertNotEqual(self.process.returncode, 0)
            self.assertIn('端口已有', self.output)
            self.assertNotIn('server:', self.calls.read_text())
            self.assertNotIn('tunnel:', self.calls.read_text())

    def test_05_untrusted_public_route_needs_explicit_local_choice(self):
        self.start(PUBLIC_CHECK_FAILED='1', TUNNEL_START_TIMEOUT='2', controlling_terminal=True)
        self.read_until('已确认退回本机部署')
        self.read_until('仅本机／模拟器｜API_BASE_URL')
        self.assertIn('Tunnel 公网 HTTPS 健康检查超时', self.output)
        self.assertIn('倒计时 0 秒，正在重试当前隧道', self.output)
        self.assertIn('/client/，curl 60', self.output)
        self.assertGreaterEqual(self.calls.read_text().count('probe:'), 2)
        self.assertNotIn('https://academic-fixture.trycloudflare.com/client/', self.output)
        self.assert_health()
        os.kill(self.process.pid, signal.SIGINT)
        self.read_until(timeout=10)
        self.assert_children_stopped()

    @unittest.skipUnless(shutil.which('fzf'), '需要本机 fzf')
    def test_tunnel_wait_and_restart_use_one_backend(self):
        jobsim = self.install_jobsim_fixture(with_service=True)
        temporary = Path(self.temp.name) / 'private states'
        temporary.mkdir()
        self.start('integration-tunnel', standalone=False, controlling_terminal=True, reuse_terminal_style=True,
                   initial_input=('\n' + shlex.quote(str(jobsim)) + '\n\n\n\n').encode(),
                   TMPDIR=str(temporary), ACADEMIC_DEBUG_PORT=str(self.port),
                   ACADEMIC_JOBSIM_READY_FILE=str(self.jobsim_ready), TUNNEL_START_TIMEOUT='2',
                   FIXTURE_TUNNEL_FZF=shutil.which('fzf'), FIRST_DOMAIN_FAILED='1')
        self.read_until('Ctrl+C 停止服务', timeout=30)
        self.assertRegex(self.output, r'剩余 +2 秒')
        self.assertRegex(self.output, r'剩余 +1 秒')
        self.assertIn('重试未通过', self.output)
        before = self.child_pids()
        self.assertEqual(len(before), 2)
        os.write(self.master, b'\r')
        self.read_until('重试未通过', timeout=10, occurrences=2)
        self.wait_until(lambda: self.calls.read_text().count('recovery:') == 2, '未再次询问穿透恢复方式')
        self.assertEqual(before, self.child_pids())
        self.assert_health()
        self.read_until('Ctrl+C 停止服务', occurrences=2, timeout=5)
        os.write(self.master, b'\x1b[B\r')
        self.read_until('https://fixture-changed.trycloudflare.com/admin/', timeout=15)
        self.assertNotIn('academic-fixture.trycloudflare.com/client/', self.output)
        self.assertEqual(self.calls.read_text().count('server:'), 1)
        self.assertEqual(self.calls.read_text().count('tunnel:'), 2)
        self.assertFalse(self.process_running(before[-1]))
        self.assert_health()
        os.kill(self.process.pid, signal.SIGINT)
        self.read_until(timeout=10)
        self.assert_children_stopped()

    def test_final_probe_can_publish_without_restarting_tunnel(self):
        self.start(TUNNEL_START_TIMEOUT='2', controlling_terminal=True,
                   PASS_ON_RECHECK=str(self.root / '.runtime/logs'))
        self.read_until('https://academic-fixture.trycloudflare.com/admin/', timeout=30)
        self.assertIn('倒计时 0 秒', self.output)
        self.assertNotIn('recovery:', self.calls.read_text())
        self.assertGreaterEqual(self.calls.read_text().count('probe:'), 2)
        self.assertEqual(self.calls.read_text().count('tunnel:'), 1)
        os.kill(self.process.pid, signal.SIGINT)
        self.read_until(timeout=10)
        self.assert_children_stopped()

    @unittest.skipUnless(shutil.which('fzf'), '需要本机 fzf')
    def test_tunnel_recovery_without_domain_returns_to_lan(self):
        jobsim = self.install_jobsim_fixture(with_service=True)
        self.start('integration-tunnel', standalone=False, controlling_terminal=True, reuse_terminal_style=True,
                   initial_input=('\n' + shlex.quote(str(jobsim)) + '\n\n\n\n').encode(),
                   ACADEMIC_DEBUG_PORT=str(self.port), ACADEMIC_JOBSIM_READY_FILE=str(self.jobsim_ready),
                   TUNNEL_START_TIMEOUT='2', FIXTURE_TUNNEL_FZF=shutil.which('fzf'), NO_URL='1')
        self.read_until('Ctrl+C 停止服务', timeout=30)
        self.assertIn('尚未收到临时域名', self.output)
        os.write(self.master, b'\x1b[B\x1b[B\r')
        self.read_until(f'https://192.168.77.42:{self.port}/api/v1', timeout=12)
        self.assertIn('本机浏览器｜用户端', self.output)
        self.assertIn(f'https://127.0.0.1:{self.port}/admin/', self.output)
        self.assertNotIn('127.0.0.1', self.wait_for_qr_page().read_text())
        self.assertEqual(self.calls.read_text().count('server:'), 1)
        self.assertFalse(self.process_running(self.child_pids()[-1]))
        self.assert_health()
        os.kill(self.process.pid, signal.SIGINT)
        self.read_until(timeout=10)
        self.assert_children_stopped()

    def assert_cancelled_without_fallback(self):
        self.read_until(timeout=25)
        self.assertEqual(self.process.returncode, 130, self.output)
        self.assertIn('未确认回退', self.output)
        for text in ('已确认退回', '保留本轮局域网', '保留本轮本机', '本机浏览器｜', '同一 Wi-Fi 真机入口',
                     '仅本机／模拟器｜API_BASE_URL', 'https://192.168.77.42:', '本地二维码页面'):
            self.assertNotIn(text, self.output)
        self.assert_children_stopped()
        self.assertFalse((self.root / '.deployment-state/operation-lock').exists())

    def test_06_tunnel_exit_without_control_tty_cancels(self):
        self.start(NO_URL='1', FIXTURE_TUNNEL_EXIT='1')
        self.assert_cancelled_without_fallback()

    def test_tunnel_fzf_failure_does_not_authorize_fallback(self):
        self.start(controlling_terminal=True, NO_URL='1', FIXTURE_TUNNEL_EXIT='1', FIXTURE_RECOVERY_ERROR='1')
        self.assert_cancelled_without_fallback()
        self.assertIn('recovery:retry', self.calls.read_text())

    @unittest.skipUnless(shutil.which('fzf'), '需要本机 fzf')
    def test_joint_tunnel_esc_after_second_wait_does_not_publish_lan(self):
        jobsim = self.install_jobsim_fixture(with_service=True)
        self.start('integration-tunnel', standalone=False, controlling_terminal=True, reuse_terminal_style=True,
                   initial_input=('\n' + shlex.quote(str(jobsim)) + '\n\n\n\n').encode(),
                   ACADEMIC_DEBUG_PORT=str(self.port), ACADEMIC_JOBSIM_READY_FILE=str(self.jobsim_ready),
                   TUNNEL_START_TIMEOUT='2', FIXTURE_TUNNEL_FZF=shutil.which('fzf'), FIXTURE_DNS_FAILURE='1')
        self.read_until('Ctrl+C 停止服务', timeout=30)
        self.assertIn('curl 6，HTTP 000（本机 DNS 尚未解析临时域名）', self.output)
        os.write(self.master, b'\r')
        self.read_until('Ctrl+C 停止服务', occurrences=2, timeout=10)
        os.write(self.master, b'\x1b')
        self.assert_cancelled_without_fallback()
        self.assertIsNone(self.jobsim_process.poll())

    def test_missing_connector_and_ambiguous_choice_cancel(self):
        entry = self.deploy_root / MAC_ENTRY
        entry.write_text(entry.read_text().replace('prepare_tunnel_dependency() {',
                                                   "prepare_tunnel_dependency() { CLOUDFLARED_EXE=''; return 0;"))
        self.start(controlling_terminal=True, FIXTURE_RECOVERY_CHOICE='local\nretry')
        self.assert_cancelled_without_fallback()
        self.assertIn('recovery:cancel', self.calls.read_text())
        self.assertNotIn('server:', self.calls.read_text())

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
        self.read_until('https://academic-fixture.trycloudflare.com/admin/')
        os.kill(self.process.pid, signal.SIGHUP)
        self.read_until(timeout=30)
        self.assertEqual(self.process.returncode, 130, self.output)
        self.assert_children_stopped()

    def test_08_ignored_term_has_bounded_cleanup(self):
        # 等待地址完整输出后再测退出，避免信号落在启动展示尚未结束时。
        self.start(IGNORE_TERM='1'); self.read_until('https://academic-fixture.trycloudflare.com/admin/')
        began = time.monotonic(); os.kill(self.process.pid, signal.SIGTERM)
        self.read_until(timeout=10)
        self.assertLess(time.monotonic() - began, 9)
        self.assert_children_stopped()

    def test_09_server_mode_never_starts_tunnel(self):
        self.start('server', ACADEMIC_DEPLOYMENT_ADMIN_PREFILL='1')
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

    def test_lan_without_admin_has_only_client_qr(self):
        (self.root / 'admin-web/index.html').unlink()
        self.start('lan')
        self.read_until(f'https://192.168.77.42:{self.port}/api/v1')
        self.assert_result_order('/client/', '#entry-1', '管理端页面尚未构建')
        self.assertNotIn('#entry-2', self.output)
        self.assertNotIn('【协调人员】', self.output)
        self.assertNotIn('管理端|', self.wait_for_qr_page().read_text())
        os.kill(self.process.pid, signal.SIGHUP)
        self.read_until(timeout=10)
        self.assert_children_stopped()

    def test_lan_only_shows_real_port_and_leaves_config_unchanged(self):
        config = self.root / '.runtime/config.env'
        config_before = config.read_bytes()
        address = f'https://192.168.77.42:{self.port}'
        self.start('lan')
        self.read_until(address + '/api/v1')
        self.assert_result_order('/client/', '【付款人】', '#entry-1', '/admin/', '【协调人员】', '#entry-2')
        self.assert_role_blocks(self.output, 32)
        self.assertNotIn('fixture-admin-password', self.output)
        self.assertNotIn('fixture-customer-password', self.output)
        for log in (self.root / '.runtime/logs').glob('deploy-*.log'):
            self.assertNotRegex(log.read_text(), r'【(付款人|协调人员)】|密码：[0-9a-f]{32}')
        self.assertIn(f'https://127.0.0.1:{self.port}/client/', self.output)
        self.assertIn(f'https://127.0.0.1:{self.port}/admin/', self.output)
        self.assertNotIn(address + '/client/', self.output)
        self.assertIn('手机扫码｜用户端', self.output)
        self.assertIn(f'lan-bind:192.168.77.42:{self.port}', self.calls.read_text())
        self.assertNotIn('tunnel:', self.calls.read_text())
        self.assertNotIn('cloudflared', self.calls.read_text())
        qr = self.wait_for_qr_page()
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
        self.start('private', controlling_terminal=True, reuse_terminal_style=True, BACKEND_BUILD_DELAY='6')
        self.read_until('系统尚未验证本地 HTTPS 证书')
        self.assertIn('编译阶段｜后端｜进行中，已用', self.output)
        frames = [part.split('\r')[0] for part in self.output.split('\r\x1b[2K') if part.startswith('编译阶段｜后端｜进行中')]
        self.assertGreater(len(frames), 4)
        self.assertEqual(''.join(row[-1] for row in frames[:4]), '|/-\\')
        self.assertFalse(any('\n' in frame for frame in frames))
        self.assertIn('\r\x1b[2K', self.output)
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

    def test_runtime_menu_returns_then_reopens_without_restarting_backend(self):
        real_fzf = shutil.which('fzf')
        if not real_fzf:
            self.skipTest('未找到本机 fzf，无法验证真实按键')
        (self.root / 'client-web').mkdir()
        (self.root / 'client-web/index.html').write_text('<title>用户端测试页</title>')
        self.start('private', controlling_terminal=True, reuse_terminal_style=True,
                   initial_input=b'\n\n', FIXTURE_RUNTIME_FZF=real_fzf)
        menu_header = '回车执行；Esc／←'
        self.read_until(menu_header)
        self.assert_health()
        child_pids = self.child_pids()
        os.write(self.master, b'\x1b')
        paused = '服务运行中。按回车重新打开运行菜单，Ctrl+C 停止本轮服务。'
        self.read_until(paused, timeout=8)
        self.assert_health()
        self.assertEqual(self.child_pids(), child_pids)
        shown = self.output.count(menu_header)
        os.write(self.master, b'\n')
        self.read_until(menu_header, timeout=8, occurrences=shown + 1)
        self.assertEqual(self.calls.read_text().splitlines().count('runtime-fzf'), 2)
        self.assert_health()
        os.write(self.master, b'\x1b[D')
        self.read_until(paused, timeout=8, occurrences=2)
        self.assert_health()
        shown = self.output.count(menu_header)
        os.write(self.master, b'\n')
        self.read_until(menu_header, timeout=8, occurrences=shown + 1)
        os.write(self.master, b'\x03')
        self.read_until(timeout=10)
        self.assertEqual(self.process.returncode, 130, self.output)
        self.assert_children_stopped()

    def test_build_failure_reports_elapsed_and_preserves_exit_code(self):
        self.start('private', BACKEND_BUILD_CODE='17')
        self.read_until(timeout=25)
        self.assertEqual(self.process.returncode, 17, self.output)
        self.assertIn('编译阶段｜后端｜失败（退出码 17），用时', self.output)
        self.assertNotIn('server:', self.calls.read_text())

    def test_build_interrupt_reaps_child_and_reports_elapsed(self):
        self.start('private', controlling_terminal=True, reuse_terminal_style=True, BACKEND_BUILD_DELAY='25')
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
        self.read_until('https://academic-fixture.trycloudflare.com/admin/')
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
        self.read_until('https://academic-fixture.trycloudflare.com/admin/')
        self.assertIsNone(self.process.poll(), self.output)
        self.assertIn('二维码辅助工具构建失败', self.output)
        self.assertIn('https://academic-fixture.trycloudflare.com/client/', self.output)
        os.kill(self.process.pid, signal.SIGINT)
        self.read_until(timeout=10)
        self.assert_children_stopped()

    def test_qr_failure_keeps_healthy_service(self):
        self.start(QR_GENERATE_FAIL='1')
        self.read_until('https://academic-fixture.trycloudflare.com/client/')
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
        self.read_until('https://academic-fixture.trycloudflare.com/admin/')
        previous = self.process
        previous_children = self.child_pids()
        previous_qr = self.wait_for_qr_page()
        config_before = (self.root / '.runtime/config.env').read_bytes()
        trust_root = self.root / '.runtime/local-https-ca/root-ca.pem'
        previous_root = trust_root.read_bytes()
        marker = self.root / 'data/customer-data.txt'
        marker.write_text('retained business data')
        self.output = ''
        self.start()
        self.read_until('https://academic-fixture.trycloudflare.com/admin/', timeout=45)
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
        self.read_until('https://academic-fixture.trycloudflare.com/admin/')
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
        self.read_until('https://academic-fixture.trycloudflare.com/admin/', timeout=45)
        previous.wait(timeout=10)
        self.assertIn(f'正在停止上轮部署（PID {previous.pid}）', self.output)
        self.wait_until(lambda: all(not self.process_running(pid) for pid in previous_children),
                        'Previous service and tunnel must exit before the new deployment resumes')
        self.assert_health()

        previous = self.process
        self.assertTrue((lock / 'identity').read_text().startswith('v2 '))
        self.output = ''
        self.start(relative_entry=True, LC_ALL='C', TZ='Pacific/Auckland', NO_COLOR='1')
        self.read_until('https://academic-fixture.trycloudflare.com/admin/', timeout=45)
        previous.wait(timeout=10)
        self.assertIn(f'正在停止上轮部署（PID {previous.pid}）', self.output)
        self.assert_health()
        os.kill(self.process.pid, signal.SIGINT)
        self.read_until(timeout=10)
        self.assert_children_stopped()

    def test_cancel_or_readonly_restart_keeps_previous_service(self):
        self.start()
        self.read_until('https://academic-fixture.trycloudflare.com/admin/')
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
        self.read_until('https://academic-fixture.trycloudflare.com/admin/')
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
        self.read_until('https://academic-fixture.trycloudflare.com/admin/')
        children = self.child_pids()
        qr_page = self.wait_for_qr_page()
        self.close_master()
        self.process.wait(timeout=15)
        self.wait_until(lambda: all(not self.process_running(pid) for pid in children),
                        'Closing the controlling PTY must stop owned service and tunnel')
        self.wait_until(lambda: not (self.root / '.deployment-state/operation-lock').exists(),
                        'Closing the terminal must release the deployment lock')
        self.assertEqual(qr_page.read_text(), 'expired')

    def test_killed_wrapper_is_reaped_by_guard_and_can_restart(self):
        self.start()
        self.read_until('https://academic-fixture.trycloudflare.com/admin/')
        children = self.child_pids()
        qr_page = self.wait_for_qr_page()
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
        self.read_until('https://academic-fixture.trycloudflare.com/admin/', timeout=45)
        self.assert_health()
        os.kill(self.process.pid, signal.SIGINT)
        self.read_until(timeout=10)

    def test_dead_terminal_parent_stops_session_without_hangup(self):
        self.start(terminal_parent=True)
        self.read_until('https://academic-fixture.trycloudflare.com/admin/')
        children = self.child_pids()
        qr_page = self.wait_for_qr_page()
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
        self.read_until('https://academic-fixture.trycloudflare.com/admin/')
        children = self.child_pids()
        state = self.root / '.deployment-state/posix'
        session = next((state / 'sessions').iterdir())
        qr_page = self.wait_for_qr_page()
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
        self.read_until('https://academic-fixture.trycloudflare.com/admin/')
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
