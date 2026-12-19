#!/usr/bin/env python3
"""同机双版复连回归（S10/S30 联审）。从项目根目录运行 python -B tests/dual.py。

直接以 --pipe 拉起候选包里的 dev.mjs 与 demo.mjs，二者在 tmp/ 下的临时副本里运行，只连 127.0.0.1，
浏览器拦截所有非本机请求。同一浏览器资料用一个上下文的多个标签模拟，第二位玩家用另一个上下文。
复验演示身份隔离、开发版存档与重启重进、刷新重进、关页重开、断线提示与原席恢复、双版互不干扰。
只输出受控文字、布尔值和计数，不打印口令、玩家编号、地址或报文。退出码非零表示有未通过项。
"""
import argparse
import json
import os
import random
import re
import shutil
import socket
import subprocess
import sys
import tempfile
import threading
import time
import traceback
from collections import Counter, deque
from contextlib import closing, suppress
from pathlib import Path

sys.dont_write_bytecode = True
for setting in ('DEBUG', 'PWDEBUG'):
    os.environ.pop(setting, None)

from playwright.sync_api import TimeoutError as PlaywrightTimeout, sync_playwright

ROOT = Path(__file__).resolve().parents[1]
URL = re.compile(r'http://127\.0\.0\.1:(\d+)/')
SOCKET = re.compile(r'^ws://127\.0\.0\.1:\d+/ws$')
NAME = '联审甲'
samples = []


class Failure(Exception):
    """Controlled, non-sensitive message."""


def note(name, ok, kind='check', **data):
    """kind='check' counts toward the exit code; kind='info' only records an observed behaviour."""
    samples.append(dict(name=name, passed=bool(ok), kind=kind, **data))
    return bool(ok)


def check(condition, message):
    if not condition:
        raise Failure(message)


def make_copy():
    base = ROOT / 'tmp'
    base.mkdir(exist_ok=True)
    folder = Path(tempfile.mkdtemp(prefix='dual-', dir=base))
    for name in ('dev.mjs', 'demo.mjs'):
        shutil.copy2(ROOT / name, folder / name)
    shutil.copytree(ROOT / 'source', folder / 'source',
                    ignore=shutil.ignore_patterns('__pycache__', 'local-09', '.demo-*', '.check-dev-*'))
    return folder


def remove_copy(folder):
    folder = folder.resolve()
    base = (ROOT / 'tmp').resolve()
    check(folder.parent == base and folder.name.startswith('dual-'), '临时目录越界，拒绝删除')
    shutil.rmtree(folder)
    with suppress(OSError):
        base.rmdir()


class Entry:
    """One launcher process (dev.mjs or demo.mjs) in --pipe mode."""

    def __init__(self, folder, script):
        self.folder, self.script = folder, script
        self.proc = self.url = None
        self.lines = []

    def start(self, timeout=20):
        self.url, self.lines = None, []
        ready = threading.Event()
        self.proc = subprocess.Popen(
            ['node', self.script, '--pipe'], cwd=self.folder, stdin=subprocess.PIPE,
            stdout=subprocess.PIPE, stderr=subprocess.PIPE,
            creationflags=getattr(subprocess, 'CREATE_NO_WINDOW', 0))

        def read(stream, keep):
            for raw in stream:
                line = raw.decode('utf-8', 'replace')
                if keep:
                    self.lines.append(line)
                    found = URL.search(line)
                    if found and not self.url:
                        self.url = found.group(0)
                        ready.set()
            if keep:  # Only stdout EOF proves no more URLs can arrive.
                ready.set()

        threading.Thread(target=read, args=(self.proc.stdout, True), daemon=True).start()
        threading.Thread(target=read, args=(self.proc.stderr, False), daemon=True).start()
        ready.wait(timeout)
        if not self.url:
            self.proc.kill()
            raise Failure(self.script + ' 未输出本机地址')
        return self.url

    @property
    def port(self):
        return int(URL.search(self.url).group(1))

    def stop(self, timeout=15):
        if not self.proc or self.proc.poll() is not None:
            return self.proc.returncode if self.proc else None
        with suppress(OSError):
            self.proc.stdin.close()
        try:
            return self.proc.wait(timeout=timeout)
        except subprocess.TimeoutExpired:
            self.proc.kill()
            self.proc.wait()
            return 'killed'


