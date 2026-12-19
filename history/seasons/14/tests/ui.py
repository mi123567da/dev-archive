#!/usr/bin/env python3
"""四季同行 · 真实页面无头验收。解压后从项目根目录运行 python tests/ui.py。

需要 Node.js 22+、source/app 自带的 ws、Python 3.10+。
python -m pip install playwright pillow
python -m playwright install chromium
截图写入当前目录下的 tmp/w5-play，失败返回非零。服务和页面均不复用已有会话。
"""
import argparse
from collections import Counter
from contextlib import closing, contextmanager, suppress
import json
import os
from pathlib import Path
import re
import secrets
import subprocess
import sys
from tempfile import TemporaryDirectory
from threading import Timer
from urllib.parse import urlsplit

from PIL import Image, ImageDraw
from playwright.sync_api import Error, TimeoutError, sync_playwright

SERVER = Path(__file__).resolve().with_name('ui-server.mjs')
OUT = Path('tmp/w5-play')
SIZES = {1280: 720, 1600: 900}
# Independently check the class selected, its Q/E tiles and its summer weapon.
ROLES = {
    'shade': ('影猎', '影步', '三连箭', '夏火·流萤炎弓'),
    'bloom': ('花医', '花庭绽放', '花种弹', '夏火·向阳灵杖'),
    'gale': ('风伴', '归队', '强化', '夏火·炽翼灵铃'),
    'blade': ('刀客', '回风斩', '踏叶追锋', '夏火·赤焰长刀'),
}


class Failure(Exception):
    """Only controlled, non-sensitive messages may be printed."""


def check(condition, message):
    if not condition:
        raise Failure(message)


@contextmanager
def demo():
    # The service may read an existing profile even in memory-only mode.
    with TemporaryDirectory(prefix='.w5-ui-', dir=Path.cwd()) as scratch:
        key = secrets.token_hex(32)
        process = subprocess.Popen(
            ['node', str(SERVER)], cwd=scratch, env=dict(os.environ, W5_UI_DIRECTOR=key),
            stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL,
        )
        timer = Timer(15, process.kill)
        try:
            timer.start()
            line = process.stdout.readline().strip()
            timer.cancel()
            check(line.isdigit() and 0 < int(line) < 65536, '服务未就绪，请检查 Node.js、ws 和服务入口')
            yield f'http://127.0.0.1:{int(line)}/?directorToken={key}'
        finally:
            timer.cancel()
            process.stdin.close()
            try:
                process.wait(timeout=6)
            except subprocess.TimeoutExpired:
                process.kill()
                process.wait()
            process.stdout.close()
        check(process.returncode == 0, '本地服务异常退出')
        check(not any(Path(scratch).iterdir()), '演示服务在隔离目录内写入了数据')


