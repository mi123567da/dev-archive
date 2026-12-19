"""两个隔离会话，普通玩家流程。只用键鼠、UI 和传输层故障，服务读数仅观测。"""
from 基座 import *
def pair_start(a,b,preset,folder,rec):
    for side in (a,b):side.select()
    require(a.info['playerId']!=b.info['playerId'],'身份未分离')
    a.click('#preset-options [data-preset="'+preset+'"]')
    a.see('#preset-options [data-preset="'+preset+'"].active')
    a.shot(folder,'01-选择')
    a.click('#create-btn')
    code=a.see('#lobby-code').inner_text().strip()
    require(code and code==a.room['code'],'房间码不一致')
    b.see('#room-code').fill(code)
    b.click('#join-btn')
    for side in (a,b):
        side.see('#lobby-stage','标准征途' if preset=='standard' else '舞台演示')
        side.see('#lobby-players .lobby-player:not(.empty):nth-child(2)')
    b.hide('#start-btn')
    a.see('#start-btn:disabled')
    a.click('#ready-btn')
    b.see('#lobby-players .ready')
    a.see('#start-btn:disabled')
    b.click('#ready-btn')
    for side in (a,b):side.see('#lobby-players .ready + .ready')
    a.click('#start-btn:enabled')
    for side in (a,b):
        side.hud()
    if preset=='stage':
        for side in (a,b):
            side.see('.clock-hud:not([data-season="camp"])')
            side.page.keyboard.down('s')
            try:side.see('.clock-hud[data-season="camp"]')
            finally:side.page.keyboard.up('s')
        rec['checks'].append('舞台在营地外出生并分别走回营地')
    for side in (a,b):
        side.see('#camp-btn:enabled')
    rec['checks']+=['两份独立身份与四张立绘','版本默认节奏和所选模式','双方准备后解锁房主出发','两端职业及技能栏']
    return code
def check_room(a,b,preset,code):
    roles={s.info['playerId']:s.role for s in (a,b)}
    for side in (a,b):
        r=side.room
        require(r['code']==code and r['preset']==preset and r['status']=='playing' and r['hostId']==a.info['playerId']
            and len(r['players'])==2 and {p['id']:p['character'] for p in r['players'] if p['connected']}==roles,'两端房间或席位不符')
def shop(a,b,folder,rec):
    b.page.keyboard.press('KeyB')
    b.see('#shop-modal .camp-shop-mode')
    a.see('#pause-banner','队友正在交易')
    a.hide('#shop-modal')
    b.click('#shop-filters [data-forge-season="summer"]')
    b.see('#shop-items h3',ROLES[b.role][3])
    require(b.page.locator('#shop-items .shop-item').count()==6,'营地货架不足六件')
    b.shot(folder,'02-夏季营地')
    b.click('#shop-items [data-slot="weapon"][data-camp-action="buy"]:enabled')
    b.see('#shop-items [data-slot="weapon"][data-camp-action="upgrade"]')
    b.click('#shop-modal [data-close="shop-modal"]')
    b.hide('#shop-modal')
    a.hide('#pause-banner')
    b.see('#weapon-hud[data-season="summer"] strong',ROLES[b.role][3])
    b.shot(folder,'03-已装备')
    rec['checks']+=['键盘打开六槽商店','队友仅见交易提示','夏季武器购买与装备反馈']
def route(a,b,service,folder,rec):
    for side in (a,b):
        side.page.keyboard.down('d')
        side.page.keyboard.down('w')
    try:
        for side in (a,b):
            side.until(lambda:'中央营地' not in side.page.locator('#stage-hud').text_content())
    finally:
        for side in (a,b):
            side.page.keyboard.up('w')
            side.page.keyboard.up('d')
    a.until(lambda:service.stats()['simulation']['time']>.15)
    rec['startField']=service.stats()['simulation']
    for side in (a,b):
        side.see('.clock-hud:not([data-season="camp"])')
    a.shot(folder,'04-出营')
    a.click('#game-menu-btn')
    a.see('#rest-status','战斗与计时已暂停')
    b.see('#pause-banner','队友暂停了游戏')
    frozen=service.stats()['simulation']['time']
    a.page.wait_for_timeout(350)
    require(frozen==service.stats()['simulation']['time'],'休整未冻结')
    a.click('#resume-run')
    for side in (a,b):side.hide('#pause-banner')
    a.until(lambda:service.stats()['simulation']['time']>frozen+.15)
    rec['checks']+=['键盘双人离营和计时启动','暂停冻结与继续']
def perf(a,b,service,folder,rec,browser):
    stats=service.stats()
    a.begin()
    b.begin()
    a.page.wait_for_timeout(3200)
    rec['frames']={'host':a.performance(),'guest':b.performance()}
    post=service.stats()
    rec['fieldAfter']=post['simulation']
    rec['fieldBefore']=stats['simulation']
    rec['networkDelta']={k:v-stats['network'][k] for k,v in post['network'].items()}
    rec['serverRssMiB']=round(post['rss']/1048576,2)
    require(post['simulation']['time']>stats['simulation']['time']+.1 and rec['networkDelta']['statePackets']>5,'战斗区计时或快照停滞')
    rec['checks']+=['双端原始帧间隔与服务战斗状态推进']
    if a.role=='shade' and rec['preset']=='standard':rec['gpu']=gpu_sample(browser)
