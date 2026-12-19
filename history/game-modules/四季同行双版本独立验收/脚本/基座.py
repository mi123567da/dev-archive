"""无头、隔离、只监听回环的双端测试。只导出断言和统计。"""
from pathlib import Path
import os,sys,tempfile,subprocess,json,secrets,time,math,re,traceback,platform,datetime
from contextlib import contextmanager,closing,ExitStack
from threading import Timer
from collections import Counter
from importlib.metadata import version
from urllib.parse import urlsplit
from playwright.sync_api import sync_playwright
from PIL import Image
from 打包 import batch_paths,BASE,ORIG,digest,require,EX
SCRIPTS=Path(__file__).parent.resolve()
TEMP=BASE/'隔离'
TEMP.mkdir(exist_ok=True)
for k in ['DEBUG','PWDEBUG','NODE_OPTIONS','NODE_PATH','SEASONS_BUILD','SEASONS_QA_DATA','PLAYWRIGHT_DEBUG']:
    os.environ.pop(k,None)
os.environ.update(TMP=str(TEMP),TEMP=str(TEMP),TMPDIR=str(TEMP),HOST='127.0.0.1',NO_PROXY='127.0.0.1')
tempfile.tempdir=str(TEMP)
def now():
    return datetime.datetime.now(datetime.timezone(datetime.timedelta(hours=8))).isoformat(timespec='seconds')
def write_json(file,data):
    p=file.with_name(file.name+'.tmp')
    p.write_text(json.dumps(data,ensure_ascii=False,indent=2),encoding='utf8')
    os.replace(p,file)
def metric(series,q=.95):
    return round(sorted(series)[math.ceil(q*len(series))-1],2) if series else None
def location(batch,target):
    dist,ex,rec=batch_paths(batch)
    edition,mode=target.split('-')
    label={'dev':'开发版','demo':'演示版'}[mode]
    app=ORIG/('四季同行-'+label)/'resources/app' if edition=='orig' else ex/mode/'app'
    require(app.is_dir() and app.resolve().is_relative_to(EX) and edition in ['orig','new'],'源目录异常')
    return app,mode,rec
class Instance:
    def __init__(self,app,mode,cwd,director):
        self.mode=mode
        self.key=secrets.token_hex(32) if director else ''
        self.proc=subprocess.Popen(['node',str(SCRIPTS/'服务.mjs'),str(app),mode],cwd=cwd,stdin=subprocess.PIPE,
            stdout=subprocess.PIPE,stderr=subprocess.DEVNULL,env={**os.environ,'S30_KEY':self.key},creationflags=getattr(subprocess,'CREATE_NO_WINDOW',0))
    def read(self):
        timer=Timer(15,self.proc.kill)
        try:
            timer.start()
            line=self.proc.stdout.readline()
            require(bool(line),'回环服务无响应')
            return json.loads(line)
        finally:timer.cancel()
    def stats(self):
        self.proc.stdin.write(b'probe\n');self.proc.stdin.flush()
        return self.read()
    def __enter__(self):
        try:
            self.start=self.read()
            require(self.start['address']=='127.0.0.1' and self.start['mode']==self.mode,'未隔离')
            self.url='http://127.0.0.1:'+str(self.start['port'])+'/'
            return self
        except BaseException:
            self.__exit__(None,None,None);raise
    def __exit__(self,*args):
        try:
            if self.proc.poll() is None:self.proc.stdin.close()
            self.proc.wait(8)
        except subprocess.TimeoutExpired:
            self.proc.kill();self.proc.wait()
        finally:self.proc.stdout.close()
        if args[0] is None:require(self.proc.returncode==0,'回环服务未正常退出')
@contextmanager
def browser_session():
    with sync_playwright() as pw:
        with closing(pw.chromium.launch(headless=True,args=['--enable-gpu','--use-angle=d3d11','--mute-audio','--disable-background-networking',
            '--disable-component-update','--no-proxy-server','--disable-sync','--host-resolver-rules=MAP * ~NOTFOUND, EXCLUDE 127.0.0.1'])) as browser:
            yield browser
