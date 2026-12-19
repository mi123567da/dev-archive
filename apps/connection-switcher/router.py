import concurrent.futures
import ctypes
import hashlib
import http.client
import ipaddress
import json
import os
import re
import secrets
import socket
import subprocess
import time
from pathlib import Path
from urllib.parse import quote

import psutil
import win32api
import win32con
import win32security
import yaml
from snapshot import CORE, FL, INET, WORK, decrypt, encode, protect, put, read_reg, verified, write_reg

AI_PORT = 7892
WEB_PORT = 17890
XX_PORT = 17892
FL_PORT = 7890
TEST_PORT = 17893
API_PORT = 18659
YIN_IP = os.environ.get('ROUTE_IP', '')
ROUTE_PROFILE = FL / 'profiles' / os.environ.get('ROUTE_PROFILE_FILENAME', 'local.yaml')
SECRET = WORK / 'control.dpapi'
STATE = WORK / 'selection.json'
LABELS = {'Yin': 'YinNet', 'Xx': 'XxYun', 'Fl': 'FlClash', 'DIRECT': '关闭直连',
          'YinX': 'XxYun → YinNet', 'YinF': 'FlClash → YinNet'}
NO_WINDOW = subprocess.CREATE_NO_WINDOW


class Problem(Exception):
    pass


def wait_for(check, timeout=6):
    deadline = time.monotonic() + timeout
    while True:
        if check():
            return True
        if time.monotonic() >= deadline:
            return False
        time.sleep(.12)


def listening(port):
    with socket.socket() as sock:
        sock.settimeout(.25)
        return sock.connect_ex(('127.0.0.1', port)) == 0


def process_at(path):
    result = []
    for process in psutil.process_iter(['name', 'exe']):
        if str(process.info['name']).lower() == path.name.lower() and Path(process.info['exe'] or '.') == path:
            result.append(process)
    return result


def mine():
    for process in process_at(CORE):
        try:
            if str(WORK) in process.cmdline():
                return process
        except psutil.Error:
            pass
    return None


def settings():
    if STATE.is_file():
        return json.loads(STATE.read_bytes())
    return {'desktop': 'Yin', 'ai': 'Yin', 'chain': 'Yin', 'tun': True}


def request(path, method='GET', data=None):
    if not SECRET.is_file():
        raise Problem('网络核心未就绪')
    connection = http.client.HTTPConnection('127.0.0.1', API_PORT, timeout=3)
    try:
        connection.request(method, path, encode(data) if data is not None else None,
                           headers={'Authorization': 'Bearer ' + decrypt(SECRET).decode(),
                                    'Content-Type': 'application/json'})
        response = connection.getresponse()
        body = response.read()
        if response.status not in (200, 204):
            raise Problem('本地核心拒绝切换，请检查端口')
        return json.loads(body) if body else {}
    finally:
        connection.close()


def ready():
    try:
        return listening(API_PORT) and bool(request('/version').get('version'))
    except (OSError, Problem, http.client.HTTPException):
        return False


