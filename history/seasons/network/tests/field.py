"""Second pass on a running battle clock, with the host losing its transport."""
from recovery import Probe, samples, note, start, check, scratch, demo, sync_playwright, closing, json, sys, re, Failure

class Fighter(Probe):
    def click(self, selector):
        from coop import Player
        Player.click(self, selector)

    def clock(self):
        return self.text('run-clock').partition('/')[0].strip()

    def depart(self):
        self.page.keyboard.down('w')
        try:
            check(self.until(lambda:'中央营地' not in self.text('stage-hud'),6),self.label+' 未离开营地')
        finally:
            self.page.keyboard.up('w')

def field(host, ally):
    code=start(host,ally)
    identity=host.player_id
    begin=host.clock()
    for p in [host,ally]:
        p.depart()
    check(host.until(lambda:host.clock()!=begin and '暂停' not in host.text('run-clock')), '战斗计时未启动')
    note('两端均在营地外，计时已开始',all('中央营地' not in p.text('stage-hud') for p in [host,ally]),clock=host.clock())
    host.gate='hello'
    host.server.close()
    host.socket.close()
    host.visible('#pause-banner','你的连接已中断')
    ally.visible('#pause-banner','等待队友重新连接')
    ally.click('#game-menu-btn')
    ally.visible('#rest-status','等待队友重新连接')
    frozen=ally.clock()
    check(host.until(lambda:host.held,5),'未收到自动回房请求')
    def peer_consistent():
        return ally.text('pause-banner')==ally.text('rest-status') and '秒后结算' in ally.text('rest-status')
    note('战斗区掉线与队友等待区分，休整和横幅同步',ally.until(peer_consistent) and '你的连接' in host.text('pause-banner'),
         own=host.text('pause-banner'), peer=ally.text('pause-banner'), rest=ally.text('rest-status'))
    note('等待时战斗计时冻结',ally.clock()==frozen,before=frozen,after=ally.clock())
    host.release()
    host.online()
    host.visible('#pause-banner','队友暂停了游戏')
    ally.visible('#rest-status','战斗与计时已暂停')
    note('原房主回原席，保留队友手动暂停',host.player_id==identity and host.active_room==code and
         host.room['hostId']==identity and host.counts['create']==1 and host.counts['start']==1 and host.counts['hello']==2)
    ally.click('#resume-run')
    for p in [host,ally]:
        p.hidden('#pause-banner')
    note('恢复后计时继续',host.until(lambda:host.clock()!=frozen and '暂停' not in host.text('run-clock')),before=frozen,after=host.clock())
    host.click('#game-menu-btn')
    host.visible('#rest-status','战斗与计时已暂停')
    host.click('#quit-run')
    for p in [host,ally]:
        p.visible('#result-title','已结束本局')
    host.twice('#result-retry','continue')
    for p in [host,ally]:
        p.visible('#lobby-code')
        p.click('#ready-btn')
    host.click('#start-btn:enabled')
    for p in [host,ally]:
        p.visible('#camp-btn:enabled')
        p.hidden('#pause-banner')
        p.healthy()
    note('同一连接重开，首帧直接可用',all(p.room['code']==code and p.room['status']=='playing' and
         p.counts['stateResync']==0 for p in [host,ally]),resync=[p.counts['stateResync'] for p in [host,ally]])

def main():
    try:
        with scratch(),demo() as addr,sync_playwright() as pw:
            url=addr.partition('?')[0]
            check(re.fullmatch(r'http://127\.0\.0\.1:\d+/',url),'非本机地址')
            with closing(pw.chromium.launch(headless=True)) as browser:
                opts=dict(viewport={'width':1600,'height':900},service_workers='block',reduced_motion='reduce')
                with closing(browser.new_context(**opts)) as a, closing(browser.new_context(**opts)) as b:
                    field(Fighter(a,url,'房主'),Fighter(b,url,'队友'))
    except Exception as exc:
        note('战斗区复测中断', False, issue=str(exc) if isinstance(exc,Failure) else type(exc).__name__,
             at=[t.lineno for t in __import__('traceback').extract_tb(exc.__traceback__) if t.filename==__file__])
    summary=dict(total=len(samples),passed=sum(r['passed'] for r in samples))
    summary['failed']=summary['total']-summary['passed']
    print(json.dumps(dict(summary=summary,samples=samples),ensure_ascii=False,indent=2))
    return int(bool(summary['failed']))
if __name__=='__main__':
    sys.stdout.reconfigure(encoding='utf-8')
    sys.exit(main())