def kind_of(message):
    try:
        data = json.loads(message)
    except (TypeError, ValueError):
        return None, None
    return (data.get('type'), data) if isinstance(data, dict) else (None, None)


class Tab:
    """A page whose WebSocket is routed through Playwright for counting, drops and latency."""
    registry = []

    def __init__(self, context, url, label):
        self.context, self.url, self.label = context, url, label
        self.sent, self.received, self.errors = Counter(), Counter(), Counter()
        self.welcome = self.room = self.result = None
        self.links, self.delay, self.jitter = [], 0.0, 0.0
        self.queues, self.last_due = {}, {}
        self.hold, self.held = None, []
        self.rng = random.Random(label)
        self.page = context.new_page()
        self.page.set_default_timeout(8000)
        self.page.route_web_socket(SOCKET, self.route)
        self.page.on('pageerror', lambda _exc: self.errors.update(['页面脚本错误']))
        Tab.registry.append(self)
        self.page.goto(url, wait_until='domcontentloaded', timeout=20000)

    def route(self, ws):
        server = ws.connect_to_server()
        link = {'ws': ws, 'server': server}
        self.links.append(link)
        ws.on_message(lambda message: self.up(link, message))
        server.on_message(lambda message: self.down(link, message))

    def up(self, link, message):
        kind, _ = kind_of(message)
        self.sent[kind] += 1
        if kind and kind == self.hold:
            self.held.append((link['server'], message))
            return
        self.forward(link['server'], message)

    def release(self):
        self.hold = None
        held, self.held = self.held, []
        for target, message in held:
            self.forward(target, message)

    def down(self, link, message):
        kind, data = kind_of(message)
        self.received[kind] += 1
        if kind == 'welcome':
            self.welcome = {k: data.get(k) for k in ('playerId', 'buildMode', 'activeRoomCode')}
        elif kind == 'room':
            self.room = data.get('room')
        elif kind == 'result':
            self.result = data.get('result')
        elif kind == 'error':
            text = str(data.get('message') or '')[:40]
            self.errors['服务拒绝：' + text] += 1
        self.forward(link['ws'], message)

    def forward(self, target, message):
        if self.delay <= 0 and not self.queues.get(id(target)):
            with suppress(Exception):
                target.send(message)
            return
        due = time.monotonic() + max(0.0, self.delay + self.rng.uniform(-self.jitter, self.jitter))
        due = max(due, self.last_due.get(id(target), 0.0))
        self.last_due[id(target)] = due
        self.queues.setdefault(id(target), deque()).append((due, target, message))

    def pump(self):
        now = time.monotonic()
        for queue in self.queues.values():
            while queue and queue[0][0] <= now:
                _, target, message = queue.popleft()
                with suppress(Exception):
                    target.send(message)

    def drop(self):
        """Cut the current transport on both sides without touching the page."""
        link = self.links[-1]
        with suppress(Exception):
            link['server'].close()
        with suppress(Exception):
            link['ws'].close()

    @property
    def identity(self):
        return (self.welcome or {}).get('playerId')

    def text(self, selector):
        node = self.page.locator(selector)
        return (node.text_content() or '').strip() if node.count() else ''

    def labels(self):
        """Only what the player can currently see; hidden panels may keep old text."""
        out = {}
        for key in ('pause-banner', 'rest-status', 'connection', 'ping-label', 'lobby-help'):
            node = self.page.locator('#' + key)
            out[key] = self.text('#' + key) if node.count() and node.first.is_visible() else ''
        return out

    def visible(self, selector, text=None, timeout=8000):
        node = self.page.locator(selector)
        if text:
            node = node.filter(has_text=text)
        try:
            node.first.wait_for(state='visible', timeout=timeout)
        except PlaywrightTimeout:
            raise Failure(f'{self.label} 未显示 {selector} {text or ""}'.strip()) from None
        return node.first

    def hidden(self, selector, timeout=8000):
        try:
            self.page.locator(selector).first.wait_for(state='hidden', timeout=timeout)
        except PlaywrightTimeout:
            raise Failure(f'{self.label} 未隐藏 {selector}') from None

    def click(self, selector, text=None):
        self.visible(selector, text).click()

    def online(self, timeout=10000):
        try:
            self.page.locator('#connection.online').wait_for(state='attached', timeout=timeout)
        except PlaywrightTimeout:
            raise Failure(self.label + ' 未连上服务') from None
        return self.identity

    def storage(self):
        return self.page.evaluate("""() => ({
          local: localStorage.getItem('seasons-token'), session: sessionStorage.getItem('seasons-token')})""")

    def close(self):
        with suppress(Exception):
            self.page.close()
        with suppress(ValueError):
            Tab.registry.remove(self)


