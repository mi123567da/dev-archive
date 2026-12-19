import datetime
import hashlib
import json
import os
import sys
import time
from pathlib import Path

import psutil
import win32api
import win32event
import winerror
from clients import (CLIENTS, catalog, configure, ensure_upstream, native_state,
                     prefs, show_client, spawn, start_client, stop_client, xx_info)
from router import (AI_PORT, LABELS, STATE, TEST_PORT, WEB_PORT, Problem, listening, notify,
                    probe, process_at, ready, request, select, set_tun, settings, start_router,
                    stop_router, wait_for, windows_proxy)
from snapshot import (CORE, FL, FOLDERS, INET, INET_KEYS, MAGPIE, NAMES, ROOT, RUN, XX, XX_EXE,
                      encode, put, read_reg, verified, write_reg)

PYTHONW = Path(sys.executable).with_name('pythonw.exe')
ENTRY = ROOT / 'switcher.py'
BOOT = f'"{PYTHONW}" -B "{ENTRY}" boot'
ORIGINAL_MAGPIE = f'"{MAGPIE}" tray'
LOG = ROOT / '检测记录.log'


def audit(text):
    with LOG.open('a', encoding='utf-8') as stream:
        stream.write(datetime.datetime.now().strftime('%Y-%m-%d %H:%M:%S') + '  ' + text + '\n')


def restore():
    snapshot = verified()
    saved = json.loads(snapshot['registry'])
    stop_router()
    for group in ['Fl', 'Xx']:
        stop_client(group)
    for app, folder in FOLDERS.items():
        for name in NAMES:
            content = snapshot.get(app + '-' + name)
            if content and name != 'cache.db':
                put(folder / name, content)
    for key in [RUN, INET]:
        for name, value in saved[key].items():
            if key == RUN and read_reg(key, name) not in (None, BOOT, value):
                continue
            write_reg(key, name, value)
    notify()
    spawn(XX_EXE)
    if not wait_for(lambda: listening(AI_PORT) and process_at(XX_EXE), 14):
        raise Problem('已恢复配置，请检查 XxYun 启动状态')
    shim = Path(os.environ['LOCALAPPDATA']) / 'agy/bin/agy.ps1'
    if shim.is_file() and hashlib.sha256(shim.read_bytes()).hexdigest() == '9bf3070bdf759e48dd3b7dedf7b76c7638d7be3d3b1725a3a575b6e4a988fbee':
        shim.unlink()
    audit('恢复切换前设置，XxYun 已监听 7892')


def install():
    verified()
    if read_reg(RUN, 'NetSwitch') or read_reg(RUN, 'XxYun') != str(XX_EXE):
        raise Problem('启动项已更改，未重复安装')
    if read_reg(RUN, 'magpie') != ORIGINAL_MAGPIE:
        raise Problem('Magpie 启动项已更改，未覆盖')
    try:
        stop_client('Xx')
        if not wait_for(lambda: not listening(AI_PORT), 5):
            raise Problem('原端口未释放')
        configure('Xx')
        if not native_state('Fl'):
            stop_client('Fl')
            configure('Fl')
        put(STATE, encode({'desktop': 'Yin', 'ai': 'Yin', 'chain': 'Yin', 'tun': True}))
        start_router()
        windows_proxy(True)
        result = probe(AI_PORT, 'Yin')
        set_tun(True)
        desktop = probe(WEB_PORT, 'Yin')
        write_reg(RUN, 'NetSwitch', BOOT)
        write_reg(RUN, 'XxYun', None)
        write_reg(RUN, 'magpie', None)
        audit(f"已切换 YinNet，桌面 {desktop['ip']}，AI {result['ip']}")
        return '已切换到 YinNet'
    except Exception:
        restore()
        raise


def work_env():
    env = os.environ.copy()
    for name in ['HTTP_PROXY', 'HTTPS_PROXY', 'ALL_PROXY']:
        env[name] = 'http://127.0.0.1:' + str(AI_PORT)
    env['NO_PROXY'] = ','.join(dict.fromkeys(['127.0.0.1', 'localhost', '::1', *env.get('NO_PROXY', '').split(',')])).strip(',')
    return env


def owns_listener(executable, port):
    owners = {proc.pid for proc in process_at(executable)}
    return bool(owners) and any(
        entry.status == psutil.CONN_LISTEN and entry.laddr == ('127.0.0.1', port) and entry.pid in owners
        for entry in psutil.net_connections(kind='tcp4'))


