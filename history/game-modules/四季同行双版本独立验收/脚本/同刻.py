"""S11 联审补拍。只动测试端下一次重连调度，服务仍用正常时钟。"""
from 矩阵 import *
from base64 import b64decode
from itertools import product
@contextmanager
def burst(side):
    p=side.page
    c=p.context.new_cdp_session(p)
    frames=[]
    pending=0
    failures=0
    def onframe(ev):
        nonlocal pending,failures
        pending+=1
        try:
            frames.append((ev['metadata']['timestamp'],ev['data']))
            c.send('Page.screencastFrameAck',{'sessionId':ev['sessionId']})
        except Exception:failures+=1
        finally:pending-=1
    c.on('Page.screencastFrame',onframe)
    c.send('Page.startScreencast',{'format':'jpeg','quality':90,'maxWidth':1280,'maxHeight':720,'everyNthFrame':1})
    try:yield frames
    finally:
        c.remove_listener('Page.screencastFrame',onframe)
        c.send('Page.stopScreencast')
        side.until(lambda:pending==0)
        c.detach()
        require(failures==0 and frames,'未能成对取帧')
def view(side):
    return side.page.evaluate("""()=>{
      const at=id=>document.getElementById(id);
      const show=id=>!!at(id).getClientRects().length;
      return {online:at('connection').classList.contains('online'),menu:show('game-menu-modal'),
       quitDisabled:show('quit-run')?at('quit-run').disabled:null, result:show('result-modal'),
       banner:show('pause-banner')?at('pause-banner').innerText:'',time:at('run-clock').innerText.split('/')[0].trim(),
       message:show('rest-status')?at('rest-status').innerText:'',pet:at('pet-hud').innerText,
       hint:document.querySelector('[data-hint="summon"]')?.innerText||''};
    }""")
def capture(a,b,folder,rec,phase):
    a.page.wait_for_timeout(200)
    va,vb=view(a),view(b)
    with burst(a) as x,burst(b) as y:
        a.page.wait_for_timeout(220)
    u,v=min(product(x,y),key=lambda z:abs(z[0][0]-z[1][0]))
    record={'phase':phase,'differenceMs':round(abs(u[0]-v[0])*1000,3)}
    for key,(stamp,bytes64),info in [('房主',u,va),('队友',v,vb)]:
        f=folder/(phase+'-'+key+'.jpg')
        f.write_bytes(b64decode(bytes64))
        with Image.open(f) as im:
            require(im.size==(1280,720),'视口异常')
            im.verify()
        record[key]=dict(frameTime=stamp,filename=f.name,sha256=digest(f),state=info)
    rec['pairs'].append(record)
    print(rec['target'],phase,record['differenceMs'],va['banner'],vb['banner'],flush=True)
    return va,vb
def disconnect(x,y):
    x.page.evaluate("""()=>{
      const native=window.setTimeout;
      window.setTimeout=function(callback,ms,...args){
        if(callback?.name==='connect'){
          window.setTimeout=native;
          s30.reconnect=()=>callback(...args);
          s30.retryMs=ms;
          return 0;
        }
        return native(callback,ms,...args);
      };
      s30.drop();
    }""")
    x.see('#pause-banner','你的连接已中断')
    y.see('#pause-banner','等待队友重新连接')
    require(x.page.evaluate('typeof s30.reconnect==="function"'),'未能暂停重连')