def environment(browser):
    with closing_cdp(browser) as cdp:
        gpu=cdp.send('SystemInfo.getInfo')['gpu']['auxAttributes']
    return dict(python=platform.python_version(),chromium=browser.version,playwright=version('playwright'),
        node=subprocess.check_output(['node','--version']).decode().strip(),renderer=gpu.get('glRenderer','未报告'),os=platform.system())
@contextmanager
def closing_cdp(browser):
    cdp=browser.new_browser_cdp_session()
    try:yield cdp
    finally:cdp.detach()
def gpu_sample(browser):
    # Query only this Playwright browser's PIDs. No process names or unrelated counters are collected.
    with closing_cdp(browser) as cdp:
        ids=[int(p['id']) for p in cdp.send('SystemInfo.getProcessInfo')['processInfo']]
    filt=' OR '.join("Name LIKE 'pid[_]%d[_]%%'"%pid for pid in ids)
    command="""$ErrorActionPreference='Stop'
$m=@(Get-CimInstance -ClassName Win32_PerfFormattedData_GPUPerformanceCounters_GPUProcessMemory -Filter "%s")
if($m.Count){[pscustomobject]@{counters=$m.Count;dedicatedMiB=[math]::Round(($m|Measure-Object -Property DedicatedUsage -Sum).Sum/1MB,2);sharedMiB=[math]::Round(($m|Measure-Object -Property SharedUsage -Sum).Sum/1MB,2)}|ConvertTo-Json -Compress}
"""%filt
    try:
        p=subprocess.run(['pwsh','-NoProfile','-NonInteractive','-Command',command],capture_output=True,
            timeout=12,creationflags=getattr(subprocess,'CREATE_NO_WINDOW',0))
        if p.returncode==0 and p.stdout.strip():return json.loads(p.stdout)
    except (subprocess.TimeoutExpired,OSError,ValueError):pass
    return {'counters':0,'dedicatedMiB':None,'sharedMiB':None}
ROLES={
    'shade':('影猎','影步','三连箭','夏火·流萤炎弓'),
    'bloom':('花医','花庭绽放','花种弹','夏火·向阳灵杖'),
    'gale':('风伴','归队','强化','夏火·炽翼灵铃'),
    'blade':('刀客','回风斩','踏叶追锋','夏火·赤焰长刀')}
