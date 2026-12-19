"""执行四种构建的普通双端用例，另跑独立的导控演示。每场一份独立 JSON。"""
import argparse
from 双端 import *
TARGETS=['orig-dev','new-dev','orig-demo','new-demo']
CASES=['standard-shade','stage-shade','standard-gale','stage-gale']
def dual(browser,service,rec,folder):
    arole=rec['role']
    brole={'shade':'bloom','gale':'blade'}[arole]
    preset=rec['preset']
    with ExitStack() as stack:
        rec['step']='开两个隔离页面'
        a=Side(stack,browser,service,arole,rec['width'])
        b=Side(stack,browser,service,brole,rec['width'])
        rec.update(roles=[arole,brole],readyMs=[a.start_ms,b.start_ms])
        try:
            rec['step']='选角和房间'
            code=pair_start(a,b,preset,folder,rec)
            check_room(a,b,preset,code)
            state=service.stats()
            s=state['simulation']
            require(s['preset']==preset and (s['limit'],s['bosses'])==((720,8) if preset=='standard' else (210,4))
                and len(s['actors'])==2 and not any(p[-1] for p in s['actors']),'时长或人数不符合')
            rec['rules']=[s['limit'],s['bosses']]
            rec['before']=state['profiles']
            rec['step']='营地'
            shop(a,b,folder,rec)
            rec['step']='移动和暂停'
            route(a,b,service,folder,rec)
            rec['step']='战斗采样'
            perf(a,b,service,folder,rec,browser)
            rec['step']='弱网和回房'
            weak(a,b,preset,code,service,folder,rec)
            rec['step']='结算'
            settle(a,b,preset,folder,rec)
            rec['step']='验存档'
            require(not a.faults and not b.faults,'页面报错或非回环请求')
        except Exception:
            for name,side in [('A',a),('B',b)]:
                try:side.shot(folder,name+'-中断')
                except Exception:pass
            raise
        finally:
            rec['errors']=[dict(a.faults),dict(b.faults)]
            rec['acks']=[a.sent['stateAck'],b.sent['stateAck']]
            rec['server']=service.stats()
def record_case(browser,env,batch,suite,target,case):
    app,mode,root=location(batch,target)
    location_dir=root/suite/target/case
    location_dir.mkdir(parents=True,exist_ok=True)
    file=location_dir/'实测.json'
    require(not file.exists(),'请更换轮次名')
    preset,role=case.split('-')
    director=preset=='show'
    rec=dict(target=target,preset='stage' if director else preset,role=role,case=case,started=now(),
        environment=env,width=1280 if role=='shade' else 1024,serverSHA=digest(app/'server.js'),clientSHA=digest(app/'public/app.js'),checks=[],passAll=False)
    try:
        with tempfile.TemporaryDirectory(dir=TEMP) as tmp:
            rec['step']='服务启动'
            with Instance(app,mode,tmp,director) as service:
                rec.update(host=service.start['address'],mode=mode,version=service.start['version'])
                require(service.start['profiles']['count']==0,'初始档案不为空')
                if director:
                    from 舞台 import show
                    show(browser,service,rec,location_dir)
                else:dual(browser,service,rec,location_dir)
                rec['step']='服务退出和复开'
                end=service.stats()['profiles']
                rec['after']=end
                if rec['preset']=='stage':
                    require(end==rec['before'],'舞台档案意外变化')
                if mode=='demo':require(not list(Path(tmp).iterdir()),'演示版写入测试目录')
                else:require(end['onDisk'] and end['count']==(1 if director else 2),'开发档案落盘异常')
            with Instance(app,mode,tmp,False) as restarted:
                rec['afterRestart']=restarted.start['profiles']
                require((rec['afterRestart']==end if mode=='dev' else rec['afterRestart']==service.start['profiles']),'服务重启档案异常')
            rec['checks'].append('重启后开发测试档保留或演示清空')
        rec.update(passAll=True,step='完成')
    except Exception as exc:
        rec['error']=issue(exc)
    rec['ended']=now()
    write_json(file,rec)
    print(target,case,rec['passAll'],rec['step'],rec.get('error',''),rec.get('errors',''),flush=True)
    return rec['passAll']
def main():
    p=argparse.ArgumentParser()
    p.add_argument('--batch',default='1218-独验')
    p.add_argument('--suite',required=True)
    p.add_argument('--targets',nargs='+',choices=TARGETS,default=TARGETS)
    p.add_argument('--cases',nargs='+',choices=CASES+['show-shade'],default=CASES+['show-shade'])
    p.add_argument('--stop',action='store_true')
    opt=p.parse_args()
    require(re.fullmatch(r'[\w-]{1,40}',opt.suite),'轮次名无效')
    ok=True
    with browser_session() as browser:
        env=environment(browser)
        for case in opt.cases:
            for target in opt.targets:
                passed=record_case(browser,env,opt.batch,opt.suite,target,case)
                if not passed and opt.stop:return 1
                ok=ok and passed
    return 0 if ok else 1
if __name__=='__main__':sys.exit(main())