def contact(shots):
    if not shots:
        return
    sheet = Image.new('RGB', (4 * 408, ((len(shots) + 3) // 4) * 256), '#16232a')
    draw = ImageDraw.Draw(sheet)
    for index, path in enumerate(shots):
        x, y = (index % 4) * 408 + 4, (index // 4) * 256 + 4
        with Image.open(path) as frame:
            frame.thumbnail((400, 225), Image.Resampling.LANCZOS)
            sheet.paste(frame, (x, y))
        draw.text((x + 4, y + 230), path.stem, fill='#f6e6bd')
    sheet.save(OUT / 'contact.jpg', quality=80, optimize=True)


class Run:
    def __init__(self, page, width, role, preset, shots):
        self.page = page
        self.width, self.height = width, SIZES[width]
        self.role, self.preset, self.shots = role, preset, shots
        self.label = f'{width}x{self.height}-{role}'
        self.step = '连接'
        self.errors = Counter()
        self.authorized = self.started = self.settled = False
        self.ws = None
        page.set_default_timeout(5000)
        page.on('websocket', self.listen)
        page.on('pageerror', self.page_error)
        page.on('console', lambda msg: self.error('控制台错误 ' + self.resource(msg.location.get('url', '')))
                if msg.type == 'error' else None)
        page.on('response', lambda res: self.error(f'HTTP {res.status} ' + self.resource(res.url))
                if res.status >= 400 else None)
        page.on('requestfailed', lambda req: self.error('请求失败 ' + self.resource(req.url))
                if req.failure != 'net::ERR_ABORTED' else None)

    @staticmethod
    def resource(url):
        # Never log URLs, arbitrary console messages, player IDs or packets.
        name = urlsplit(url).path.rsplit('/', 1)[-1]
        return name if re.fullmatch(r'[\w.-]+\.(js|css|png|webp|jpg|svg|ico|ogg|mp3|json)', name) else '页面'

    def error(self, message):
        self.errors[f'{self.step} {message}'] += 1

    def page_error(self, exc):
        kind = exc.name if re.fullmatch(r'[A-Za-z]{0,32}Error', exc.name or '') else 'Error'
        frames = re.findall(r'/([a-z-]+\.js:\d+:\d+)', exc.stack or '')[:3]
        if kind == 'IndexSizeError' and 'arc' in exc.message and 'negative' in exc.message:
            kind += ' Canvas 圆弧半径为负'
        self.error(' '.join([kind, *frames]))

    def listen(self, ws):
        self.ws = ws
        ws.on('socketerror', lambda _: self.error('WebSocket 异常'))
        ws.on('framereceived', self.receive)

    def receive(self, payload):
        if not isinstance(payload, str):
            self.error('收到非文本消息')
            return
        try:
            msg = json.loads(payload)
        except ValueError:
            self.error('收到无效 JSON')
            return
        kind = msg.get('type')
        if kind == 'error':
            self.error('服务拒绝操作')
        elif kind == 'welcome':
            self.authorized = msg.get('buildMode') == 'demo' and msg.get('directorAllowed') is True
        elif kind == 'room' and msg['room']['status'] == 'playing':
            room = msg['room']
            self.started = room['preset'] == self.preset and any(
                p['id'] == room['hostId'] and p['character'] == self.role for p in room['players'])
        elif kind == 'result':
            # F7 sends result before directorResult. Listen from page creation.
            r = msg['result']
            self.settled = (r.get('preset') == 'stage' and r.get('settlement') == 'victory'
                            and all(r.get(k) is True for k in ('sandboxRun', 'victory', 'stageComplete'))
                            and all(r.get(k) == 0 for k in ('coins', 'bankedCoins', 'experience', 'runes')))

    def press(self, key, event, kind):
        def matches(raw):
            return json.loads(raw).get('type') == kind

        try:
            with self.ws.expect_event(event, predicate=matches, timeout=5000) as frame:
                self.page.keyboard.press(key)
        except TimeoutError:
            raise Failure(f'{key} 等待 {kind} 超时') from None
        return json.loads(frame.value)

    def director(self, key, action):
        result = self.press(key, 'framereceived', 'directorResult')
        check(result.get('action') == action and result.get('ok') is True, f'{key} 导控回执不符或被拒绝')
        return result

    def visible(self, selector):
        node = self.page.locator(selector)
        try:
            node.wait_for(state='visible')
        except TimeoutError:
            raise Failure(f'未显示 {selector}') from None
        return node

    def shot(self, name):
        path = OUT / f'{self.label}-{name}.jpg'
        self.page.screenshot(path=path, type='jpeg', quality=85, animations='disabled')
        with Image.open(path) as img:
            check(img.size == (self.width, self.height), '截图尺寸不符')
        self.shots.append(path)

    def start(self, url):
        p = self.page
        p.goto(url, wait_until='networkidle', timeout=20000)
        self.visible('#connection.online')
        check(self.authorized, '未获得本轮演示授权')
        self.step = '选角'
        p.locator('.mode-card[data-mode="solo"]').click()
        portraits = p.locator('.portrait-wrap[data-character]')
        check(portraits.count() == 4 and portraits.evaluate_all('''cards => cards.every(c => {
            const img = c.querySelector('img');
            return c.offsetWidth && img.complete && img.naturalWidth > 0;
        })'''), '四职业立绘未全部显示')
        name, primary, secondary, _ = ROLES[self.role]
        p.locator(f'.portrait-wrap[data-character="{self.role}"]').click()
        picked = self.visible('.portrait-wrap[aria-pressed="true"]')
        check(picked.get_attribute('aria-label') == name, '选中职业不符')
        preset = f'#preset-options [data-preset="{self.preset}"]'
        p.locator(preset).click()
        self.visible(preset + '.active')
        if self.preset == 'standard':
            self.shot('select')
        self.step = '开局'
        p.locator('#practice-btn').click()
        self.visible('#game-screen #game-canvas')
        self.visible('#director-bar')
        check(self.started, '实际房间职业或预设与选项不符')
        for slot, name in [('primary', primary), ('secondary', secondary)]:
            tile = self.visible(f'#ability-bar [data-ability="{slot}"]')
            check(tile.locator('b').text_content() == name, '技能栏职业不符')
        p.mouse.move(self.width * .7, self.height / 2)

    def shop(self):
        p = self.page
        self.step = 'B 营地商店'
        self.visible('.clock-hud[data-season="camp"]')
        self.visible('#camp-btn:enabled')
        p.locator('#shop-modal').wait_for(state='hidden')
        p.keyboard.press('KeyB')
        self.visible('#shop-modal .camp-shop-mode')
        check('中央营地' in self.visible('#shop-title').inner_text(), '打开的不是营地商店')
        self.visible('#shop-filters [data-forge-season="summer"]').click()
        self.visible('#shop-filters [data-forge-season="summer"].active')
        items = p.locator('#shop-items .shop-item')
        check(items.count() == 6 and ROLES[self.role][3] in items.locator('h3').all_text_contents(),
              '六个装备栏或本职业夏季武器不符')
        self.visible('#shop-items [data-slot="weapon"][data-camp-action="buy"]')
        self.shot('shop')
        self.step = '关闭商店'
        p.keyboard.press('Escape')
        p.locator('#shop-modal').wait_for(state='hidden')
        self.visible('#camp-btn:enabled')

    def upgrade(self):
        p = self.page
        self.step = 'F2 升级'
        reply = self.director('F2', 'grantLevel')
        self.visible('#choice-modal')
        check(reply.get('level') == 3 and '等级 3' in self.visible('#choice-subtitle').inner_text(),
              '未从舞台初始等级升至三级')
        self.step = '键盘选卡'
        self.visible('#choice-cards button:nth-child(3):enabled')
        cards = p.locator('#choice-cards [data-choice]')
        ids = cards.evaluate_all('nodes => nodes.map(n => n.dataset.choice)')
        check(len(ids) == len(set(ids)) == 3 and all(ids), '升级卡不足三张或重复')
        p.keyboard.press('ArrowRight')
        self.visible('#choice-cards button:nth-child(2):focus[aria-pressed="true"]')
        self.shot('upgrade')
        index = 1 if self.width == 1280 else list(ROLES).index(self.role) % 3
        key = 'Enter' if self.width == 1280 else f'Digit{index+1}'
        sent = self.press(key, 'framesent', 'choose')
        check(sent.get('choiceId') == ids[index], f'{key} 发出的选卡序号不符')
        p.locator('#choice-modal').wait_for(state='hidden')
        p.locator('#xp-label').filter(has_text='等级 3').wait_for(state='attached')

    def skill(self, key, slot):
        self.step = f'{key} 技能就绪'
        selector = f'#ability-bar [data-ability="{slot}"]'
        tile = self.visible(selector + ':enabled:not(.cooling)')
        check(tile.locator('small').text_content() == key, f'{key} 技能键标不符')
        self.step = f'{key} 技能请求'
        # Arm before pressing. Keep the first visible frame, including invalid values,
        # even if the host resumes after this short cooldown has already finished.
        watch = self.page.evaluate_handle("""selector => {
            const watch = {};
            function sample() {
                const tiles = document.querySelectorAll(selector);
                const tile = tiles[0], rect = tile?.getBoundingClientRect();
                if (rect?.width && rect.height && getComputedStyle(tile).visibility === 'visible') {
                    const badges = tile.querySelectorAll('small');
                    watch.value = [tile.getAttribute('aria-label') || '',
                        tiles.length === 1 && badges.length === 1 ? badges[0].textContent : ''];
                } else watch.frame = requestAnimationFrame(sample);
            }
            watch.frame = requestAnimationFrame(sample);
            return watch;
        }""", selector + '.cooling:disabled')
        try:
            sent = self.press('Key' + key, 'framesent', 'ability')
            check(sent.get('slot') == slot, f'{key} 技能槽不符')
            self.step = f'{key} 技能冷却'
            try:
                sample = self.page.wait_for_function('watch => watch.value', arg=watch)
            except TimeoutError:
                raise Failure(f'{key} 未显示可见且禁用的冷却按钮') from None
            try:
                label, seconds = sample.json_value()
            finally:
                sample.dispose()
            check('冷却' in label and re.fullmatch(r'[0-9]+(?:\.[0-9]+)?', seconds) and float(seconds) > 0,
                  f'{key} 未显示有效冷却秒数')
        finally:
            watch.evaluate('watch => cancelAnimationFrame(watch.frame)')
            watch.dispose()

    def skills(self):
        if self.role == 'gale':
            # Verify the prerequisite before an upgrade can add any optional pets.
            if not self.page.locator('.pet-chip').count():
                tile = self.visible('#ability-bar [data-ability="secondary"]:disabled')
                check('先召唤' in tile.inner_text(), '风伴缺少召唤提示')
                self.page.keyboard.press('e')
                self.page.locator('#toast-container').filter(has_text='召唤风灵').wait_for()
            self.skill('R', 'utility')
            self.step = 'R 召唤风灵'
            spirit = self.page.locator('.pet-chip').filter(has_text='风灵')
            spirit.filter(has_text='存活 1').wait_for(state='visible')
        self.skill('Q', 'primary')
        self.step = 'Q 技能截图'
        self.shot('q')
        self.skill('E', 'secondary')
        if self.role == 'gale':
            self.step = 'E 风灵强化标记'
            spirit.filter(has_text='↑').wait_for(state='visible')
        self.step = 'E 技能截图'
        self.shot('e')

    def weapon(self):
        self.step = 'F1 夏区'
        check(self.director('F1', 'teleportSeason').get('season') == 'summer', '未传送至夏区')
        self.visible('.clock-hud[data-season="summer"]')
        self.step = 'F3 武器 HUD'
        check(self.director('F3', 'equipSeasonSet').get('season') == 'summer', '套装与夏区不匹配')
        hud = self.visible('#weapon-hud[data-season="summer"][data-match="match"]')
        check(hud.locator('strong').inner_text() == ROLES[self.role][3]
              and hud.locator('.weapon-match').inner_text() == '本区匹配', '武器名称或匹配提示不符')
        self.visible('#weapon-hud svg')
        self.shot('weapon')

    def result(self):
        self.step = 'F7 演示结算'
        reply = self.director('F7', 'showcaseVictory')
        self.visible('#result-modal')
        check(reply.get('status') == 'victory' and self.settled, '服务端未确认演示通关或存在入账')
        check('演示完成' in self.visible('#result-title').inner_text()
              and '不改动正式存档' in self.visible('#result-sandbox-badge').inner_text()
              and '入账金币 0' in self.visible('#result-experience').inner_text(), '结算提示或入账金额异常')
        self.visible('#result-back')
        self.shot('result')

    def execute(self, url):
        try:
            self.start(url)
            if self.preset == 'standard':
                self.shop()
            else:
                self.upgrade()
                if self.role in ('bloom', 'gale'):
                    self.skills()
                self.weapon()
                self.result()
        except (Failure, Error, ValueError) as exc:
            self.error(str(exc) if isinstance(exc, Failure) else type(exc).__name__)
            if self.authorized:
                with suppress(Error):
                    self.shot(self.preset + '-failed')
        details = ', '.join(f'{reason} ×{n}' for reason, n in self.errors.items())
        print(self.label, self.preset, 'FAIL ' + details if details else 'PASS', flush=True)
        return not self.errors


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--width', type=int, choices=SIZES)
    parser.add_argument('--role', choices=ROLES)
    args = parser.parse_args()
    OUT.mkdir(parents=True, exist_ok=True)
    shots = []
    passed = total = 0
    try:
        with demo() as url, sync_playwright() as pw, closing(pw.chromium.launch(headless=True)) as browser:
            for width in ([args.width] if args.width else SIZES):
                for role in ([args.role] if args.role else ROLES):
                    for preset in ('standard', 'stage'):
                        viewport = {'width': width, 'height': SIZES[width]}
                        with closing(browser.new_context(viewport=viewport, device_scale_factor=1)) as context:
                            run = Run(context.new_page(), width, role, preset, shots)
                            passed += run.execute(url)
                            total += 1
    finally:
        contact(shots)
    print(f'通过 {passed}/{total} 局，截图 {len(shots)} 张')
    return int(passed != total)


if __name__ == '__main__':
    sys.stdout.reconfigure(encoding='utf-8')
    for setting in ('DEBUG', 'PWDEBUG'):
        os.environ.pop(setting, None)
    try:
        sys.exit(main())
    except KeyboardInterrupt:
        sys.exit(130)
    except Exception as exc:
        print('FAIL', str(exc) if isinstance(exc, Failure) else type(exc).__name__)
        sys.exit(2)