def weak(a,b,preset,code,service,folder,rec):
    # Outbound delay on one browser. Then discard state acknowledgements, allowing the window to fill.
    x,y=(b,a) if a.role=='shade' else (a,b)
    old=x.info['playerId'];before=x.received['welcome']
    phase=rec['weak']={'side':'guest' if x==b else 'host','injectedMs':140}
    x.page.evaluate('s30.lag=140')
    try:
        x.page.mouse.move(443,272)
        # Both players departed toward the upper right. Walking left can re-enter camp,
        # which freezes the game independently of the transport being repaired.
        x.page.keyboard.down('w')
        x.page.wait_for_timeout(170)
        x.page.keyboard.up('w')
        x.page.wait_for_timeout(1050)
    finally:x.page.evaluate('s30.lag=0')
    x.page.wait_for_timeout(180)
    lag=x.page.evaluate('s30.late.slice()')
    phase.update(samples=len(lag),p50ms=metric(lag,.5),p95ms=metric(lag),delaysMs=[round(v,1) for v in lag])
    require(len(lag)>=3 and metric(lag,.5)>=125,'延时样本不足')
    actors=service.stats()['simulation']['actors']
    phase['distanceFromCamp']=[round(math.hypot(px-2400,py-1600),1) for _,px,py,_ in actors]
    require(min(phase['distanceFromCamp'])>155,'掉线前有人走回营地')
    n=service.stats()['network']
    x.page.evaluate('s30.block=true')
    x.page.wait_for_timeout(900)
    end=service.stats()['network']
    phase.update(ackDropped=x.page.evaluate('s30.held'),skipped=end['skippedSnapshots']-n['skippedSnapshots'])
    require(phase['ackDropped']>=1 and phase['skipped']>0,'确认抑制未生效')
    phase['beforeFull']=x.page.evaluate('s30.full')
    rec['checks']+=['单端上行延时','丢弃客户端确认触发服务跳帧']
    t=time.perf_counter()
    x.page.evaluate('()=>{s30.block=false;s30.drop()}')
    y.see('#pause-banner','等待队友重新连接')
    require(any(p['id']==old and not p['connected'] for p in y.room['players']),'服务未确认离线')
    phase['waitText']=y.page.locator('#pause-banner').inner_text()
    frozen=service.stats()['simulation']['time']
    y.shot(folder,'05-队友等待')
    phase['pausedTime']=frozen
    phase['frozenObserved']=frozen==service.stats()['simulation']['time']
    require(phase['frozenObserved'],'掉线等待未冻结')
    x.until(lambda:x.received['welcome']>before)
    phase['welcomeMs']=round((time.perf_counter()-t)*1000,1)
    x.page.locator('#connection.online').wait_for(state='attached')
    for side in (a,b):side.hide('#pause-banner')
    x.until(lambda:x.page.evaluate('s30.full')>phase['beforeFull'])
    phase['afterFull']=x.page.evaluate('s30.full')
    check_room(a,b,preset,code)
    require(x.info['playerId']==old and x.info['activeRoomCode']==code and x.sent['hello']==2 and
            a.sent['create']==1 and b.sent['join']==1 and a.sent['start']==1,'未原席恢复或重复操作')
    x.until(lambda:service.stats()['simulation']['time']>frozen+.15)
    phase.update(rejoinedSameSeat=True,afterTime=service.stats()['simulation']['time'],create=a.sent['create'],join=b.sent['join'],start=a.sent['start'])
    x.shot(folder,'06-原席继续')
    rec['checks']+=['断线对端收到等待','断线冻结','原席自动回房和全帧恢复','无重复开局且计时继续']
def settle(a,b,preset,folder,rec):
    a.click('#game-menu-btn')
    a.see('#rest-status','战斗与计时已暂停')
    a.click('#quit-run')
    for side in (a,b):
        side.see('#result-modal #result-title','已结束本局')
        r=side.result
        require(r and r['preset']==preset and r['settlement']=='abandoned' and r['sandboxRun']==(preset=='stage'),'主动结算不符')
        if preset=='stage':require(all(r[k]==0 for k in ('experience','bankedCoins','coins','runes')),'舞台入账异常')
        else:require(bool(r['sessionOnly'])==(a.mode=='demo'),'标准存档口径不符')
    rec['results']=[a.result,b.result]
    require(a.result['time']==b.result['time'] and a.result['time']>0,'结算时刻不一致')
    a.shot(folder,'07-房主结算')
    b.shot(folder,'08-队友结算')
    rec['displayClocks']=[{'hud':s.page.locator('#run-clock').text_content().split('/')[0].strip(),
                           'result':s.page.locator('#result-time').text_content().strip()} for s in (a,b)]
    for side in (b,a):
        side.click('#result-back')
        side.hide('#result-modal')
        side.see('#create-btn:enabled')
        require(side.received['result']==1,'结算不唯一')
    rec['resultCounts']=[a.received['result'],b.received['result']]
    rec['checks']+=['双方主动结束各一次','同一时刻结算和收益隔离','双方返回大厅']