def start_gateway():
    if not owns_listener(CORE, AI_PORT) or not listening(AI_PORT):
        raise Problem('AI 专口尚未就绪')
    if not process_at(MAGPIE):
        if not MAGPIE.is_file():
            raise Problem('找不到 Magpie 程序')
        if listening(3425):
            raise Problem('3425 已被其他程序占用')
        spawn(MAGPIE, ['tray'], work_env())
    if not wait_for(lambda: listening(3425) and owns_listener(MAGPIE, 3425), 12):
        raise Problem('Magpie 网关尚未就绪')


def bootstrap():
    state = settings()
    try:
        start_router()
        ensure_upstream(state['ai'])
        select('Work', state['ai'])
        start_gateway()
        if state['desktop'] != state['ai']:
            ensure_upstream(state['desktop'])
        select('Desktop', state['desktop'])
        windows_proxy(state['desktop'] != 'DIRECT')
        set_tun(state['tun'] and state['desktop'] != 'DIRECT')
    except Exception:
        if not ready() and read_reg(INET, 'ProxyServer') == f'127.0.0.1:{WEB_PORT}':
            windows_proxy(False)
        raise
    audit('登录恢复 ' + state['desktop'] + ' / AI ' + state['ai'] + '，7892 与 3425 进程及监听已核对')
    return '已恢复上次网络'


def apply_route(group, route):
    if route not in LABELS or (group == 'Work' and route == 'DIRECT'):
        raise Problem('不支持的线路')
    state = settings()
    start_router()
    ensure_upstream(route)
    previous = request('/proxies/' + group)['now']
    old_tun = request('/configs')['tun']['enable']
    old_proxy = {key: read_reg(INET, key) for key in INET_KEYS}
    testing = route != 'DIRECT'
    if testing:
        select('Check', route)
        result = probe(TEST_PORT, route, True)
    try:
        select(group, route)
        if group == 'Desktop':
            set_tun(route != 'DIRECT' and state['tun'])
            windows_proxy(route != 'DIRECT')
            state['desktop'] = route
            if route.startswith('Yin'):
                state['chain'] = route
        else:
            state['ai'] = route
        if not testing:
            result = probe(0, 'DIRECT')
        put(STATE, encode(state))
    except Exception:
        select(group, previous)
        if group == 'Desktop':
            set_tun(old_tun)
            for key, value in old_proxy.items():
                write_reg(INET, key, value)
            notify()
        raise
    audit(f"{group} {route} 校验通过，{result['ms']} ms")
    return ('桌面' if group == 'Desktop' else 'AI') + '已切换 · ' + LABELS[route] + '  /  ' + result['ip']


def change_client(client, plan_id, node):
    folder, exe, port = CLIENTS[client]
    plan = None
    if client == 'Fl':
        plan = next((item for item in catalog() if item['id'] == plan_id), None)
        if not plan or node not in plan['nodes']:
            raise Problem('未找到所选订阅节点')
    elif plan_id not in ('rule', 'global'):
        raise Problem('请选择 XxYun 模式')
    start_router()
    was_running = native_state(client)
    stop_client(client)
    old = {name: (folder / name).read_bytes() for name in ('database.sqlite', 'shared_preferences.json')}
    try:
        configure(client, plan, node, plan_id)
        start_client(client)
        select('Check', client)
        probe(TEST_PORT, client, True)
        state = settings()
        chained = 'YinF' if client == 'Fl' else 'YinX'
        if chained in (state['ai'], state['desktop']):
            select('Check', chained)
            probe(TEST_PORT, chained, True)
    except Exception:
        stop_client(client)
        for name, content in old.items():
            put(folder / name, content)
        if was_running:
            start_client(client)
        raise
    audit('已切换并验证 ' + client + ' 客户端节点')
    return LABELS[client] + ' 配置已生效，桌面模式不变'


def status():
    state = settings()
    ok = ready()
    enabled = bool(read_reg(INET, 'ProxyEnable'))
    own = read_reg(INET, 'ProxyServer') == f'127.0.0.1:{WEB_PORT}'
    desktop = request('/proxies/Desktop')['now'] if ok else state['desktop']
    ai = request('/proxies/Work')['now'] if ok else state['ai']
    tun = ok and bool(request('/configs')['tun']['enable'])
    healthy = ok and ((enabled and own and desktop != 'DIRECT') or
                      (not enabled and not tun and desktop == 'DIRECT'))
    plans = catalog()
    active = str(prefs(FL)['currentProfileId'])
    current = next((item for item in plans if item['id'] == active), None)
    return {'desktop': desktop, 'ai': ai, 'chain': state['chain'], 'healthy': healthy, 'tun': tun,
            'label': LABELS.get(desktop, desktop), 'aiLabel': LABELS.get(ai, ai),
            'plans': plans, 'plan': active, 'fl': current['name'] if current else '本地订阅',
            'xx': xx_info(), 'mode': prefs(XX)['patchClashConfig']['mode'],
            'xxRunning': native_state('Xx'), 'flRunning': native_state('Fl'),
            'magpie': listening(3425), 'aiReady': ok and listening(AI_PORT)}


