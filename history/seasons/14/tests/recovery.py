"""Local browser fault injection. Reuses the packaged coop driver, with synthetic demo identities."""
import json
import sys
import re
import time
from pathlib import Path
from contextlib import closing
from collections import Counter
sys.dont_write_bytecode = True
original = '--original' in sys.argv
if original:
    sys.path.insert(0, str(Path(__file__).resolve().parents[3] / '备份-修改前' / 'tests'))
from coop import Player, start, playing, demo, scratch, sync_playwright, check, Failure

samples = []
def note(name, ok, **data):
    samples.append(dict(name=name, passed=bool(ok), **data))

class Probe(Player):
    gate = None
    damaged = 0
    next_bad = 0
    expected_full = False
    recovery = None
    following = None

    def __init__(self, *a):
        self.counts, self.held = Counter(), []
        self.bad_ids, self.bad_ack = set(), 0
        super().__init__(*a)

    def connect(self, socket):
        super().connect(socket)
        remote = self.server
        def outgoing(raw):
            msg = json.loads(raw)
            kind = msg['type']
            self.counts[kind] += 1
            if kind == 'stateAck' and msg['deliveryId'] in self.bad_ids:
                self.bad_ack += 1
            if kind == self.gate:
                self.held.append((remote, raw))
            else:
                remote.send(raw)
        def incoming(raw):
            msg = json.loads(raw)
            if msg['type'] == 'stateFrame':
                if self.next_bad and msg['base'] is not None:
                    del msg['groups']['effects']
                    self.bad_ids.add(msg['deliveryId'])
                    self.next_bad -= 1
                    self.damaged += 1
                    self.expected_full = True
                    raw = json.dumps(msg, ensure_ascii=False)
                elif self.expected_full and msg['base'] is None:
                    self.expected_full = False
                    self.recovery = msg['seq']
                elif self.recovery and not self.following:
                    self.following = msg['base']
            socket.send(raw)
        socket.on_message(outgoing)
        remote.on_message(incoming)


    def until(self, predicate, seconds=4):
        until = time.monotonic() + seconds
        while not predicate() and time.monotonic() < until:
            self.page.wait_for_timeout(20)
        return bool(predicate())

    def twice(self, selector, kind):
        # Hold the outgoing packet, press twice before any reply, then deliver the first copy.
        self.visible(selector)
        self.gate = kind
        t = time.monotonic()
        self.page.locator(selector).evaluate('(node) => {node.click(); node.click()}')
        self.until(lambda: self.held and time.monotonic() - t >= .24)
        count = len(self.held)
        note(self.label + '·' + selector, count == 1, emitted=count, gate_ms=round((time.monotonic()-t)*1000))
        self.release()
        check(count >= 1, '未提交操作')

    def release(self):
        self.gate = None
        if self.held:
            remote, raw = self.held[0]
            remote.send(raw)
        self.held.clear()

    def click(self, selector):
        kind = {'#ready-btn':'ready', '#start-btn:enabled':'start',
                '#create-btn':'create', '#join-btn':'join', '#quit-run':'abandon',
                '#game-menu-btn':'pause', '#resume-run':'pause',
                '#result-back':'leave'}.get(selector)
        if kind:
            self.twice(selector, kind)
        else:
            super().click(selector)

    def text(self, selector):
        return self.page.locator('#' + selector).text_content().strip()

    def status(self):
        # Whitelist only static connection UI text, never return packet content.
        return {k:self.text(k) for k in ('pause-banner', 'rest-status', 'connection', 'ping-label')}

