"""在同一战斗时刻记录暂停、队友视野和双方结算。只读时钟，不向游戏注入时间。"""
from 矩阵 import *
def run(browser,batch,suite,target):
    app,mode,root=location(batch,target)
    folder=root/suite/target
    folder.mkdir(parents=True,exist_ok=False)
    rec=dict(started=now(),target=target,checks=[],selection={},clientSHA=digest(app/'public/app.js'),serverSHA=digest(app/'server.js'))
    with tempfile.TemporaryDirectory(dir=TEMP) as tmp,Instance(app,mode,tmp,False) as svc,ExitStack() as stack:
        a=Side(stack,browser,svc,'shade',1280)
        b=Side(stack,browser,svc,'bloom',1280)
        for role in ROLES:
            a.role=role
            a.select()
            a.page.wait_for_timeout(400)
            rec['selection'][role]=a.see('#upgrade-btn small','用存档金币和铭文养成').evaluate("""el=>{
              const box=el.getBoundingClientRect();
              let clip=0;
              for(let node=el.parentElement;node;node=node.parentElement) {
                const r=node.getBoundingClientRect(),style=getComputedStyle(node);
                if(style.overflowY!=='visible')clip=Math.max(clip,box.bottom-r.bottom,r.top-box.top);
              }
              return {top:box.top,bottom:box.bottom,clip:Math.max(0,clip,box.bottom-innerHeight),fit:el.scrollWidth<=el.clientWidth+1};
            }""")
            a.shot(folder,'选人-'+ROLES[role][0])
        a.role='shade'
        code=pair_start(a,b,'standard',folder,rec)
        check_room(a,b,'standard',code)
        route(a,b,svc,folder,rec)
        a.until(lambda:svc.stats()['simulation']['time']>2.65)
        a.click('#game-menu-btn')
        a.see('#rest-status','战斗与计时已暂停')
        b.see('#pause-banner','队友暂停了游戏')
        a.page.wait_for_timeout(360)
        rec['frozen']=svc.stats()['simulation']['time']
        rec['rest']=a.see('#rest-summary b').inner_text().split('/')[0].strip()
        rec['hud']=b.see('#run-clock').inner_text().split('/')[0].strip()
        a.shot(folder,'A-房主暂停')
        b.shot(folder,'B-队友战斗栏')
        require(rec['frozen']==svc.stats()['simulation']['time'],'游戏计时没有冻结')
        a.click('#quit-run')
        for s in (a,b):
            s.see('#result-title','已结束本局')
        a.shot(folder,'C-房主结算')
        b.shot(folder,'D-队友结算')
        rec['result']=[s.see('#result-time').inner_text().strip() for s in (a,b)]
        rec['seconds']=[s.result['time'] for s in (a,b)]
        rec['counts']=[s.received['result'] for s in (a,b)]
        rec['errors']=[dict(s.faults) for s in (a,b)]
        require(rec['counts']==[1,1] and not any(rec['errors']) and all(abs(v-rec['frozen'])<.001 for v in rec['seconds']),'结算时刻与暂停有偏差')
        require(.5<=rec['frozen']%1<1,'未命中取整差异区间')
        rec['clockMatch']=len(set([rec['rest'],rec['hud'],*rec['result']]))==1
        rec['ended']=now()
        rec['shots']={f.name:digest(f) for f in folder.glob('*.jpg')}
        write_json(folder/'时刻.json',rec)
        print(target,rec['selection'],rec['frozen'],rec['rest'],rec['hud'],rec['result'],rec['clockMatch'],flush=True)
if __name__=='__main__':
    parser=argparse.ArgumentParser()
    parser.add_argument('--batch',default='1218-独验')
    parser.add_argument('--suite',required=True)
    opt=parser.parse_args()
    require(re.fullmatch(r'[\w-]{1,40}',opt.suite),'轮次无效')
    with browser_session() as browser:
        for target in ['new-dev','new-demo']:run(browser,opt.batch,opt.suite,target)
