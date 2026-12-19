from pathlib import Path
import json,time,sys,statistics as st,math
from playwright.sync_api import sync_playwright
opt=Path(__file__).resolve().parent
base=opt.parent/'云钟山境-高模'
folder=opt/'复验'
args=sys.argv[1:]
js="""async ()=>{
 const sleep=()=>new Promise(r=>requestAnimationFrame(r));
 const key=k=>{window.dispatchEvent(new KeyboardEvent('keydown',{code:'Key'+k,key:k.toLowerCase(),bubbles:true}));window.dispatchEvent(new KeyboardEvent('keyup',{code:'Key'+k,key:k.toLowerCase(),bubbles:true}))}
 const data=[],route=[],samples=[];
 const canvas=document.querySelector('#view'),gl=canvas.getContext('webgl2'),ext=gl.getExtension('WEBGL_debug_renderer_info');
 let gpu=ext?gl.getParameter(ext.UNMASKED_RENDERER_WEBGL):'WebGL2';
 const dims=[innerWidth,innerHeight,canvas.width,canvas.height];
 for(let k=0;k<22;k++){await sleep();demo.tick(1,1/60,true)}
 for(let target=0;target<4;target++){
  key('G');
  let s=demo.read();
  if(!s.auto)throw Error('route did not start '+JSON.stringify(s));
  await sleep();let last=performance.now(),start=data.length;
  for(let k=0;k<220;k++){
   const t1=performance.now();s=demo.tick(3,1/60,true);const t2=performance.now();
   await sleep();const t=performance.now();data.push([target,+((t-last).toFixed(3)),s.tri,s.draw,+((t2-t1).toFixed(3))]);last=t;
   if(k%20===0)samples.push([target,k,+s.x.toFixed(3),+s.z.toFixed(3),+s.yaw.toFixed(4)]);
   if(!s.auto)break;
  }
  if(!s.near||s.rank!==target)throw Error('failed stop '+target);
  route.push([target,s.x,s.z,data.length-start]);
  if(target<3){key('E');if(demo.read().rank!==target+1)throw Error('bell failed');if(target===2)demo.tick(121,1/60,false)}
 }
 return {gpu,dims,route,samples,data}
}"""
def stats(rows):
 d=sorted(row[1] for row in rows)
 q=lambda p:round(d[math.ceil(len(d)*p)-1],2)
 return {'frames':len(d),'fps':round(1000/st.mean(d),2),'p50_ms':q(.5),'p95_ms':q(.95),'p99_ms':q(.99),'worst1pct_fps':round(1000/st.mean(d[-math.ceil(len(d)*.01):]),2),'over50ms_pct':round(sum(t>50 for t in d)/len(d)*100,2),'mean_tri':round(st.mean(x[2] for x in rows)),'mean_calls':round(st.mean(x[3] for x in rows)),'p50_cpu_ms':round(st.median(x[4] for x in rows),2)}
with sync_playwright() as pw:
 b=pw.chromium.launch(channel='msedge',headless=True,args=['--disable-background-networking','--disable-sync','--disable-component-update','--enable-webgl','--enable-unsafe-swiftshader','--ignore-gpu-blocklist','--no-first-run'])
 for arg in args:
  name,mode,run=arg.split('-');g=base if name=='orig' else opt
  p=b.new_page(viewport={'width':940,'height':570},offline=True,device_scale_factor=1)
  p.set_default_timeout(120000)
  errors=[]
  p.on('request',lambda r:errors.append('http') if r.url.startswith('http') else None)
  p.on('console',lambda m:errors.append(m.text[:200]) if m.type=='error' else None)
  p.on('pageerror',lambda e:errors.append(str(e)[:200]))
  beg=time.monotonic()
  p.goto((g/'双击游玩.html').as_uri()+'#check',wait_until='domcontentloaded')
  p.wait_for_function("!!window.demo||document.getElementById('loadText').textContent.includes('失败')")
  assert p.evaluate('!!window.demo'),errors
  load=round(time.monotonic()-beg,2)
  p.locator('#start').click()
  if mode!='auto':
   p.locator('#pause').click();p.locator('#quality').click()
   if mode=='fine':p.locator('#quality').click()
   p.locator('#resume').click()
  print(arg,'loaded',load,p.evaluate('demo.read()'),flush=True)
  r=p.evaluate(js)
  assert not errors,errors
  r.update(name=arg,load=load,summary=stats(r['data']),stops=[stats([a for a in r['data'] if a[0]==i]) for i in range(4)],errors=errors,version=b.version)
  (folder/(arg+'.json')).write_text(json.dumps(r,ensure_ascii=False),'utf8')
  print(arg,r['dims'],r['summary'],r['route'],flush=True)
  p.close()
 b.close()
