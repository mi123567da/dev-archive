from pathlib import Path
import os,time,json,sys,hashlib,math,statistics,base64
import psutil
from playwright.sync_api import sync_playwright
me=psutil.Process()
me.nice(psutil.BELOW_NORMAL_PRIORITY_CLASS)
root=Path(__file__).resolve().parent
out=root/'实测'
temp=root/'临时'
os.environ['TEMP']=os.environ['TMP']=str(temp)
packed=root.name=='复验脚本' and (root.parent/'双击游玩.html').is_file()
final=packed or os.environ.get('CLOUDBELL_WALK14')=='walk'
variant='行走版' if final else '预绘'
extra=final or os.environ.get('CLOUDBELL_WALK14')=='warm'
if extra:out=out/variant
paths={'A':temp/'原轻行.html','B':root/(variant if extra else '候选')/'双击游玩.html'}
if packed:
 paths['B']=root.parent/'双击游玩.html'
 temp.mkdir(exist_ok=True)
 out.mkdir(exist_ok=True,parents=True)
def lower():
 for q in me.children(recursive=True):
  try:
   if q.nice() in [psutil.NORMAL_PRIORITY_CLASS,psutil.HIGH_PRIORITY_CLASS,psutil.ABOVE_NORMAL_PRIORITY_CLASS]:q.nice(psutil.BELOW_NORMAL_PRIORITY_CLASS)
  except psutil.NoSuchProcess:pass
def start(pw):
 b=pw.chromium.launch(channel='msedge',headless=True,args=['--disable-background-networking','--disable-sync','--disable-component-update','--enable-webgl','--ignore-gpu-blocklist','--no-first-run','--disable-breakpad','--no-default-browser-check'])
 lower();return b
def stats(rows):
 v=sorted(x[1] for x in rows)
 q=lambda a:v[math.ceil(len(v)*a)-1]
 return dict(n=len(v),fps=round(1000/statistics.mean(v),2),p50=q(.50),p95=q(.95),p99=q(.99),max=v[-1],over50=sum(t>50 for t in v),over80=sum(t>80 for t in v),low1=round(1000/statistics.mean(v[-math.ceil(len(v)*.01):]),2),tri=round(statistics.mean(x[3] for x in rows)),draw=round(statistics.mean(x[8] for x in rows),1),cpu=round(statistics.mean(x[2] for x in rows),3))
def load(b,ver,quality,diag,err,w=940,h=570):
 if ver=='A':
  assert hashlib.sha256(paths['A'].read_bytes()).hexdigest()=='061f0beeb56f7c80d4e76b520c3cbe821f9de640c818603db97fece5d208e631','原轻行文件版本不符'
 p=b.new_page(viewport={'width':w,'height':h},offline=True,device_scale_factor=1)
 p.set_default_timeout(115000);lower()
 p.on('request',lambda r: err.append('external') if r.url.startswith('http') else None)
 p.on('pageerror',lambda e:err.append(str(e)[:240]))
 p.on('console',lambda m:err.append(m.text[:160]) if m.type=='error' else None)
 beg=time.monotonic()
 p.goto(paths[ver].as_uri()+'#check',wait_until='domcontentloaded')
 p.wait_for_function("!!window.demo||document.querySelector('#loadText').textContent.includes('失败')")
 assert p.evaluate('!!window.demo'),err
 loadms=round((time.monotonic()-beg)*1000)
 # Only DOM events inside this disposable page, no desktop input.
 p.evaluate("()=>document.getElementById('start').click()")
 if quality=='low':p.evaluate("()=>['pause','quality','resume'].forEach(id=>document.getElementById(id).click())")
 p.evaluate((root/'路线.js').read_text('utf8'),dict(diagnose=diag))
 lower()
 details=p.evaluate("trail.warm()")
 assert 'SwiftShader' not in details['gpu'] and details['visibility']=='visible',details
 print(ver,loadms,details['dims'],flush=True)
 return p,loadms
def compare(a,b):
 assert a['gpu']==b['gpu'] and a['dims']==b['dims'] and a['stops']==b['stops'] and a['phases']==b['phases']
 assert len(a['rows'])==len(b['rows'])
 for i,(x,y) in enumerate(zip(a['rows'],b['rows'])):
  assert x[0]==y[0] and x[4:8]==y[4:8] and x[9:11]==y[9:11] and x[14:]==y[14:],(i,x,y)
def renders():
 for p in psutil.process_iter(['name']):
  name=(p.info['name'] or '').lower()
  if not name.startswith(('godot','blender','ffmpeg','unrealeditor','unity.exe')):continue
  if name.startswith('godot'):
   try:
    if '--headless' in p.cmdline():continue
   except psutil.NoSuchProcess:continue
   except psutil.AccessDenied:return True
  return True
 return False
def await_slot():
 for attempt in range(300 if extra else 90):
  live=renders()
  if not live:return
  if not attempt:print('Another rendering process detected. Waiting.',flush=True)
  time.sleep(3)
 raise RuntimeError('Busy render queue')
def run(pw,versions,label,quality,diag,shots,block=32):
 browsers=[];err=[];pages={};logs={};done={};step=0;overlaps=[];waits=[]
 try:
  for ver in versions:
   if extra:await_slot()
   b=start(pw);browsers.append(b)
   pages[ver]=load(b,ver,quality,diag,err)
  while not all(done.get(v,False) for v in versions):
   waitStart=time.monotonic()
   await_slot()
   if extra and (sec:=round(time.monotonic()-waitStart,2))>.8:waits.append([step,sec])
   for v in versions if step%2==0 else versions[::-1]:
    if extra:await_slot()
    p=pages[v][0];ret=p.evaluate("a=>trail.step(...a)",[block,shots]);done[v]=ret['done']
    if extra and renders():overlaps.append([step,v])
   assert len(set(done.values()))==1
   step+=1
   if step>50:raise Exception('long run')
  for v,(p,loadms) in pages.items():
   r=p.evaluate("trail.result()");logs[v]=r
   if 'pics' in r:
    for k,shot in r.pop('pics').items():(out/(label+'-'+v+'-'+k+'.png')).write_bytes(base64.b64decode(shot))
   if extra:r.update(overlapAfter=overlaps,waitedBefore=waits)
   rows=r['rows']
   r.update(loadms=loadms,version=b.version,errors=err,quality=quality,sha256=hashlib.sha256(paths[v].read_bytes()).hexdigest(),order=versions,mode='diag' if diag else 'picture' if shots else 'timed',block=block,summary=stats(rows))
   print(v,label,r['summary'],flush=True)
   (out/(label+'-'+v+'.json')).write_text(json.dumps(r,ensure_ascii=False),'utf8')
   assert not err,err
  if len(versions)==2:compare(*logs.values())
 finally:
  for br in browsers:br.close()
if __name__=='__main__':
 with sync_playwright() as pw:
  for arg in sys.argv[1:]:
   await_slot()
   mode,vs,q,label=arg.split(':')
   shots=json.loads((root/'机位.json').read_text('utf8')) if mode=='pics' else []
   run(pw,vs,label,q,mode=='diag',shots)