def scenario(host, guest):
    code = start(host, guest)
    old = guest.player_id
    guest.click('#game-menu-btn')
    guest.visible('#rest-status', '战斗与计时已暂停')
    guest.gate = 'hello'
    guest.server.close()
    guest.socket.close()
    guest.page.locator('#connection.offline').wait_for(state='attached')
    host.visible('#pause-banner', '等待队友重新连接')
    host.click('#game-menu-btn')
    host.visible('#rest-status', '结束本局')
    check(guest.until(lambda: guest.held), '未见自动重连')
    own, other = guest.status(), host.status()
    note('自己掉线时休整和横幅一致，禁用操作',
         '重连' in own['rest-status'] and own['rest-status']==own['pause-banner']
         and guest.page.locator('#quit-run').is_disabled() and guest.page.locator('#resume-run').is_disabled(),
         labels=own)
    note('队友掉线时两处共用倒计时和结算提示',
         '等待队友重新连接' in other['pause-banner'] and other['pause-banner']==other['rest-status']
         and bool(re.search(r'[1-9]\d? 秒后结算', other['pause-banner'])), labels=other)
    before = guest.welcomes
    guest.release()
    guest.online()
    check(guest.until(lambda: guest.welcomes > before), '未恢复原席')
    for p in [host, guest]:
        p.visible('#rest-status', '战斗与计时已暂停')
        note(p.label + '·重连后清掉断线信息',
             p.until(lambda: all('重连' not in s and '重新连接' not in s for s in p.status().values())),
             labels=p.status())
        p.click('#resume-run')
        p.hidden('#game-menu-modal')
    for p in [host,guest]:
        p.hidden('#pause-banner')
    playing(host, guest, code)
    note('原席恢复且没有重复加入', guest.player_id == old and guest.active_room == code
         and guest.counts['join'] == 1 and guest.counts['hello'] == 2,
         hello=guest.counts['hello'], join=guest.counts['join'])
    host.click('#game-menu-btn')
    host.visible('#rest-status', '战斗与计时已暂停')
    host.click('#quit-run')
    for p in [host,guest]:
        p.visible('#result-title', '已结束本局')
    for p in [guest,host]:
        p.click('#result-back')
        p.visible('#create-btn:enabled')
    start(host, guest)
    # Same synthetic demo identity on a second socket. Its close code must stop all retries.
    guest.click('#game-menu-btn')
    guest.visible('#rest-status', '战斗与计时已暂停')
    guest.page.evaluate("""() => {
      const shadow = new WebSocket('ws://'+location.host+'/ws');
      shadow.onopen = () => shadow.send(JSON.stringify({type:'hello',token:sessionStorage.getItem('seasons-token')}));
      window.testReplacement=shadow;
    }""")
    guest.page.locator('#connection.offline').wait_for(state='attached')
    # Observe beyond the normal 1450 ms reconnect deadline, while the temporary toast expires.
    guest.page.wait_for_timeout(3300)
    labels = guest.status()
    note('重复登录停止重试且常驻提示', all('另' in labels[k] and '重连' not in labels[k]
         for k in labels) and guest.counts['hello']==3 and not guest.page.locator('#connection.online').count(),
         labels=labels, hello=guest.counts['hello'])
    # Inject two consecutive malformed tails into the other tab. Delay its resync request.
    host.gate='stateResync'
    host.next_bad=2
    host.until(lambda: host.damaged == 2, 4)
    host.release()
    host.until(lambda: host.following is not None, 4)
    note('连续缺组只请求一次，坏帧不确认，全帧和后续增量可用',
         host.damaged==2 and host.counts['stateResync']==1 and host.bad_ack==0 and
         host.recovery is not None and host.following==host.recovery and not host.errors,
         torn=host.damaged, requests=host.counts['stateResync'], bad_ack=host.bad_ack, full=host.recovery,
         following_base=host.following, errors=sorted(host.errors))
    note('双端无脚本错误或拒绝消息',not host.errors and not guest.errors,errors=sorted(host.errors|guest.errors))

def main():
    try:
        with scratch(), demo() as raw_address, sync_playwright() as pw:
            url = raw_address.partition('?')[0]
            check(re.fullmatch(r'http://127\.0\.0\.1:\d+/',url), '非回环服务')
            with closing(pw.chromium.launch(headless=True)) as browser:
                opts=dict(viewport={'width':1600,'height':900},service_workers='block',reduced_motion='reduce')
                with closing(browser.new_context(**opts)) as a, closing(browser.new_context(**opts)) as b:
                    scenario(Probe(a,url,'房主'),Probe(b,url,'队友'))
    except Exception as exc:
        note('流程异常',False,issue=str(exc) if isinstance(exc,Failure) else type(exc).__name__,
             at=[t.lineno for t in __import__('traceback').extract_tb(exc.__traceback__) if t.filename==__file__])
    summary=dict(baseline=original, total=len(samples),passed=sum(r['passed'] for r in samples))
    summary['failed']=summary['total']-summary['passed']
    print(json.dumps(dict(summary=summary,samples=samples),ensure_ascii=False,indent=2))
    return int(bool(summary['failed']))
if __name__=='__main__':
    sys.stdout.reconfigure(encoding='utf-8')
    sys.exit(main())
