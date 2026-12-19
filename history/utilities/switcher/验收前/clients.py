import os
import json
import re
import sqlite3
import subprocess
import time

import psutil
import win32con
import win32gui
import win32process
import yaml

from router import FL_PORT, XX_PORT, NO_WINDOW, Problem, listening, process_at, ready, settings, wait_for, windows_proxy
from snapshot import FL, FL_EXE, XX, XX_EXE, encode, put

CLIENTS = {'Fl': (FL, FL_EXE, FL_PORT), 'Xx': (XX, XX_EXE, XX_PORT)}
DEFAULT_SUB = os.environ.get('ROUTE_DEFAULT_SUB', 'disabled-default_sub')
PAID_SUB = os.environ.get('ROUTE_PAID_SUB', 'disabled-paid_sub')


def db(folder, write=False):
    file = folder / 'database.sqlite'
    return sqlite3.connect(file.as_uri() + ('?mode=rw' if write else '?mode=ro'), uri=True, timeout=2)


def prefs(folder):
    return json.loads(json.loads((folder / 'shared_preferences.json').read_bytes())['flutter.config'])


def safe_name(value):
    return isinstance(value, str) and 0 < len(value) <= 55 and not re.search(
        r'(?i)://|@|[a-z0-9_-]{23,}|\d{7,}|订阅|官网|剩余|流量|到期|重置|有效期|联系客服|公告|更新地址|用户群|[\r\n]', value)


def quota(info):
    try:
        data = json.loads(info)
        remaining = (data['total'] - data['upload'] - data['download']) / 2 ** 30
        return '已到期' if 0 < data['expire'] < time.time() else f'余 {max(0, remaining):.2f} GB'
    except (KeyError, ValueError, TypeError):
        return '暂无用量'


def catalog():
    with db(FL) as database:
        rows = database.execute('select id,label,selected_map,subscription_info from profiles').fetchall()
    plans = []
    for number, label, selections, info in rows:
        key = str(number)
        if key not in (DEFAULT_SUB, PAID_SUB, os.environ.get('ROUTE_EXTRA_SUB', 'disabled-extra_sub')):
            continue
        path = FL / 'profiles' / (key + '.yaml')
        if not path.is_file():
            continue
        try:
            config = yaml.load(path.read_bytes(), Loader=yaml.CSafeLoader)
            nodes = [item['name'] for item in config['proxies'] if safe_name(item.get('name'))]
        except (ValueError, KeyError, TypeError, yaml.YAMLError):
            continue
        if not nodes:
            continue
        chosen = json.loads(selections or '{}')
        candidates = [chosen.get('GLOBAL', ''), *chosen.values()]
        preferred = next((value for value in candidates if value in nodes), None)
        if not preferred:
            preferred = next((value.removeprefix('链式-') for value in candidates
                              if value.removeprefix('链式-') in nodes), nodes[0])
        plans.append({'id': key, 'name': label if safe_name(label) else '本地订阅', 'quota': quota(info),
                      'nodes': nodes, 'selected': preferred})
    return sorted(plans, key=lambda item: item['id'] != DEFAULT_SUB)


def xx_info():
    with db(XX) as database:
        row = database.execute('select selected_map,subscription_info from profiles where id=999999').fetchone()
    if not row:
        return '客户端内选节点'
    selected = json.loads(row[0] or '{}')
    key = 'GLOBAL' if prefs(XX)['patchClashConfig']['mode'] == 'global' else 'xxyun'
    name = selected.get(key)
    return (name if safe_name(name) else '客户端内选节点') + '  ·  ' + quota(row[1])


def native_state(client):
    folder, exe, port = CLIENTS[client]
    return bool(process_at(exe.with_name(exe.stem + 'Core.exe'))) and listening(port)


def stop_client(client):
    folder, exe, port = CLIENTS[client]
    core = exe.with_name(exe.stem + 'Core.exe')
    for process in process_at(exe):
        try:
            process.terminate()
            process.wait(4)
        except psutil.NoSuchProcess:
            pass
    if not wait_for(lambda: not process_at(core), 1.5):
        for process in process_at(core):
            try:
                process.terminate()
                process.wait(5)
            except psutil.NoSuchProcess:
                pass
    if not wait_for(lambda: not process_at(core) and not process_at(exe), 3):
        raise Problem('客户端仍在运行，未写入配置')