def wait_until(predicate, seconds=8.0, step=20):
    deadline = time.monotonic() + seconds
    while True:
        for tab in list(Tab.registry):
            tab.pump()
        if predicate():
            return True
        if time.monotonic() >= deadline:
            return False
        page = next((tab.page for tab in Tab.registry if not tab.page.is_closed()), None)
        if page:
            page.wait_for_timeout(step)
        else:
            time.sleep(step / 1000)


def read_profiles(folder):
    path = folder / 'local-09' / 'profiles.json'
    return json.loads(path.read_text(encoding='utf-8')) if path.exists() else None


def create_room(host, role, preset):
    host.click('.mode-card[data-mode="online"]')
    host.click(f'.portrait-wrap[data-character="{role}"]')
    host.click(f'#preset-options [data-preset="{preset}"]')
    host.click('#create-btn:enabled')
    code = host.visible('#lobby-code').inner_text().strip()
    check(code and host.room and host.room.get('code') == code, host.label + ' 房间码异常')
    return code


def join_room(guest, role, code):
    guest.click('.mode-card[data-mode="online"]')
    guest.click(f'.portrait-wrap[data-character="{role}"]')
    guest.visible('#room-code').fill(code)
    guest.click('#join-btn:enabled')
    guest.visible('#lobby-players .lobby-player:not(.empty):nth-child(2)')


def ready_and_start(host, guest, code, roles, preset):
    for tab in (host, guest):
        tab.visible('#lobby-players .lobby-player:not(.empty):nth-child(2)')
    host.click('#ready-btn:enabled')
    guest.visible('#lobby-players .ready')
    guest.click('#ready-btn:enabled')
    host.visible('#lobby-players .ready + .ready')
    host.click('#start-btn:enabled')
    for tab in (host, guest):
        tab.visible('#game-screen #game-canvas')
        check(wait_until(lambda t=tab: (t.room or {}).get('status') == 'playing'), tab.label + ' 未进入对局')
        room = tab.room
        check(room['code'] == code and room['preset'] == preset and len(room['players']) == 2
              and all(p['connected'] for p in room['players'])
              and {p['id']: p['character'] for p in room['players']} == roles,
              tab.label + ' 房间、节奏、席位或职业不符')


def drop_and_recover(host, guest, code, scope):
    """Teammate transport drop in the battle area, then automatic recovery to the original seat."""
    identity, hello, welcomes = guest.identity, guest.sent['hello'], guest.received['welcome']
    guest.hold = 'hello'
    guest.drop()
    guest.page.locator('#connection.offline').wait_for(state='attached')
    host.visible('#pause-banner', '等待队友重新连接')
    check(wait_until(lambda: guest.held, 8), guest.label + ' 未见自动重连')
    own, other = guest.labels(), host.labels()
    note(f'{scope}·自己掉线提示', '你的连接已中断' in own['pause-banner'] and '另一' not in own['pause-banner'],
         banner=own['pause-banner'])
    note(f'{scope}·队友掉线提示含倒计时与可提前结束',
         bool(re.search(r'等待队友重新连接 · \d+ 秒后结算，可提前结束本局', other['pause-banner'])),
         banner=other['pause-banner'])
    guest.release()
    guest.online(15000)
    check(wait_until(lambda: guest.received['welcome'] > welcomes and guest.identity == identity
                     and (guest.welcome or {}).get('activeRoomCode') == code), guest.label + ' 未以原身份回房')
    for tab in (host, guest):
        tab.hidden('#pause-banner')
    note(f'{scope}·掉线后原身份自动回原席且清掉陈旧提示',
         all(wait_until(lambda t=t: all('重新连接' not in v and '已中断' not in v for v in t.labels().values()), 4)
             for t in (host, guest)) and guest.sent['join'] == 1 and guest.sent['hello'] == hello + 1,
         hello=guest.sent['hello'], join=guest.sent['join'])


