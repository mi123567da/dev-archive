#!/usr/bin/env python3
"""四季同行双人联机验收。解压后从项目根目录运行 python tests/coop.py。

需要 Node.js 22+、source/app 自带的 ws、Python 3.10+、Pillow 和 Playwright 1.48+。
安装浏览器用 python -m playwright install chromium。仅使用本机临时演示服务，
两端以普通玩家身份进入标准局。单独记录关页后演示版是否保留身份。
"""
import json
import os
from pathlib import Path
import re
import sys
import tempfile
from contextlib import closing, contextmanager, suppress

sys.dont_write_bytecode = True
for setting in ('DEBUG', 'PWDEBUG'):
    os.environ.pop(setting, None)

from playwright.sync_api import TimeoutError, sync_playwright
from ui import Failure, check, demo


@contextmanager
def scratch():
    root = Path.cwd() / 'tmp' / 'w5-coop'
    created = [p for p in (root, root.parent) if not p.exists()]
    root.mkdir(parents=True, exist_ok=True)
    old = {k: os.environ.get(k) for k in ('TEMP', 'TMP', 'TMPDIR')}
    previous = tempfile.tempdir
    try:
        with tempfile.TemporaryDirectory(dir=root) as folder:
            # Both demo() and the Playwright driver create their own temporary folders.
            tempfile.tempdir = folder
            os.environ.update(dict.fromkeys(old, folder))
            yield
    finally:
        tempfile.tempdir = previous
        for key, value in old.items():
            if value is None:
                os.environ.pop(key, None)
            else:
                os.environ[key] = value
        for path in created:
            with suppress(OSError):
                path.rmdir()


class Player:
    def __init__(self, context, url, label):
        self.context, self.url, self.label = context, url, label
        self.errors = set()
        self.welcomes = 0
        context.set_default_timeout(7000)
        context.route('**/*', lambda route: route.continue_() if route.request.url.startswith(url)
                      else route.abort())
        context.route_web_socket('**/*', self.connect)
        self.open()

    def connect(self, socket):
        if socket.url != self.url.replace('http:', 'ws:') + 'ws':
            self.errors.add('非本局连接已拦截')
            socket.close()
            return
        # Playwright forwards real traffic in both directions without changing frames.
        self.socket = socket
        self.server = socket.connect_to_server()

    def open(self):
        self.player_id = self.active_room = self.room = self.result = None
        self.page = self.context.new_page()
        self.page.on('pageerror', lambda _: self.errors.add('页面脚本错误'))
        self.page.on('websocket', lambda ws: ws.on('framereceived', self.receive))
        self.page.goto(self.url, wait_until='networkidle', timeout=20000)
        self.online()

    def online(self):
        # The connection badge belongs to the menu, which is hidden during play.
        self.page.locator('#connection.online').wait_for(state='attached')
        self.healthy()
        check(self.page.url == self.url and self.player_id, self.label + ' 未确认普通玩家连接')

    def receive(self, raw):
        msg = json.loads(raw)
        kind = msg.get('type')
        if kind == 'welcome':
            self.welcomes += 1
            self.player_id = msg.get('playerId')
            self.active_room = msg.get('activeRoomCode')
            if msg.get('directorAllowed') is not False or msg.get('buildMode') != 'demo':
                self.errors.add('服务模式或权限异常')
        elif kind == 'room':
            self.room = msg['room']
        elif kind == 'result':
            self.result = msg['result']
        elif kind == 'error':
            self.errors.add('服务拒绝操作')

    def healthy(self):
        check(not self.errors, self.label + ' ' + '、'.join(sorted(self.errors)))

    def visible(self, selector, text=None):
        node = self.page.locator(selector)
        if text:
            node = node.filter(has_text=text)
        try:
            node.wait_for(state='visible')
        except TimeoutError:
            self.healthy()
            raise Failure(f'{self.label} 未显示 {selector} {text or ""}') from None
        self.healthy()
        return node

    def click(self, selector):
        self.visible(selector).click()

    def hidden(self, selector):
        try:
            self.page.locator(selector).wait_for(state='hidden')
        except TimeoutError:
            raise Failure(f'{self.label} 未隐藏 {selector}') from None
        self.healthy()


def playing(host, guest, code):
    roles = {host.player_id: 'shade', guest.player_id: 'bloom'}
    for player in (host, guest):
        player.visible('#game-screen #game-canvas')
        player.visible('#camp-btn:enabled')
        player.hidden('#director-bar')
        room = player.room
        check(room and room['code'] == code and room['hostId'] == host.player_id
              and room['status'] == 'playing' and room['preset'] == 'standard'
              and len(room['players']) == 2 and all(p['connected'] for p in room['players'])
              and {p['id']: p['character'] for p in room['players']} == roles,
              player.label + ' 房间、模式或双人席位不符')


def start(host, guest):
    check(host.player_id != guest.player_id, '两个上下文未获得独立身份')
    for player, role in ((host, 'shade'), (guest, 'bloom')):
        player.click('.mode-card[data-mode="online"]')
        player.click(f'.portrait-wrap[data-character="{role}"]')
    host.click('#preset-options [data-preset="standard"]')
    host.click('#create-btn')
    code = host.visible('#lobby-code').inner_text().strip()
    check(code and code == host.room['code'], '房间码显示异常')
    guest.visible('#room-code').fill(code)
    guest.click('#join-btn')
    for player in (host, guest):
        player.visible('#lobby-stage', '标准征途')
        player.visible('#lobby-players .lobby-player:not(.empty):nth-child(2)')
        check(player.visible('#lobby-code').inner_text().strip() == code, '双方房间不一致')
    guest.hidden('#start-btn')
    host.visible('#start-btn:disabled')
    host.click('#ready-btn')
    guest.visible('#lobby-players .ready')
    host.visible('#start-btn:disabled')
    guest.click('#ready-btn')
    for player in (host, guest):
        player.visible('#lobby-players .ready + .ready')
    host.click('#start-btn:enabled')
    playing(host, guest, code)
    return code