def make_config(token, testing=False):
    if hashlib.sha256(ROUTE_PROFILE.read_bytes()).hexdigest() != os.environ.get('ROUTE_PROFILE_SHA256', '').strip().lower():
        raise Problem('YinNet 源文件已变化，请先核对节点')
    node = yaml.load(ROUTE_PROFILE.read_bytes(), Loader=yaml.CSafeLoader)['proxies'][0]
    if not node.get('tls') or node.get('skip-cert-verify') or node['server'] != os.environ.get('ROUTE_SERVER', 'relay.example.invalid'):
        raise Problem('YinNet 证书配置不符合预期')
    rule_file = WORK / 'native-rules.json'
    if not rule_file.exists():
        original = yaml.load(verified()['FlClash-config.yaml'], Loader=yaml.CSafeLoader)['rules']
        put(rule_file, encode([rule for rule in original if rule.endswith(',DIRECT') and not rule.startswith('GEOIP,')]))
    local = json.loads(rule_file.read_bytes())
    upstreams = [{'name': key, 'type': 'socks5', 'server': '127.0.0.1', 'port': port, 'udp': True}
                 for key, port in [('Xx', XX_PORT), ('Fl', FL_PORT)]]
    proxies = [dict(node, name='Yin'), *upstreams,
               {**node, 'name': 'YinX', 'dialer-proxy': 'Xx'},
               {**node, 'name': 'YinF', 'dialer-proxy': 'Fl'}]
    inbound = [{'name': name, 'type': 'mixed', 'listen': '127.0.0.1', 'port': port, 'proxy': group}
               for name, port, group in [('work', 17891 if testing else AI_PORT, 'Work'), ('check', TEST_PORT, 'Check')]]
    # A hard-wired listener proxy bypasses all process rules. Keep Work as its default.
    inbound[0].pop('proxy')
    rules = ['IN-NAME,check,Check',
             'AND,((PROCESS-NAME,agy.exe),(DOMAIN-SUFFIX,googleapis.com)),Agy',
             'AND,((PROCESS-NAME-REGEX,^agy[.]exe[.][0-9]+[.]old$),(DOMAIN-SUFFIX,googleapis.com)),Agy',
             'IN-NAME,work,Work',
             'PROCESS-NAME,XxYunCore.exe,DIRECT', 'PROCESS-NAME,FlClashCore.exe,DIRECT',
             'PROCESS-NAME,verge-mihomo.exe,DIRECT', 'DOMAIN,localhost,DIRECT',
             'IP-CIDR,127.0.0.0/8,DIRECT,no-resolve', 'IP-CIDR6,::1/128,DIRECT,no-resolve',
             'GEOIP,LAN,DIRECT,no-resolve']
    rules.extend('PROCESS-NAME,' + name + ',Work' for name in
                 ['magpie.exe', 'magpie-bun.exe', 'agy.exe', 'codex.exe', 'omp.exe'])
    rules.extend(['DOMAIN,play.googleapis.com,REJECT', *local, 'GEOIP,CN,DIRECT', 'MATCH,Desktop'])
    return {
        'mixed-port': WEB_PORT, 'allow-lan': False, 'bind-address': '127.0.0.1',
        'log-level': 'silent', 'mode': 'rule', 'ipv6': False, 'find-process-mode': 'always',
        'external-controller': '127.0.0.1:' + str(API_PORT), 'secret': token,
        'profile': {'store-selected': False, 'store-fake-ip': False},
        'dns': {'enable': True, 'ipv6': False, 'enhanced-mode': 'fake-ip',
                'nameserver': ['223.5.5.5', '119.29.29.29'],
                'fake-ip-filter': ['localhost', '+.lan', '+.local', os.environ.get('ROUTE_SERVER', 'relay.example.invalid')]},
        'tun': {'enable': False, 'device': 'NetSwitch', 'stack': 'mixed', 'auto-route': True,
                'auto-detect-interface': True, 'dns-hijack': ['any:53']},
        'proxies': proxies, 'listeners': inbound,
        'proxy-groups': [{'name': name, 'type': 'select',
                          'proxies': [key for key in LABELS if name != 'Work' or key != 'DIRECT']}
                         for name in ['Desktop', 'Work', 'Check']] + [
            {'name': 'Agy', 'type': 'select', 'proxies': ['Work', 'Xx']}],
        'rules': rules
    }


def select(group, target):
    if target not in LABELS or group not in ('Desktop', 'Work', 'Check'):
        raise Problem('未识别的线路')
    # Use the already running XxYun upstream for agy only on the YinX route.
    if group == 'Work' and 'Agy' in request('/proxies')['proxies']:
        agy = 'Xx' if target == 'YinX' else 'Work'
        if request('/proxies/Agy')['now'] != agy:
            request('/proxies/Agy', 'PUT', {'name': agy})
            if request('/proxies/Agy')['now'] != agy:
                raise Problem('agy 分流回读不一致')
    path = '/proxies/' + quote(group)
    if request(path)['now'] != target:
        request(path, 'PUT', {'name': target})
        if request(path)['now'] != target:
            raise Problem('线路回读不一致')


def stop_router():
    process = mine()
    if process:
        if ready():
            set_tun(False)
        process.terminate()
        process.wait(timeout=6)