def reload_and_recover(host, guest, code, scope):
    """F5 during play. Records the outcome instead of aborting, so later checks still run."""
    identity, joins, welcomes = guest.identity, guest.sent['join'], guest.received['welcome']
    before = guest.storage()
    guest.page.reload(wait_until='domcontentloaded')
    guest.online(15000)
    wait_until(lambda: guest.received['welcome'] > welcomes, 8)
    same = guest.identity == identity
    back = same and (guest.welcome or {}).get('activeRoomCode') == code
    if back:
        guest.visible('#game-screen #game-canvas')
        host.hidden('#pause-banner', 12000)
    else:
        host.visible('#pause-banner', '等待队友重新连接')
    connected = wait_until(lambda: all(p['connected'] for p in (host.room or {}).get('players', [])), 4 if back else 1)
    after = guest.storage()
    note(f'{scope}·刷新页面后同一身份回原席，不重复加入', back and connected and guest.sent['join'] == joins,
         same_identity=same, seat_recovered=back, teammate_connected=connected,
         stored_token_replaced=(before['session'] or before['local']) != (after['session'] or after['local']),
         host_banner=host.text('#pause-banner'))
    return back


def camp_and_pause(host, guest, scope, camp=True):
    if camp:
        guest.click('#camp-btn:enabled')
        guest.visible('#shop-modal .camp-shop-mode')
        host.visible('#pause-banner', '队友正在交易')
        guest.click('#shop-modal [data-close="shop-modal"]')
        guest.hidden('#shop-modal')
        host.hidden('#pause-banner')
        note(f'{scope}·营地交易双端同步', True)
    else:
        disabled = all(t.page.locator('#camp-btn').is_disabled() for t in (host, guest))
        note(f'{scope}·舞台局出生在营地外，营地按钮按设计禁用', disabled, kind='info')
    host.click('#game-menu-btn')
    host.visible('#rest-status', '战斗与计时已暂停')
    guest.visible('#pause-banner', '队友暂停了游戏')
    host.click('#resume-run:enabled')
    host.hidden('#game-menu-modal')
    guest.hidden('#pause-banner')
    note(f'{scope}·暂停与继续双端同步', True)


def settle_and_return(host, guest, scope, persistent):
    host.click('#game-menu-btn')
    host.visible('#rest-status', '战斗与计时已暂停')
    host.click('#quit-run:enabled')
    for tab in (host, guest):
        tab.visible('#result-modal #result-title', '已结束本局')
        check(wait_until(lambda t=tab: t.result is not None), tab.label + ' 未收到结算')
    # Stage runs are sandboxed; other demo runs are session-only; dev standard runs reach the save.
    ok = all(t.result.get('settlement') == 'abandoned'
             and (not (t.result.get('sandboxRun') or t.result.get('sessionOnly'))) == persistent
             for t in (host, guest))
    note(f'{scope}·主动结束双方各收一次结算', ok and host.received['result'] == 1 and guest.received['result'] == 1,
         results=[host.received['result'], guest.received['result']], persistent=persistent,
         sandbox=bool(host.result.get('sandboxRun')), session_only=bool(host.result.get('sessionOnly')))
    host.click('#result-retry:enabled')
    for tab in (host, guest):
        check(wait_until(lambda t=tab: (t.room or {}).get('status') == 'lobby'), tab.label + ' 未回房')
        tab.visible('#lobby-modal')
    note(f'{scope}·再来一局回到同一房间且准备状态清零',
         all(not p['ready'] and p['connected'] for p in host.room['players']) and len(host.room['players']) == 2)