def pause(host, guest):
    host.click('#game-menu-btn')
    host.visible('#rest-status', '战斗与计时已暂停')
    guest.visible('#pause-banner', '队友暂停了游戏')
    host.click('#resume-run')
    host.hidden('#game-menu-modal')
    for player in (host, guest):
        player.hidden('#pause-banner')


def reconnect(host, guest, code):
    identity, before = guest.player_id, guest.welcomes
    # Drop the transport only. The page must reconnect and recover without a join click.
    guest.server.close()
    guest.socket.close()
    host.visible('#pause-banner', '等待队友重新连接')
    check(any(p['id'] == identity and not p['connected'] for p in host.room['players']),
          '房主未收到队友离线状态')
    host.hidden('#pause-banner')
    guest.online()
    check(guest.welcomes > before and guest.player_id == identity and guest.active_room == code,
          '断线后未以原身份自动回房')
    playing(host, guest, code)


def shop(host, guest):
    guest.click('#camp-btn:enabled')
    guest.visible('#shop-modal .camp-shop-mode')
    host.visible('#pause-banner', '队友正在交易')
    host.hidden('#shop-modal')
    guest.click('#shop-filters [data-forge-season="summer"]')
    guest.visible('#shop-items h3', '夏火·向阳灵杖')
    guest.click('#shop-items [data-slot="weapon"][data-camp-action="buy"]:enabled')
    guest.visible('#shop-items [data-slot="weapon"][data-camp-action="upgrade"]')
    guest.click('#shop-modal [data-close="shop-modal"]')
    guest.hidden('#shop-modal')
    host.hidden('#pause-banner')
    guest.visible('#weapon-hud[data-season="summer"] strong', '夏火·向阳灵杖')


def settle(host, guest):
    host.click('#game-menu-btn')
    host.visible('#rest-status', '战斗与计时已暂停')
    host.click('#quit-run')
    for player in (host, guest):
        player.visible('#result-modal #result-title', '已结束本局')
        result = player.result
        check(result and result.get('preset') == 'standard' and result.get('settlement') == 'abandoned'
              and result.get('sessionOnly') is True and not result.get('sandboxRun'),
              player.label + ' 标准局主动结束结算不符')
    for player in (guest, host):
        player.click('#result-back')
        player.hidden('#result-modal')
        player.visible('#create-btn:enabled')


def reopen(host, guest, code):
    identity = guest.player_id
    guest.page.close()
    host.visible('#pause-banner', '等待队友重新连接')
    guest.open()
    if guest.player_id != identity and not guest.active_room:
        # Demo identities live in sessionStorage, whose lifetime ends with the tab.
        guest.visible('#join-btn:enabled')
        host.visible('#pause-banner', '等待队友重新连接')
        host.visible('#pause-banner', '秒后结算')
        host.click('#game-menu-btn')
        host.visible('#rest-status', '结束本局')
        host.click('#quit-run')
        host.visible('#result-modal #result-title', '已结束本局')
        host.click('#result-back')
        host.visible('#create-btn:enabled')
        print('PASS 演示版关页清除临时身份，另一端显示重连倒计时，可主动结束并返回大厅')
        return
    check(guest.player_id == identity and guest.active_room == code, '新页身份或原房间不符')
    host.hidden('#pause-banner')
    playing(host, guest, code)
    print('PASS 同一上下文关页重开后自动回到原席位')


def main():
    step = '启动本机演示服务'
    try:
        with scratch(), demo() as address, sync_playwright() as pw:
            url = address.partition('?')[0]
            check(re.fullmatch(r'http://127\.0\.0\.1:\d+/', url), '服务地址不符合本机限制')
            with closing(pw.chromium.launch(headless=True)) as browser:
                viewport = {'width': 1600, 'height': 900}
                with closing(browser.new_context(viewport=viewport, service_workers='block')) as first, \
                        closing(browser.new_context(viewport=viewport, service_workers='block')) as second:
                    step = '两个独立上下文无导控连接'
                    host = Player(first, url, '房主')
                    guest = Player(second, url, '队友')
                    step = '建房、加入、双方准备、房主开始标准局'
                    code = start(host, guest)
                    print('PASS', step, flush=True)
                    step = '手动暂停与继续同步'
                    pause(host, guest)
                    print('PASS', step, flush=True)
                    step = '队友断线、房主等待、原席位自动重连'
                    reconnect(host, guest, code)
                    print('PASS', step, flush=True)
                    step = '重连后营地交易、队友提示与关店'
                    shop(host, guest)
                    print('PASS', step, flush=True)
                    step = '房主主动结束、双方结算并返回首页'
                    settle(host, guest)
                    print('PASS', step, flush=True)
                    step = '第二局关页重开'
                    reopen(host, guest, start(host, guest))
        return 0
    except Exception as exc:
        # Playwright exceptions can include URLs, DOM content and network data.
        print('FAIL', step, str(exc) if isinstance(exc, Failure) else type(exc).__name__)
        return 1


if __name__ == '__main__':
    sys.stdout.reconfigure(encoding='utf-8')
    sys.exit(main())