def start_router(testing=False):
    if mine() and ready():
        return
    for port in [WEB_PORT, 17891 if testing else AI_PORT, TEST_PORT, API_PORT]:
        if listening(port):
            raise Problem('本地端口 ' + str(port) + ' 被占用，未强制结束其他程序')
    token = secrets.token_urlsafe(36)
    put(SECRET, protect(token.encode()))
    file = WORK / 'startup.json'
    args = [str(CORE), '-d', str(WORK), '-f', str(file)]
    content = encode(make_config(token, testing))
    process = None
    try:
        put(file, content)
        if subprocess.run(args + ['-t'], capture_output=True, timeout=8, creationflags=NO_WINDOW).returncode:
            raise Problem('Mihomo 未通过配置校验')
        process = subprocess.Popen(args, creationflags=NO_WINDOW, cwd=WORK, stdin=subprocess.DEVNULL,
                                   stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        if not wait_for(lambda: ready() and listening(WEB_PORT) and listening(TEST_PORT)
                        and listening(17891 if testing else AI_PORT)):
            raise Problem('Mihomo 端口未就绪')
        state = settings()
        select('Work', state['ai'])
        select('Desktop', state['desktop'])
    except Exception:
        if process and process.poll() is None:
            process.terminate()
        raise
    finally:
        file.unlink(missing_ok=True)


def set_tun(enable):
    current = request('/configs')['tun']['enable']
    if current == bool(enable):
        return current
    enabled = False
    if enable:
        core = mine()
        try:
            handle = win32api.OpenProcess(0x1000, False, core.pid)
            token = win32security.OpenProcessToken(handle, win32con.TOKEN_QUERY)
            enabled = bool(win32security.GetTokenInformation(token, win32security.TokenElevation))
        except (win32api.error, AttributeError):
            enabled = bool(ctypes.windll.shell32.IsUserAnAdmin())
    if current != enabled:
        request('/configs', 'PATCH', {'tun': {'enable': enabled}})
        if not wait_for(lambda: request('/configs')['tun']['enable'] == enabled, 4):
            raise Problem('虚拟网卡未完成切换')
    return enabled


def notify():
    for option in (39, 37):
        ctypes.windll.wininet.InternetSetOptionW(None, option, None, 0)


def windows_proxy(enable):
    if enable and read_reg(INET, 'AutoConfigURL'):
        raise Problem('检测到外部 PAC，未覆盖系统配置')
    if enable:
        write_reg(INET, 'ProxyServer', f'127.0.0.1:{WEB_PORT}')
    write_reg(INET, 'ProxyEnable', int(enable))
    notify()
    if bool(read_reg(INET, 'ProxyEnable')) != enable:
        raise Problem('Windows 代理回读失败')


def fetch(url, port, timeout=7):
    started = time.monotonic()
    args = ['curl.exe', '-q', '--silent', '--max-time', str(timeout), '--connect-timeout', '4',
            '--max-filesize', '32768', '--noproxy', '' if port else '*',
            '--proxy', f'http://127.0.0.1:{port}' if port else '',
            '-w', '\n%{http_code}', url]
    result = subprocess.run(args, capture_output=True, timeout=timeout + 2, creationflags=NO_WINDOW)
    body, _, code = result.stdout.rpartition(b'\n')
    return body, code.decode('ascii', 'ignore'), round(1000 * (time.monotonic() - started))


def probe(port, destination, quick=False):
    if destination == 'DIRECT':
        _, code, duration = fetch('https://www.baidu.com/robots.txt', 0)
        if code not in ('200', '301', '302'):
            raise Problem('直连检测未通过')
        return {'ip': '本地网络', 'ms': duration, 'code': code}
    urls = ['https://www.cloudflare.com/cdn-cgi/trace', 'https://api.ipify.org']
    if not quick:
        urls.append('https://www.google.com/generate_204')
    results = []
    with concurrent.futures.ThreadPoolExecutor(len(urls)) as pool:
        futures = [pool.submit(fetch, url, port) for url in urls]
        for task in concurrent.futures.as_completed(futures):
            body, code, elapsed = task.result()
            if code == '204':
                results.append(('', elapsed, code))
            if code != '200':
                continue
            match = re.search(rb'(?m)^(?:ip=)?([0-9.]{7,15})\s*$', body)
            if match:
                try:
                    address = str(ipaddress.IPv4Address(match[1].decode()))
                except ValueError:
                    continue
                results.append((address, elapsed, code))
    ips = [row for row in results if row[0]]
    if not ips:
        raise Problem(LABELS[destination] + ' 未取得出口 IP，请换节点或重试')
    if destination.startswith('Yin') and not all(entry[0] == YIN_IP for entry in ips):
        raise Problem('出口与预期不符，未通过 YinNet 校验')
    address, duration, status = next((row for row in ips if row[0] == YIN_IP), ips[0])
    return {'ip': address, 'ms': duration, 'code': '204' if any(row[2] == '204' for row in results) else status}