def check():
    import concurrent.futures
    state = status()
    if not state['healthy']:
        raise Problem('系统设置已变化，点「修复入口」重新接管')
    desktop = state['desktop']
    with concurrent.futures.ThreadPoolExecutor(2) as pool:
        web = pool.submit(probe, WEB_PORT if desktop != 'DIRECT' else 0, desktop)
        work = pool.submit(probe, AI_PORT, state['ai'])
        web, work = web.result(), work.result()
    text = f"桌面 {web['ip']} · {web['ms']} ms   /   AI {work['ip']} · {work['ms']} ms"
    audit(f"实测桌面 {desktop} HTTP {web['code']}，AI {state['ai']} HTTP {work['code']}")
    return text


def run(args):
    task = args[0]
    if task == 'status':
        return ''
    if task == 'install':
        return install()
    if task == 'rollback':
        if read_reg(RUN, 'NetSwitch') != BOOT:
            raise Problem('当前不由面板接管，未覆盖已有配置')
        restore()
        return '已恢复 XxYun 原始设置'
    if task == 'boot':
        return bootstrap()
    if task in ('desktop', 'ai'):
        return apply_route('Desktop' if task == 'desktop' else 'Work', args[1])
    if task == 'check':
        return check()
    if task == 'agy':
        start_router()
        ensure_upstream(settings()['ai'])
        import subprocess
        subprocess.Popen([str(Path(os.environ['LOCALAPPDATA']) / 'agy/bin/agy.exe')],
                         cwd=Path.home(), env=work_env(), creationflags=subprocess.CREATE_NEW_CONSOLE)
        return '已打开独立 AI 线路的 agy CLI'
    if task == 'open' and args[1] in CLIENTS:
        start_client(args[1])
        show_client(args[1])
        return '已打开 ' + LABELS[args[1]] + '，请选择节点，保留系统代理与 TUN 关闭'
    if task == 'client' and args[1] in CLIENTS:
        return change_client(args[1], args[2], args[3] if len(args) > 3 else '')
    if task == 'repair':
        for name, (folder, exe, port) in CLIENTS.items():
            config = prefs(folder)
            if (config['networkProps']['systemProxy'] or config['patchClashConfig']['tun']['enable']
                    or config['patchClashConfig']['mixed-port'] != port or config['patchClashConfig']['allow-lan']):
                stop_client(name)
                plan = next((item for item in catalog() if item['id'] == str(config['currentProfileId'])), None)
                configure(name, plan=plan)
        bootstrap()
        return check()
    raise Problem('未知操作')


def main():
    mutex = win32event.CreateMutex(None, True, 'Local\\NetSwitch-User-1215')
    if win32api.GetLastError() == winerror.ERROR_ALREADY_EXISTS:
        win32api.CloseHandle(mutex)
        if sys.stdout:
            print(json.dumps({'ok': False, 'message': '已有操作在执行，请稍后再试'}))
        return 1
    args = sys.argv[1:] or ['status']
    result = {}
    try:
        started = time.monotonic()
        message = run(args)
        result = {'ok': True, 'message': message, 'elapsed': round(time.monotonic() - started, 2)}
        if args[0] not in ('boot', 'rollback'):
            result['data'] = status()
        if args[0] in ('desktop', 'ai', 'client', 'check'):
            audit(f"{args[0]} 操作用时 {result['elapsed']} 秒")
    except Exception as error:
        message = str(error) if isinstance(error, Problem) else '操作未完成 · ' + type(error).__name__
        trace = error.__traceback__
        while trace.tb_next:
            trace = trace.tb_next
        audit(args[0] + ' 失败 ' + message + ' ' + Path(trace.tb_frame.f_code.co_filename).name + ':' + str(trace.tb_lineno))
        result = {'ok': False, 'message': message}
    finally:
        win32event.ReleaseMutex(mutex)
        win32api.CloseHandle(mutex)
    if sys.stdout:
        print(json.dumps(result, ensure_ascii=True))
    return 0 if result['ok'] else 1


def login():
    for delay in (0, 2, 5, 10, 20, 30):
        if delay:
            time.sleep(delay)
        if read_reg(RUN, 'NetSwitch') != BOOT:
            return 1
        if main() == 0:
            return 0
    audit('登录恢复重试已用尽，请在切换台点「修复入口」')
    return 1


if __name__ == '__main__':
    sys.exit(login() if sys.argv[1:] == ['boot'] else main())
