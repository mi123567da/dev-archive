"""复算每个断言、截图、帧间隔、结算及证据路径，生成离线表格和原速回放。"""
from 矩阵 import *
from 解压 import csvwrite,group
LABEL={'orig-dev':'原开发','new-dev':'整合开发','orig-demo':'原演示','new-demo':'整合演示'}
def load(p):return json.loads(p.read_text(encoding='utf8'))
def summarize(batch,suite,film):
    for part in [suite,film]:require(re.fullmatch(r'[\w-]{1,40}',part),'批号无效')
    out,ex,root=batch_paths(batch)
    matrix=[];net=[];perf=[];clocks=[];videos={};images=[];summary={};movies=[]
    require((root/'候选包校验.json').is_file(),'缺少候选核验')
    for k,obj in load(root/'候选包校验.json').items():require(obj['sha256']==digest(out/obj['zip']),'交付包变化')
    for target in TARGETS:
        label=LABEL[target]; app,mode,_=location(batch,target)
        dts=[];lags=[];recover=[];hits=0;dedicated=None;shared=None;hostfps=[]
        for case in CASES+['show-shade']:
            show=case.startswith('show')
            folder=root/(film if show else suite)/target/case
            source=folder/'实测.json'
            data=load(source)
            require(data['passAll'] and data['target']==target and data['case']==case and data['mode']==mode and data['host']=='127.0.0.1','测试有失败')
            require(data['serverSHA']==digest(app/'server.js') and data['clientSHA']==digest(app/'public/app.js'),'应用文件已变')
            require(all(not f for f in data['errors']) and len(data['checks'])>=(10 if show else 20),'检查点不足')
            require(data['resultCounts']==([1] if show else [1,1]),'重复结果')
            require(data['afterRestart']==data['after'] if mode=='dev' else not data['afterRestart']['count'] and not data['after']['onDisk'],'存档断言失败')
            if data['preset']=='stage':require(data['before']==data['after'],'展示入账')
            photos=sorted(folder.glob('*.jpg'))
            require(len(photos)==(5 if show else 8),'截图数不符')
            if show:
                times=load(folder/'时间轴.json')
                frames=sorted((folder/'原帧').glob('*.jpg'))
                require(len(times)==len(frames)==data['motion']['frames'] and all(b>a for a,b in zip(times,times[1:])) and
                        data['motion']['pending']==data['motion']['ackErrors']==0,'连续帧不完整')
                require(data['combo']['aliveBoss']==1 and data['combo']['zones']>=2 and
                      data['results'][0]['showcase']['combos']==1 and data['results'][0]['bankedCoins']==0,'展示记录无效')
                videos[target]=dict(times=times,base=folder.relative_to(root).as_posix()+'/原帧/')
                movies.append([label,len(frames),times[-1],data['comboText'],data['results'][0]['bossKills'],data['results'][0]['bankedCoins'],str(source)])
                photos+=frames
            for f in photos:
                with Image.open(f) as im:
                    require(im.size==(data['width'],data['width']*9//16),'截图大小不符')
                    im.verify()
                images.append([f.relative_to(root).as_posix(),f.stat().st_size,digest(f)])
            matrix.append([label,case,data['width'],'单人加电脑' if show else '普通双端',
                '影猎、花医' if show else '、'.join(ROLES[r][0] for r in data['roles']),
                len(data['checks']),'/'.join(map(str,data['resultCounts'])),data['results'][0]['settlement'],
                data['after']['experience'],data['afterRestart']['experience'],data['afterRestart']['count'],'通过',str(source)])
            if show:continue
            weak=data['weak']
            require(weak['rejoinedSameSeat'] and weak['frozenObserved'] and min(weak['distanceFromCamp'])>155 and
                    weak['afterTime']>weak['pausedTime'] and weak['afterFull']>weak['beforeFull'] and
                    weak['skipped']>0 and weak['ackDropped']>0 and weak['create']==weak['join']==weak['start']==1,'回房证据不完整')
            lags+=weak['delaysMs'];recover.append(weak['welcomeMs'])
            net.append([label,case,'房主' if weak['side']=='host' else '队友',weak['samples'],weak['injectedMs'],weak['p50ms'],weak['p95ms'],
                        weak['ackDropped'],weak['skipped'],weak['welcomeMs'],weak['pausedTime'],weak['afterTime'],
                        weak['afterFull']-weak['beforeFull'],weak['waitText'],str(source)])
            t=data['results'][0]['time']
            require(t==data['results'][1]['time'] and data['displayClocks'][0]==data['displayClocks'][1],'双方结算不一致')
            clock=data['displayClocks'][0]
            issue=clock['hud']!=clock['result']
            hits+=int(issue)
            clocks.append([label,case,round(t,5),clock['hud'],clock['result'],'差一秒' if issue else '一致',str(folder/'08-队友结算.jpg')])
            gpu=data.get('gpu',{})
            if gpu.get('counters'):dedicated=gpu['dedicatedMiB'];shared=gpu['sharedMiB']
            for side,row in data['frames'].items():
                dts+=row['intervalsMs']
                require(len(row['intervalsMs'])==row['n'] and abs(sum(row['intervalsMs'])-row['windowMs'])<1 and
                        metric(row['intervalsMs'])==row['p95ms'] and row['windowMs']>=2400,'帧间隔对账错误')
                if side=='host':hostfps.append(row['fps'])
                perf.append([label,case,'房主' if side=='host' else '队友',data['width'],row['n'],row['windowMs'],row['fps'],row['p50ms'],
                    row['p95ms'],row['maxMs'],row['callbackP95ms'],row['over50ms'],row['hud'],data['networkDelta']['statePackets'],
                    data['serverRssMiB'],gpu.get('dedicatedMiB'),gpu.get('sharedMiB'),str(source)])
        summary[target]=dict(name=label,dtCount=len(dts),fps=round(1000*len(dts)/sum(dts),2),p95ms=metric(dts),
            maxMs=metric(dts,1),over50ms=sum(t>50.1 for t in dts),hostFps=hostfps,dedicatedMiB=dedicated,sharedMiB=shared,
            latencySamples=len(lags),delayP50ms=metric(lags,.5),delayP95ms=metric(lags),minRecoveryMs=min(recover),
            maxRecoveryMs=max(recover),differentClock=hits,filmFrames=len(videos[target]['times']))
    csvwrite(root/'逐场复核.csv',['构建','用例','宽度','类型','角色','断言组','收到结算次数','结果','档案总经验','重启总经验','重启档案数','操作链','证据'],matrix)
    csvwrite(root/'弱网.csv',['构建','用例','掉线方','延时样本','注入ms','中位ms','P95ms','丢弃确认数','服务跳帧增量','断至欢迎ms','冻结秒','恢复秒','新增全帧','提示','证据'],net)
    csvwrite(root/'性能.csv',['构建','用例','端','宽度','帧间隔数','窗口ms','FPS','P50ms','P95ms','最大ms','回调P95ms','超过50.1ms','界面读数','全局状态包','服务RSSMiB','浏览器专用显存MiB','共享MiB','证据'],perf)
    csvwrite(root/'界面时间.csv',['构建','用例','结算原始秒','战斗栏','结算卡','一致性','截图'],clocks)
    csvwrite(root/'动态.csv',['构建','连续帧','末帧ms','合招提示','计入主线击杀','入账金币','证据'],movies)
    csvwrite(root/'截图校验.csv',['相对路径','字节','SHA256'],images)
    review=dict(dual=len(net),solo=len(movies),performance=len(perf),shots=len(images),frames=sum(v['filmFrames'] for v in summary.values()),
        differentClock=sum(v['differentClock'] for v in summary.values()),builds=summary,suite=suite,film=film)
    write_json(root/'统计.json',review)
    html=(SCRIPTS/'回放模板.html').read_text(encoding='utf8').replace('/*DATA*/{}',json.dumps(videos,ensure_ascii=False))
    (root/'并排复看.html').write_text(html,encoding='utf8')
    print(json.dumps(review,ensure_ascii=False,indent=2))
if __name__=='__main__':
    p=argparse.ArgumentParser()
    p.add_argument('--batch',default='1218-独验')
    p.add_argument('--suite',default='复测')
    p.add_argument('--film',default='录屏复验')
    opt=p.parse_args()
    summarize(opt.batch,opt.suite,opt.film)