def leave_both(host, guest):
    for tab in (guest, host):
        tab.click('#leave-lobby:enabled')
        tab.visible('#create-btn:enabled')


def end_run(host, guest=None):
    """Host ends the run; a guest that is still seated also gets the result. Everyone returns to the menu."""
    host.click('#game-menu-btn')
    host.visible('#rest-status')
    host.click('#quit-run:enabled')
    seated = [t for t in (host, guest) if t]
    for tab in seated:
        tab.visible('#result-modal #result-title', '已结束本局')
    for tab in reversed(seated):
        tab.click('#result-back:enabled')
        tab.visible('#create-btn:enabled')


def occupy(port):
    """Hold a loopback port so the next launch must fall back."""
    holder = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    holder.bind(('127.0.0.1', port))
    holder.listen(1)
    return holder


def recover_with_token(tab, token):
    tab.click('#home-settings-menu summary')
    tab.click('#settings-btn')
    details = tab.page.locator('#profile-local details')
    if not details.evaluate('node => node.open'):
        details.locator('summary').click()
    tab.visible('#recovery-token').fill(token)
    tab.click('#import-token')


def rename(tab, name):
    tab.click('#home-settings-menu summary')
    tab.click('#settings-btn')
    tab.visible('#player-name').fill(name)
    tab.click('#save-name')
    tab.click('#settings-modal [data-close="settings-modal"]')
    tab.hidden('#settings-modal')


def loopback_contexts(browser, count):
    opts = dict(viewport={'width': 1600, 'height': 900}, service_workers='block', reduced_motion='reduce')
    contexts = [browser.new_context(**opts) for _ in range(count)]
    for context in contexts:
        context.route('**/*', lambda route: route.continue_()
                      if route.request.url.startswith('http://127.0.0.1:') else route.abort())
    return contexts


def double_launch(pw, folder, stage):
    """Launch dev.mjs twice from one copy. Two servers on one local-09 would overwrite each other's saves."""
    first, again = Entry(folder, 'dev.mjs'), Entry(folder, 'dev.mjs')
    try:
        stage['step'] = '同一副本重复启动开发版'
        first.start()
        again.start()
        try:
            exited = again.proc.wait(timeout=5)
        except subprocess.TimeoutExpired:
            exited = None
        single = again.url == first.url
        note('同一副本重复启动开发版时不起第二个服务，提示直接打开已运行的地址',
             single and exited == 0 and '已经在运行' in ''.join(again.lines),
             second_server=not single, second_exit=exited)
        browser = pw.chromium.launch(headless=True)
        with closing(browser):
            one, two = loopback_contexts(browser, 2)
            x, y = Tab(one, first.url, '存档甲'), Tab(two, again.url, '存档乙')
            x.online(), y.online()
            rename(x, '存档甲改名')
            rename(y, '存档乙改名')
            x.page.wait_for_timeout(300)
            profiles = read_profiles(folder) or {}
            kept_x = profiles.get(x.identity, {}).get('name') == '存档甲改名'
            kept_y = profiles.get(y.identity, {}).get('name') == '存档乙改名'
            note('重复启动后两位玩家的开发存档与改名都保留在 local-09', kept_x and kept_y,
                 kept_first=kept_x, kept_second=kept_y, profiles=len(profiles))
            for context in (one, two):
                context.close()
    finally:
        stage['double_stopped'] = [again.stop(), first.stop()]