def take(browser,batch,suite,target):
    app,mode,root=location(batch,target)
    folder=root/suite/target
    folder.mkdir(parents=True,exist_ok=False)
    expire=mode=='demo'
    rec={'target':target,'checks':[],'pairs':[],'passAll':False,'started':now(),
         'serverSHA':digest(app/'server.js'),'clientSHA':digest(app/'public/app.js')}
    try:
        with tempfile.TemporaryDirectory(dir=TEMP) as tmp,Instance(app,mode,tmp,False) as svc,ExitStack() as stack:
            a=Side(stack,browser,svc,'gale',1280)
            b=Side(stack,browser,svc,'blade',1280)
            rec.update(roles=[a.role,b.role],host=svc.start['address'])
            code=pair_start(a,b,'standard',folder,rec)
            check_room(a,b,'standard',code)
            a.click('#game-menu-btn')
            a.see('#rest-status','战斗与计时已暂停')
            b.see('#pause-banner','队友暂停')
            capture(a,b,folder,rec,'01-休整')
            a.click('#resume-run')
            for s in (a,b):s.hide('#pause-banner')
            route(a,b,svc,folder,rec)
            a.page.keyboard.press('e')
            a.see('#toast-container [data-hint="summon"]','召唤风灵')
            a.shot(folder,'提示-无风灵')
            require('风灵' not in view(a)['pet'],'召唤提示冲突')
            a.page.keyboard.press('r')
            a.see('#pet-hud','存活 1')
            rec['summon']=view(a)
            require(not rec['summon']['hint'],'召唤后仍提示')
            a.shot(folder,'提示-有风灵')
            a.until(lambda:svc.stats()['simulation']['enemies']>0,timeout=12)
            capture(a,b,folder,rec,'02-战斗')
            x,y=(a,b) if expire else (b,a)
            rec['offline']='房主' if expire else '队友'
            pid=x.info['playerId']
            started=time.monotonic()
            disconnect(x,y)
            frozen=svc.stats()['simulation']['time']
            f,g=capture(a,b,folder,rec,'03-断线')
            require(f['online']!=g['online'] and '90 秒' in view(y)['banner'],'等待提示有误')
            x.click('#game-menu-btn')
            x.see('#quit-run:disabled')
            y.click('#game-menu-btn')
            y.see('#quit-run:enabled')
            a.page.wait_for_timeout(1030)
            capture(a,b,folder,rec,'04-倒计时')
            require('重连' in view(x)['message'] and '等待队友' in view(y)['message'],'休整提示有误')
            require(view(x)['quitDisabled'] and not view(y)['quitDisabled'],'离线方仍能结束')
            require(svc.stats()['simulation']['time']==frozen,'等待期间战斗时钟未冻结')
            rec['checks']+=['原屏休整与战斗对照','风灵存活时清除提示','等待冻结','掉线方结束禁用及在线方可结束']
            if expire:
                y.until(lambda:' 2 秒后' in view(y)['message'],timeout=96)
                capture(a,b,folder,rec,'05-临界')
                require(svc.stats()['simulation']['time']==frozen,'断线期间未冻结')
                y.see('#result-title','已结束本局')
                rec['realMs']=round((time.monotonic()-started)*1000,1)
                require(89990<rec['realMs']<95000 and not x.result,'到期结算时刻异常')
                capture(a,b,folder,rec,'06-到期')
            x.page.evaluate('()=>{s30.reconnect()}')
            x.until(lambda:x.received['welcome']==2)
            require(x.info['playerId']==pid,'回房身份变化')
            if expire:
                x.see('#result-title','已结束本局')
                require(not x.info['activeRoomCode'] and all(s.result['settlement']=='abandoned' for s in (a,b)),'到期重连状态异常')
                rec['checks'].append('到期后原身份仅回结算')
            else:
                check_room(a,b,'standard',code)
                for s in (a,b):
                    if s.page.locator('#game-menu-modal').is_visible():s.click('#resume-run:enabled')
                for s in (a,b):s.hide('#pause-banner')
                a.until(lambda:svc.stats()['simulation']['time']>frozen+.2)
                capture(a,b,folder,rec,'05-原席继续')
                rec['checks'].append('原席重连后横幅消失和恢复计时')
                a.click('#game-menu-btn')
                a.see('#rest-status','战斗与计时已暂停')
                a.click('#quit-run')
                for s in (a,b):s.see('#result-title','已结束本局')
            a.page.wait_for_timeout(700)
            capture(a,b,folder,rec,'07-双方结算')
            rec['resultCounts']=[s.received['result'] for s in (a,b)]
            rec['results']=[s.result for s in (a,b)]
            rec['errors']=[dict(s.faults) for s in (a,b)]
            require(rec['resultCounts']==[1,1] and not any(rec['errors']),'结算次数异常或页面报错')
            require(all(not view(s)['hint'] and not view(s)['banner'] for s in (a,b)),'结算仍有提示')
            rec['checks'].append('结算各一次且横幅与召唤提示消失')
            rec['passAll']=True
    except Exception as e:
        rec['error']=issue(e)
        print(rec['error'],flush=True)
    finally:
        rec['ended']=now()
        write_json(folder/'取证.json',rec)
    return rec['passAll']
if __name__=='__main__':
    parser=argparse.ArgumentParser()
    parser.add_argument('--batch',default='1218-独验')
    parser.add_argument('--suite',required=True)
    parser.add_argument('--targets',nargs='+',choices=['new-dev','new-demo'],default=['new-dev','new-demo'])
    opt=parser.parse_args()
    require(re.fullmatch(r'[\w-]{1,40}',opt.suite),'轮次无效')
    with browser_session() as browser:
        sys.exit(0 if all(take(browser,opt.batch,opt.suite,t) for t in opt.targets) else 1)