def configure(client, plan=None, node=None, mode=None):
    folder, exe, port = CLIENTS[client]
    if process_at(exe) or process_at(exe.with_name(exe.stem + 'Core.exe')):
        raise Problem('需要先退出对应客户端')
    file = folder / 'shared_preferences.json'
    data = json.loads(file.read_bytes())
    config = json.loads(data['flutter.config'])
    config['appSettingProps'].update(autoRun=True, autoLaunch=False, silentLaunch=True)
    config['networkProps'].update(systemProxy=False, autoSetSystemDns=False)
    config['vpnProps'].update(enable=False, systemProxy=False)
    patch = config['patchClashConfig']
    patch['mixed-port'] = port
    patch['allow-lan'] = False
    patch['tun']['enable'] = False
    patch['dns']['listen'] = ''
    if client == 'Fl':
        if not plan:
            plan = next(item for item in catalog() if item['id'] == DEFAULT_SUB)
        choice = node or plan['selected']
        if choice not in plan['nodes']:
            raise Problem('该节点已不在本机订阅中')
        config['currentProfileId'] = int(plan['id'])
        patch['mode'] = 'global'
        with db(folder, True) as database:
            row = database.execute('select selected_map from profiles where id=?', (int(plan['id']),)).fetchone()
            selected = json.loads(row[0] or '{}')
            selected['GLOBAL'] = choice
            database.execute('update profiles set selected_map=? where id=?',
                             (json.dumps(selected, ensure_ascii=False), int(plan['id'])))
    elif mode in ('global', 'rule'):
        patch['mode'] = mode
    data['flutter.config'] = json.dumps(config, ensure_ascii=False, separators=(',', ':'))
    put(file, encode(data))


def show_client(client):
    folder, exe, port = CLIENTS[client]
    ids = {proc.pid for proc in process_at(exe)}
    windows = []
    def match(hwnd, items):
        if win32process.GetWindowThreadProcessId(hwnd)[1] in ids:
            if win32gui.GetClassName(hwnd) == 'FLUTTER_RUNNER_WIN32_WINDOW' or win32gui.GetWindowText(hwnd).lower() == exe.stem.lower():
                items.append(hwnd)
        return True
    win32gui.EnumWindows(match, windows)
    if not windows:
        raise Problem('请在系统托盘打开 ' + exe.stem)
    window = windows[0]
    win32gui.ShowWindow(window, win32con.SW_RESTORE)
    win32gui.ShowWindow(window, win32con.SW_SHOW)
    if not wait_for(lambda: win32gui.IsWindowVisible(window) and not win32gui.IsIconic(window), 2):
        raise Problem('窗口未能显示，请从系统托盘打开 ' + exe.stem)
    try:
        win32gui.SetForegroundWindow(window)
    except Exception:
        win32gui.FlashWindow(window, True)


def spawn(exe, args=(), env=None):
    return subprocess.Popen([str(exe), *args], cwd=exe.parent, creationflags=NO_WINDOW, env=env,
                            stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


def start_client(client):
    folder, exe, port = CLIENTS[client]
    config = prefs(folder)
    patch = config['patchClashConfig']
    if patch['mixed-port'] != port or patch['tun']['enable'] or config['networkProps']['systemProxy'] or patch['allow-lan']:
        raise Problem(exe.stem + ' 的系统代理、端口或虚拟网卡被改动，请点「修复入口」')
    if not native_state(client):
        if listening(port):
            raise Problem('客户端端口已被其他程序占用')
        if not process_at(exe):
            spawn(exe)
        try:
            if not wait_for(lambda: native_state(client), 10):
                raise Problem(exe.stem + ' 未启动，请检查客户端')
        finally:
            if ready():
                windows_proxy(settings()['desktop'] != 'DIRECT')


def ensure_upstream(route):
    if route in ('Fl', 'YinF'):
        start_client('Fl')
    if route in ('Xx', 'YinX'):
        start_client('Xx')
