"""单人舞台导控及有时间戳的原屏录制，与双人普通局分开。"""
from 基座 import *
from base64 import b64decode
@contextmanager
def movie(page,folder,rec):
    out=folder/'原帧'
    out.mkdir(exist_ok=True)
    cdp=page.context.new_cdp_session(page)
    frames=[]
    pending=0
    failures=0
    def capture(ev):
        nonlocal pending,failures
        pending+=1
        try:
            if len(frames)<240:
                frames.append((ev['metadata']['timestamp'],ev['data']))
            cdp.send('Page.screencastFrameAck',{'sessionId':ev['sessionId']})
        except Exception:
            failures+=1
        finally:
            pending-=1
    cdp.on('Page.screencastFrame',capture)
    cdp.send('Page.startScreencast',{'format':'jpeg','quality':90,'maxWidth':1280,'maxHeight':720,'everyNthFrame':2})
    try:yield
    finally:
        cdp.remove_listener('Page.screencastFrame',capture)
        cdp.send('Page.stopScreencast')
        end=time.monotonic()+3
        while pending and time.monotonic()<end:page.wait_for_timeout(16)
        require(pending==0 and failures==0,'录帧确认未完成')
        cdp.detach()
        timeline=[]
        for i,(sec,data) in enumerate(frames):
            f=out/f'{i:03d}.jpg'
            f.write_bytes(b64decode(data))
            timeline.append(round((sec-frames[0][0])*1000,2))
        write_json(folder/'时间轴.json',timeline)
        rec['motion']=dict(frames=len(frames),ms=timeline[-1] if timeline else 0,ackErrors=failures,pending=pending)
def show(browser,service,rec,folder):
    with ExitStack() as stack:
        rec['step']='单人舞台开局'
        a=Side(stack,browser,service,'shade',1280,True)
        p=a.page
        rec['before']=service.stats()['profiles']
        try:
            a.select(online=False)
            a.click('#preset-options [data-preset="stage"]')
            a.click('#practice-btn')
            a.hud()
            a.see('#director-bar')
            a.see('#stage-hold[aria-pressed="false"]')
            require(a.room['preset']=='stage' and len(a.room['players'])==1,'导控局房间不符')
            rec['step']='暂停讲解'
            p.keyboard.press('p')
            a.see('#stage-hold[aria-pressed="true"]','继续演示')
            a.hide('#game-menu-modal')
            first=service.stats()['simulation']['time']
            a.shot(folder,'01-讲解暂停')
            p.wait_for_timeout(480)
            require(first==service.stats()['simulation']['time'],'讲解时继续计时')
            p.keyboard.press('p')
            a.see('#stage-hold[aria-pressed="false"]')
            a.until(lambda:service.stats()['simulation']['time']>first+.05)
            rec['checks']+=['独立单人舞台','讲解暂停保持画面且计时冻结','恢复后计时继续']
            rec['step']='升级与选卡'
            a.command('F2','grantLevel')
            a.see('#choice-cards button:nth-child(3):enabled')
            require(p.locator('#choice-cards [data-choice]').count()==3,'卡牌数量异常')
            p.keyboard.press('ArrowRight')
            a.see('#choice-cards button:nth-child(2):focus[aria-pressed="true"]')
            a.shot(folder,'02-选卡')
            p.keyboard.press('Enter')
            a.hide('#choice-modal')
            require(a.sent['choose']==1,'选卡未提交或重复')
            rec['checks'].append('三张卡键盘选中第二张且只交一次')
            rec['step']='夏区与装备'
            require(a.command('F1','teleportSeason')['season']=='summer','夏区传送异常')
            a.see('.clock-hud[data-season="summer"]')
            require(a.command('F3','equipSeasonSet')['season']=='summer','套装异常')
            a.see('#weapon-hud[data-season="summer"][data-match="match"] strong',ROLES['shade'][3])
            a.command('F6','toggleGod')
            p.mouse.move(932,360)
            a.shot(folder,'03-夏区')
            rec['checks'].append('夏区切换与套装匹配')
            rec['step']='展示首领与花影回廊'
            with movie(p,folder,rec):
                p.wait_for_timeout(300)
                require(a.command('F4','summonSeasonBoss')['season']=='summer','展示首领季节不符')
                a.see('#boss-hud')
                rec['boss']=service.stats()['simulation']
                require(rec['boss']['aliveBoss']==1,'未生成展示首领')
                p.wait_for_timeout(400)
                a.command('F5','triggerCoopCombo')
                rec['combo']=service.stats()['simulation']
                require(rec['combo']['zones']>=2 and rec['combo']['teamCue'],'合招触发异常')
                p.wait_for_timeout(350)
                rec['comboText']=p.locator('#combo-banner').inner_text() if p.locator('#combo-banner').is_visible() else ''
                p.wait_for_timeout(2100)
            a.shot(folder,'04-首领与合招')
            require(rec['motion']['frames']>=12 and rec['motion']['ms']>1800,'录制不足')
            rec['checks']+=['夏季展示首领','合招提示与区域','带时间戳的连续画面']
            rec['step']='舞台结束'
            a.command('F7','showcaseVictory')
            a.see('#result-title','演示完成')
            a.see('#result-sandbox-badge','不改动正式存档')
            a.shot(folder,'05-展示结算')
            rec['results']=[a.result]
            r=a.result
            require(r['stageComplete'] and r['sandboxRun'] and r['settlement']=='victory' and r['preset']=='stage' and
                r['showcase']==dict(stops=['summer'],bosses=['summer'],combos=1) and
                all(r[k]==0 for k in ('experience','bankedCoins','coins','runes')),'展示结果或入账异常')
            a.click('#result-back')
            a.hide('#result-modal')
            rec['resultCounts']=[a.received['result']]
            require(rec['resultCounts']==[1] and not a.faults,'演示重复结算或脚本错误')
            rec['checks']+=['演示统计独立于击杀数','演示结算一次且零入账']
        except Exception:
            try:a.shot(folder,'中断')
            except Exception:pass
            raise
        finally:
            rec['errors']=[dict(a.faults)]
            rec['server']=service.stats()
            rec['actions']=a.replies