class Side:
    def __init__(self,stack,browser,service,role,width,director=False):
        self.url=service.url
        self.role=role
        self.width=width
        self.mode=service.mode
        self.director=director
        self.faults=Counter()
        self.received=Counter()
        self.sent=Counter()
        self.info={}
        self.room=None
        self.result=None
        self.replies=[]
        self.start_at=time.perf_counter()
        ctx=stack.enter_context(closing(browser.new_context(viewport={'width':width,'height':width*9//16},
            service_workers='block',locale='zh-CN',device_scale_factor=1)))
        ctx.set_default_timeout(9500)
        def gate(route):
            if route.request.url.startswith(self.url):route.continue_()
            else:
                self.faults['offOrigin']+=1
                route.abort()
        ctx.route('**/*',gate)
        ctx.add_init_script(path=SCRIPTS/'观察.js')
        # No credentials in URLs. Only a test-only, newly created capability is exposed to the isolated page.
        if director:
            ctx.add_init_script('window.seasonsDesktop={buildMode:"'+service.mode+'",getDirectorToken:async()=>"'+service.key+'"}')
        p=self.page=ctx.new_page()
        p.on('pageerror',lambda _:self.faults.update(['pageError']))
        p.on('response',lambda res:self.faults.update(['httpError']) if res.status>=400 else None)
        p.on('console',lambda msg:self.faults.update(['consoleError']) if msg.type=='error' else None)
        p.on('websocket',self.listen)
        p.goto(self.url,wait_until='load',timeout=35000)
        self.see('#connection.online')
        require(self.info.get('buildMode')==self.mode and self.info.get('directorAllowed')==director,'模式或导控权限不符')
        self.start_ms=round(1000*(time.perf_counter()-self.start_at),1)
    def listen(self,ws):
        require(ws.url==self.url.replace('http:','ws:')+'ws','非回环连接')
        ws.on('framereceived',self.recv)
        ws.on('framesent',lambda b:self.sent.update([json.loads(b)['type']]))
    def recv(self,b):
        v=json.loads(b)
        t=v['type']
        self.received[t]+=1
        if t=='welcome':
            self.info={k:v.get(k) for k in ('buildMode','playerId','directorAllowed','activeRoomCode')}
        elif t=='room':self.room=v['room']
        elif t=='result':
            self.result={k:v['result'].get(k) for k in ('preset','settlement','sandboxRun','sessionOnly','stageComplete','bankedCoins','runes','experience','coins','time','bossKills','showcase')}
        elif t=='error':self.faults['serverError']+=1
        elif t=='directorResult':
            self.replies.append({k:v.get(k) for k in ('action','ok','season')})
    def until(self,predicate,timeout=8):
        stop=time.monotonic()+timeout
        while not predicate() and time.monotonic()<stop:self.page.wait_for_timeout(32)
        require(predicate(),'状态等待未满足')
    def see(self,selector,text=None):
        n=self.page.locator(selector)
        if text:n=n.filter(has_text=text)
        n.wait_for(state='visible')
        return n
    def hide(self,selector):
        self.page.locator(selector).wait_for(state='hidden')
    def click(self,selector):
        self.see(selector).click()
    def select(self,online=True):
        self.click('.mode-card[data-mode="'+('online' if online else 'solo')+'"]')
        self.click('.portrait-wrap[data-character="'+self.role+'"]')
        require(self.see('.portrait-wrap[aria-pressed="true"]').get_attribute('aria-label')==ROLES[self.role][0],'头像不符')
        require(self.page.locator('.portrait-wrap img').evaluate_all('(xs)=>xs.length===4&&xs.every(x=>x.complete&&x.naturalWidth>0)'),'立绘未完整显示')
        active=self.page.locator('#preset-options [data-preset].active').get_attribute('data-preset')
        require(active==('standard' if self.mode=='dev' else 'stage'),'版本默认节奏不符')
    def hud(self):
        self.see('#game-screen #game-canvas')
        for slot,name in zip(('primary','secondary'),ROLES[self.role][1:3]):
            require(self.see('#ability-bar [data-ability="'+slot+'"] b').inner_text()==name,'职业技能不符')
        if not self.director:self.hide('#director-bar')
    def shot(self,folder,name):
        folder.mkdir(exist_ok=True,parents=True)
        path=folder/(name+'.jpg')
        if '结算' in name:
            self.page.locator('#result-modal').evaluate('''async node=>{
              await new Promise(resolve=>requestAnimationFrame(resolve));
              await Promise.allSettled(node.getAnimations({subtree:true}).filter(a=>
                Number.isFinite(a.effect.getComputedTiming().endTime)).map(a=>a.finished));
            }''')
        self.page.screenshot(path=path,type='jpeg',quality=88,timeout=15000)
        with Image.open(path) as im:
            require(im.size==(self.width,self.width*9//16) and len(set(im.resize((12,10)).getdata()))>10,'截图无有效画面')
    def command(self,key,action):
        before=len(self.replies)
        self.page.keyboard.press(key)
        self.until(lambda:len(self.replies)>before)
        reply=self.replies[-1]
        require(reply['action']==action and reply['ok'],'导控回执不符')
        return reply
    def begin(self):
        self.page.evaluate('s30.begin()')
    def performance(self):
        frames=self.page.evaluate('s30.end()')
        dt=[b[0]-a[0] for a,b in zip(frames,frames[1:]) if b[0]>a[0]]
        require(len(dt)>=5,'未形成有效帧区间')
        perf=[f[1] for f in frames]
        return dict(n=len(dt),windowMs=round(sum(dt),1),fps=round(len(dt)*1000/sum(dt),2),
            p50ms=metric(dt,.5),p95ms=metric(dt),maxMs=metric(dt,1),over50ms=sum(v>50.1 for v in dt),
            callbackP95ms=metric(perf),hud=self.page.locator('#fps-label').text_content().strip(),
            intervalsMs=[round(n,2) for n in dt],callbackMs=[round(n,2) for n in perf])
def issue(exc):
    return dict(type=type(exc).__name__,reason=str(exc) if isinstance(exc,ValueError) and re.fullmatch(r'[\u4e00-\u9fff、 ]+',str(exc)) else '',
        lines=[f.name+'@'+str(f.lineno) for f in traceback.extract_tb(exc.__traceback__) if Path(f.filename).parent==SCRIPTS])
