from pathlib import Path

from contextlib import closing

import os,sys,json,subprocess as sp,base64,time,hashlib,traceback

root=Path(__file__).resolve().parent

os.chdir(root)

for k in ('TMP','TEMP','TMPDIR','XDG_CACHE_HOME'):os.environ[k]=str(root/'tmp')

for k in ('PWDEBUG','DEBUG'):os.environ.pop(k,None)

from playwright.sync_api import sync_playwright

def log(*s):print(*s,flush=True)

def read(fn):return json.loads(Path(fn).read_text(encoding='utf-8'))

def write(fn,x):Path(fn).write_text(json.dumps(x,indent=1,ensure_ascii=False),encoding='utf-8')

plan=read('replay/plan.json')

pre='--preflight' in sys.argv
selected=[s for s in plan if pre or len(sys.argv)==1 or s['name'] in sys.argv[1:]]

assert selected

def check_files():

 for f,h in read('hashes.json').items():assert hashlib.sha256((root/'copy/app'/f).read_bytes()).hexdigest()==h,f

check_files()

driver=Path('driver.js').read_text(encoding='utf-8')

server=sp.Popen(['node','serve.mjs'],stdin=sp.PIPE,stdout=sp.PIPE,stderr=sp.PIPE,creationflags=getattr(sp,'CREATE_NO_WINDOW',0)|getattr(sp,'BELOW_NORMAL_PRIORITY_CLASS',0))

def capture(browser,scene,trial=0):

 name=scene['name']

 folder=root/('preview-'+str(trial) if pre else 'frames')/name;folder.mkdir(parents=True,exist_ok=True)

 meta={'scene':scene,'errors':[],'frames':0,'switches':[]}

 data=[None]*scene['length'] if name=='roster' else read('replay/'+name+'.json')

 def guard(route):

  url=route.request.url

  if not url.startswith(base):

   meta['errors'].append('blocked non-local');return route.abort()

  if url==base+'app.js':

   response=route.fetch()

   source=response.text()

   assert source.count('requestAnimationFrame(frame);')==2

   return route.fulfill(response=response,body=source.replace('requestAnimationFrame(frame);','')+'\n'+driver)

  route.continue_()

 with closing(browser.new_context(viewport={'width':1280,'height':720},device_scale_factor=1,service_workers='block',reduced_motion='no-preference')) as ctx:

  ctx.add_init_script("""try{localStorage.setItem('seasons-quality','full');localStorage.setItem('seasons-screen-shake','off');localStorage.setItem('seasons-music','off');}catch{}""")

  page=ctx.new_page()

  def err(e):log('error',str(e)[:160]);meta['errors'].append(type(e).__name__)

  page.on('pageerror',err)
  def console(msg):
   if msg.type in ('warning','error') and any(x in msg.text for x in ('加载失败','动作帧回退','战场分块','尚未就绪')):meta['errors'].append(msg.text[:160])
  page.on('console',console)
  page.on('response',lambda res:meta['errors'].append('HTTP '+str(res.status)+' '+res.url[len(base):]) if res.status>=400 and res.url.startswith(base+'assets/') else None)

  page.route('**/*',guard)

  page.goto(base,wait_until='domcontentloaded',timeout=45000)

  deadline=time.monotonic()+45

  while not page.evaluate('() => window.shotReady?.()===true'):

   assert time.monotonic()<deadline and not meta['errors'],meta['errors']

   page.wait_for_timeout(80)

  meta['renderer']=page.evaluate('s=>shotInit(s)',scene)

  art=meta['renderer']['art']
  assert art['summons']==[288,192] and art['frames']==72 and art['animations']==16 and art['fieldPages']==9
  if pre:log('preflight',trial,name,art)
  else:log(name,meta['renderer'])

  cdp=ctx.new_cdp_session(page)

  started=time.monotonic()

  for i,row in enumerate(data):

   samples={'roster':(6,38,67,99,125),'spring':(0,86),'blade':(0,42,50,56,74,98),'summer':(0,51),'autumn':(0,69),'winter':(0,126,186,187)}[name]
   if pre and name!='roster' and i>scene['skip']+samples[-1]:break
   result=page.evaluate('p=>shotStep(p)',dict(f=i,row=row))

   if name=='roster':

    assert result['character']==('shade' if i<27 or i>=114 else 'bloom' if i<56 else 'gale' if i<85 else 'blade')

    meta.setdefault('portraits',[]).append(result['portraits'])

   if not meta['switches'] or meta['switches'][-1]['hero']!=result['character']:meta['switches'].append({'f':i,'hero':result['character']})

   assert not meta['errors'],meta['errors']

   f=i-scene.get('skip',0)

   if f<0:continue

   if result.get('detail'):meta.setdefault('detail',[]).append(result['detail'])
   if pre and f not in samples:continue
   if 'readings' in result:meta.setdefault('readings',[]).append(result['readings'])
   if result.get('cells'):meta.setdefault('summons',[]).append([f,result['cells']])
   packet=cdp.send('Page.captureScreenshot',{'format':'png','fromSurface':True,'captureBeyondViewport':False,'optimizeForSpeed':True})

   pixels=base64.b64decode(packet['data'])

   assert pixels[16:24]==bytes.fromhex('00000500000002d0')

   (folder/('%04d.png'%f)).write_bytes(pixels)

   meta['frames']+=1

   if f%30==0:log(name,f,len(pixels),round(time.monotonic()-started,2))

  assert meta['frames']==(len(samples) if pre else scene['length'])
  if name=='roster':assert len(meta['portraits'])==144

  meta['samples']=samples
  write(folder/'meta.json',meta)

  log('ok',name,meta['frames'],round(time.monotonic()-started,2))

try:

 port=int(server.stdout.readline())

 assert 0<port<65536

 base='http://127.0.0.1:'+str(port)+'/'

 for key in ['DEBUG','PWDEBUG','NODE_OPTIONS','NODE_PATH','NODE_COMPILE_CACHE','NODE_V8_COVERAGE','NODE_USE_ENV_PROXY','HTTP_PROXY','HTTPS_PROXY','ALL_PROXY']:os.environ.pop(key,None)
 env=os.environ.copy()
 for k in ('APPDATA','LOCALAPPDATA','HOME','USERPROFILE','XDG_DATA_HOME','XDG_CONFIG_HOME'):env[k]=str(root/'tmp')
 with sync_playwright() as pw,closing(pw.chromium.launch(headless=True,env=env,args=['--mute-audio','--disable-gpu','--disable-webgl','--disable-component-update','--disable-sync','--disable-background-networking','--disable-breakpad','--disable-crash-reporter','--no-proxy-server','--host-resolver-rules=MAP * ~NOTFOUND, EXCLUDE 127.0.0.1','--renderer-process-limit=1','--num-raster-threads=1'])) as browser:

  for n in (range(1,2) if pre else [0]):
   for scene in selected:capture(browser,scene,n)

finally:

 server.stdin.close()

 code=server.wait(15)

 if code:log(server.stderr.read().decode('utf8','ignore')[:240])

 assert code==0

 check_files()

 log('server exit',code)