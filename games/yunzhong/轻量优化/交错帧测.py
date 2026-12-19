from pathlib import Path
import json,time,sys,statistics as st,math
from playwright.sync_api import sync_playwright
opt=Path(__file__).resolve().parent
base=opt.parent/'云钟山境-高模'
folder=opt/'复验'
args=sys.argv[1:]
js="""async (frameBudget)=>{
 const sleep=()=>new Promise(r=>requestAnimationFrame(r));
 const key=k=>{window.dispatchEvent(new KeyboardEvent('keydown',{code:'Key'+k,key:k.toLowerCase(),bubbles:true}));window.dispatchEvent(new KeyboardEvent('keyup',{code:'Key'+k,key:k.toLowerCase(),bubbles:true}))}
 const state=window.routeState ||= {data:[],route:[],samples:[],k:0,start:0,target:0}; const {data,route,samples}=state;
 const canvas=document.querySelector('#view'),gl=canvas.getContext('webgl2'),ext=gl.getExtension('WEBGL_debug_renderer_info');
 let gpu=ext?gl.getParameter(ext.UNMASKED_RENDERER_WEBGL):'WebGL2';
 const dims=[innerWidth,innerHeight,canvas.width,canvas.height];
 if(!frameBudget){
  for(let k=0;k<22;k++){await sleep();demo.tick(1,1/60,true)}
  return {gpu,dims,visibility:document.visibilityState}
 }
 const stamp=()=>performance.now();
 for(let budget=0;budget<frameBudget&&state.target<4;){
  const target=state.target;
  if(!state.k){
   key('G');state.start=data.length;
   if(!demo.read().auto)throw Error('no navigation');
  }
  await sleep();let last=stamp(),s;
  while(budget<frameBudget){
   const t1=stamp();s=demo.tick(3,1/60,true);const t2=stamp();await sleep();const t=stamp();
   data.push([target,+((t-last).toFixed(3)),s.tri,s.draw,+((t2-t1).toFixed(3))]);last=t;
   if(state.k%20===0)samples.push([target,state.k,+s.x.toFixed(3),+s.z.toFixed(3),+s.yaw.toFixed(4)]);
   state.k++;budget++;
   if(!s.auto)break;
  }
  if(!s.auto){
   if(!s.near||s.rank!==target)throw Error('failed stop '+target);
   route.push([target,s.x,s.z,data.length-state.start]);
   if(target<3){key('E');if(demo.read().rank!==target+1)throw Error('bell failed');if(target===2)demo.tick(121,1/60,false)}
   state.target++;state.k=0;
  }
 }
 if(state.target<4)return data.length;
 return {gpu,dims,route,samples,data}
}"""
def stats(rows):
 d=sorted(row[1] for row in rows)
 q=lambda p:round(d[math.ceil(len(d)*p)-1],2)
 return {'frames':len(d),'fps':round(1000/st.mean(d),2),'p50_ms':q(.5),'p95_ms':q(.95),'p99_ms':q(.99),'worst1pct_fps':round(1000/st.mean(d[-math.ceil(len(d)*.01):]),2),'over50ms_pct':round(sum(t>50 for t in d)/len(d)*100,2),'mean_tri':round(st.mean(x[2] for x in rows)),'mean_calls':round(st.mean(x[3] for x in rows)),'p50_cpu_ms':round(st.median(x[4] for x in rows),2)}
with sync_playwright() as pw:
 b=pw.chromium.launch(channel='msedge',headless=True,args=['--disable-background-networking','--disable-sync','--disable-component-update','--enable-webgl','--enable-unsafe-swiftshader','--ignore-gpu-blocklist','--no-first-run'])
 for run in args:
  pages={};errors=[];times={};results={}
  for name in ['orig','new']:
   g=base if name=='orig' else opt
   p=b.new_page(viewport={'width':940,'height':570},offline=True,device_scale_factor=1)
   p.set_default_timeout(135000)
   p.on('request',lambda r:errors.append('http') if r.url.startswith('http') else None)
   p.on('console',lambda m:errors.append(m.text[:200]) if m.type=='error' else None)
   p.on('pageerror',lambda e:errors.append(str(e)[:200]))
   beg=time.monotonic()
   p.goto((g/'双击游玩.html').as_uri()+'#check',wait_until='domcontentloaded')
   p.wait_for_function("!!window.demo||document.getElementById('loadText').textContent.includes('失败')")
   assert p.evaluate('!!window.demo'),errors
   times[name]=round(time.monotonic()-beg,2)
   p.locator('#start').click()
   p.locator('#pause').click();p.locator('#quality').click();p.locator('#resume').click()
   assert p.evaluate(js,0)['visibility']=='visible'
   pages[name]=p
  for k in range(10):
   names=['orig','new'] if (k%2==0)^(run in ['d','f','h']) else ['new','orig']
   for name in names:
    p=pages[name]
    assert p.evaluate('document.visibilityState')=='visible'
    results[name]=p.evaluate(js,40)
    if k<9:assert results[name]==40*(k+1)
  for name,p in pages.items():
   r=results[name];arg=f'{name}-low-{run}'
   assert not errors and len(r['data'])==398
   r.update(name=arg,load=times[name],summary=stats(r['data']),stops=[stats([a for a in r['data'] if a[0]==i]) for i in range(4)],errors=errors,version=b.version,block=40)
   (folder/(arg+'.json')).write_text(json.dumps(r,ensure_ascii=False),'utf8')
   print(arg,r['summary'],flush=True)
   p.close()
 b.close()