def scenario(pw, folder, stage):
    dev, demo = Entry(folder, 'dev.mjs'), Entry(folder, 'demo.mjs')
    entries = [dev, demo]
    try:
        stage['step'] = '同时启动开发版与演示版'
        dev.start()
        demo.start()
        note('双版同机同时启动，各自只监听 127.0.0.1 随机端口', dev.port != demo.port)
        demo_dirs = [p for p in folder.iterdir() if p.name.startswith('.demo-')]
        note('演示版运行中只有一个空临时目录', len(demo_dirs) == 1 and not any(demo_dirs[0].iterdir()))
        browser = pw.chromium.launch(headless=True)
        with closing(browser):
            opts = dict(viewport={'width': 1600, 'height': 900}, service_workers='block', reduced_motion='reduce')
            shared, second = browser.new_context(**opts), browser.new_context(**opts)
            for context in (shared, second):
                context.route('**/*', lambda route: route.continue_()
                              if route.request.url.startswith('http://127.0.0.1:') else route.abort())

            stage['step'] = '同一资料两个演示标签'
            d1, d2 = Tab(shared, demo.url, '演示甲'), Tab(shared, demo.url, '演示乙')
            d1.online(), d2.online()
            s1, s2 = d1.storage(), d2.storage()
            note('同一浏览器资料两个演示标签得到两个独立临时身份',
                 d1.identity and d2.identity and d1.identity != d2.identity
                 and d1.welcome['buildMode'] == d2.welcome['buildMode'] == 'demo')
            note('演示身份只在本标签 sessionStorage，不写共享 localStorage',
                 bool(s1['session']) and bool(s2['session']) and s1['session'] != s2['session']
                 and s1['local'] is None and s2['local'] is None)

            stage['step'] = '同一资料打开开发版'
            v1 = Tab(shared, dev.url, '开发甲')
            v1.online()
            profiles = read_profiles(folder) or {}
            note('开发版身份与演示身份隔离，新身份写入 local-09',
                 v1.welcome['buildMode'] == 'dev' and v1.identity not in (d1.identity, d2.identity)
                 and v1.identity in profiles and d1.identity not in profiles and d2.identity not in profiles,
                 profiles=len(profiles))
            note('开发版身份写入本端口 localStorage', bool(v1.storage()['local']))

            stage['step'] = '同一资料第二个开发标签'
            v1b = Tab(shared, dev.url, '开发甲-第二标签')
            v1b.online()
            superseded = wait_until(lambda: '已在另一窗口登录' in v1.text('#connection'), 6)
            note('同一资料第二个开发标签沿用同一身份并顶掉第一个标签', v1b.identity == v1.identity and superseded,
                 kind='info', first_tab=v1.text('#connection'))
            launcher_text = ''.join(dev.lines)
            note('开发版启动提示与同资料双标签实际行为一致（不得要求同一浏览器开两个标签当两位玩家）',
                 '两个独立标签页' not in launcher_text and '另一个浏览器或无痕窗口' in launcher_text,
                 tells_two_tabs='两个独立标签页' in launcher_text)
            v1b.close()
            v1.page.reload(wait_until='domcontentloaded')
            v1.online()

            stage['step'] = '第二资料开发版玩家'
            v2 = Tab(second, dev.url, '开发乙')
            v2.online()
            note('第二份浏览器资料得到另一开发身份', v2.identity and v2.identity != v1.identity)

            stage['step'] = '演示版双人：建房到开局（影猎、花医、舞台局）'
            code = create_room(d1, 'shade', 'stage')
            join_room(d2, 'bloom', code)
            demo_roles = {d1.identity: 'shade', d2.identity: 'bloom'}
            ready_and_start(d1, d2, code, demo_roles, 'stage')
            note('演示版同资料双标签建房、加入、准备、开局', True)
            camp_and_pause(d1, d2, '演示版', camp=False)
            stage['step'] = '演示版断线重连'
            drop_and_recover(d1, d2, code, '演示版')
            stage['step'] = '演示版结算与回房'
            settle_and_return(d1, d2, '演示版', persistent=False)
            stage['step'] = '演示版第二局刷新重进'
            ready_and_start(d1, d2, code, demo_roles, 'stage')
            kept = reload_and_recover(d1, d2, code, '演示版')
            end_run(d1, d2 if kept else None)

            stage['step'] = '开发版双人：建房到开局（风伴、刀客、标准局）'
            vcode = create_room(v1, 'gale', 'standard')
            join_room(v2, 'blade', vcode)
            ready_and_start(v1, v2, vcode, {v1.identity: 'gale', v2.identity: 'blade'}, 'standard')
            note('开发版双资料建房、加入、准备、开局', True)
            camp_and_pause(v1, v2, '开发版')
            stage['step'] = '开发版断线时演示房间不受影响'
            v2.hold = 'hello'
            v2.drop()
            v1.visible('#pause-banner', '等待队友重新连接')
            calm = all('重新连接' not in ' '.join(t.labels().values()) and '已中断' not in ' '.join(t.labels().values())
                       and t.page.locator('#connection.online').count() == 1 for t in (d1, d2))
            note('开发版队友掉线期间，演示版两标签无串扰提示且保持在线', calm,
                 demo_labels=[{k: v for k, v in t.labels().items() if v} for t in (d1, d2)])
            v2.release()
            v2.online(15000)
            v1.hidden('#pause-banner', 12000)
            stage['step'] = '开发版断线与刷新重进'
            drop_and_recover(v1, v2, vcode, '开发版')
            reload_and_recover(v1, v2, vcode, '开发版')
            stage['step'] = '开发版结算与存档'
            before = (folder / 'local-09' / 'profiles.json').stat().st_mtime_ns
            settle_and_return(v1, v2, '开发版', persistent=True)
            after = (folder / 'local-09' / 'profiles.json').stat().st_mtime_ns
            note('开发版结算写入 local-09', after > before)
            leave_both(v1, v2)

            stage['step'] = '开发版改名落盘'
            v1.click('#home-settings-menu summary')
            v1.click('#settings-btn')
            v1.visible('#player-name').fill(NAME)
            profiles_before, errors_before = v1.received['profile'], v1.received['error']
            v1.click('#save-name')
            # Windows 下并发打开 profiles.json 会妨碍服务原子替换。先等回执，再独立核对文件。
            check(wait_until(lambda: v1.received['profile'] > profiles_before or v1.received['error'] > errors_before),
                  '改名未收到回执')
            check(v1.received['error'] == errors_before, '服务拒绝改名')
            check((read_profiles(folder) or {}).get(v1.identity, {}).get('name') == NAME, '改名已回执但未落盘')
            note('开发版改名写入 local-09/profiles.json', True)
            v1.click('#settings-modal [data-close="settings-modal"]')
            token = v1.storage()['local']

            stage['step'] = '演示版房间内关页重开'
            code = create_room(d1, 'shade', 'stage')
            join_room(d2, 'bloom', code)
            ghost = d2.identity
            d2.close()
            d1.visible('#lobby-help', '等待队友重新连接')
            d3 = Tab(shared, demo.url, '演示乙-重开')
            d3.online()
            note('演示版关页重开得到新身份', d3.identity and d3.identity != ghost)
            d3.click('.mode-card[data-mode="online"]')
            d3.visible('#room-code').fill(code)
            d3.click('#join-btn:enabled')
            join_room_blocked = wait_until(lambda: any('满员' in k for k in d3.errors), 4)
            seat_kept = any(p['id'] == ghost and not p['connected'] for p in d1.room['players'])
            note('演示版大厅内关页后旧席位仍被离线旧身份占用，新身份无法回到原房间',
                 join_room_blocked and seat_kept, kind='info', join_blocked=join_room_blocked, ghost_seat=seat_kept,
                 host_hint=d1.text('#lobby-help'))
            d3.errors.clear()
            d1.click('#leave-lobby:enabled')
            d1.visible('#create-btn:enabled')

            stage['step'] = '开发版重启后重进（端口空闲）'
            old_port = dev.port
            code_stop = dev.stop()
            saved = read_profiles(folder) or {}
            note('开发版正常退出且存档保留', code_stop == 0 and saved.get(v1.identity, {}).get('name') == NAME
                 and v2.identity in saved, exit=code_stop, profiles=len(saved))
            check(wait_until(lambda: v1.page.locator('#connection.offline').count() == 1, 6), '旧标签未察觉服务停止')
            v1_welcomes, v1_identity = v1.received['welcome'], v1.identity
            dev.start()
            port_changed = dev.port != old_port
            v1_back = wait_until(lambda: v1.received['welcome'] > v1_welcomes
                                 and v1.page.locator('#connection.online').count() == 1, 10)
            note('开发版重启后旧标签自动重连回原身份', v1_back and v1.identity == v1_identity,
                 port_changed=port_changed)
            v3 = Tab(shared, dev.url, '开发甲-重启后')
            v3.online()
            after_restart = read_profiles(folder) or {}
            same = v3.identity == v1.identity
            note('开发版重启后同一浏览器资料自动回到原存档身份', same,
                 port_changed=port_changed, same_identity=same, profiles_before=len(saved),
                 profiles_after=len(after_restart),
                 name_seen=same and wait_until(lambda: v3.page.locator('#player-name').input_value() == NAME, 4))
            stage['step'] = '开发版重启后重进（上次端口被占用）'
            busy_port = dev.port
            dev.stop()
            holder = occupy(busy_port)
            try:
                dev.start()
            finally:
                holder.close()
            notice = ''.join(dev.lines)
            note('上次端口被占用时改用新端口并提示用恢复口令找回', dev.port != busy_port and '恢复口令' in notice,
                 moved=dev.port != busy_port, notice_has_hint='恢复口令' in notice)
            v4 = Tab(shared, dev.url, '开发甲-换端口后')
            v4.online()
            recover_with_token(v4, token)
            check(wait_until(lambda: v4.identity == v1.identity, 10), '恢复口令未切回原身份')
            v4.online()
            note('恢复口令可在新端口找回开发存档与名字',
                 v4.identity == v1.identity and wait_until(lambda: v4.page.locator('#player-name').input_value() == NAME, 4))

            stage['step'] = '演示版重启'
            old_identities = {d1.identity, d3.identity}
            code_demo = demo.stop()
            leftovers = [p.name for p in folder.iterdir() if p.name.startswith('.demo-')]
            note('演示版退出后临时目录已删除、无任何存档文件', code_demo == 0 and not leftovers, exit=code_demo)
            demo.start()
            d4 = Tab(shared, demo.url, '演示-重启后')
            d4.online()
            note('演示版重启后为全新临时身份', d4.identity not in old_identities
                 and d4.storage()['local'] is None)
            errors = Counter()
            for tab in [d1, d3, d4, v1, v2, v3, v4]:
                errors.update({k: v for k, v in tab.errors.items() if '满员' not in k})
            note('各页面无脚本错误或意外拒绝', not errors, errors=dict(errors))
            for context in (shared, second):
                context.close()
    finally:
        stopped = [entry.stop() for entry in entries]
        stage['stopped'] = stopped


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--out')
    parser.add_argument('--keep', action='store_true', help='保留临时副本以便人工复核')
    args = parser.parse_args()
    stage = {'step': '准备临时副本'}
    folders = []
    try:
        with sync_playwright() as pw:
            for run in (scenario, double_launch):
                folders.append(make_copy())
                try:
                    run(pw, folders[-1], stage)
                except Exception as exc:
                    note('流程异常', False, step=stage['step'],
                         issue=str(exc) if isinstance(exc, Failure) else type(exc).__name__,
                         at=[t.lineno for t in traceback.extract_tb(exc.__traceback__) if t.filename == __file__])
                finally:
                    Tab.registry.clear()
    except Exception as exc:
        note('流程异常', False, step=stage['step'],
             issue=str(exc) if isinstance(exc, Failure) else type(exc).__name__,
             at=[t.lineno for t in traceback.extract_tb(exc.__traceback__) if t.filename == __file__])
    finally:
        if not args.keep:
            for folder in folders:
                with suppress(Exception):
                    remove_copy(folder)
    checks = [s for s in samples if s['kind'] == 'check']
    summary = dict(total=len(checks), passed=sum(s['passed'] for s in checks),
                   info=len(samples) - len(checks))
    summary['failed'] = summary['total'] - summary['passed']
    summary['failed_names'] = [s['name'] for s in checks if not s['passed']]
    report = dict(summary=summary, samples=samples, stopped=stage.get('stopped'),
                  double_stopped=stage.get('double_stopped'))
    text = json.dumps(report, ensure_ascii=False, indent=2)
    if args.out:
        Path(args.out).write_text(text, encoding='utf-8')
    print(text)
    return int(bool(summary['failed']))


if __name__ == '__main__':
    sys.stdout.reconfigure(encoding='utf-8')
    sys.exit(main())
