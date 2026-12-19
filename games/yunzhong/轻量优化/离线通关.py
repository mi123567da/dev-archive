from pathlib import Path
import os, sys, json, hashlib, shutil
import time
from playwright.sync_api import sync_playwright
root=Path(__file__).resolve().parent
version=sys.argv[1]
G=root/'复验'/'解压试玩'/'云钟山境-轻行版'
width,height=(1600,900) if version=='大屏' else (940,570)
browser=sync_playwright().start()
b=browser.chromium.launch(channel='msedge',headless=True,args=['--disable-background-networking','--disable-sync','--disable-component-update','--enable-webgl','--enable-unsafe-swiftshader','--ignore-gpu-blocklist','--no-first-run'])
c=b.new_context(viewport={'width':width,'height':height},offline=True,accept_downloads=True,device_scale_factor=1)
p=c.new_page();errors=[];nw=[]
p.on('pageerror',lambda e:(errors.append(str(e)[:180]),print('error',str(e)[:180],flush=True)))
p.on('console',lambda m:errors.append(m.text[:140]) if m.type=='error' else None)
p.on('console',lambda m:print(m.type,m.text[:180],flush=True) if m.type in ('log','error','warning') else None)
p.on('request',lambda r:nw.append(r.url[:60]) if r.url.startswith('http') else None)
p.set_default_timeout(30000)
def goto(pg=G/'双击游玩.html',hs=''):
 p.goto(pg.as_uri()+hs,wait_until='domcontentloaded')
def quitall():
 b.close();browser.stop()

import sys
src=G/'双击游玩.html'
p.add_init_script("""(()=>{
 window.observed=[];
 const gl=WebGL2RenderingContext.prototype,clear=gl.clear;
 gl.clear=function(...a){
  const t=performance.now();
  if(!observed.length||t-observed.at(-1)[0]>4)observed.push([t,this.drawingBufferWidth,this.drawingBufferHeight]);
  return clear.apply(this,a)
 }
})()""")
p.set_default_timeout(90000)
t0=time.monotonic()
goto(src)
p.locator('#loader').wait_for(state='hidden', timeout=130000)
assert p.evaluate("!window.demo")
stats=dict(offline=True,folder=version,loadSeconds=round(time.monotonic()-t0,2),browser=b.version,viewport=[width,height])
p.locator('#start').click()
assert p.locator('#hud').is_visible()
p.wait_for_function("document.querySelector('#clock').textContent.includes(':') && !document.querySelector('#clock').textContent.includes('-')")
assert p.evaluate("""()=>{const c=document.querySelector('#clock'),q=document.querySelector('#quest'),t=c.getBoundingClientRect();return t.width>=32&&t.right<=q.getBoundingClientRect().right&&t.left>document.querySelector('#place').getBoundingClientRect().right}""")
p.screenshot(path=str(root/'复验'/('屏幕-'+version+'.png')))
stats['clockVisible']=p.evaluate("()=>{const d=new Date();return document.querySelector('#clock').textContent===[d.getHours(),d.getMinutes()].map(n=>String(n).padStart(2,'0')).join(':')}")
assert stats['clockVisible']
stats['device']=p.evaluate("""()=>{const gl=document.querySelector('#view').getContext('webgl2'),ext=gl.getExtension('WEBGL_debug_renderer_info');return ext?gl.getParameter(ext.UNMASKED_RENDERER_WEBGL):'WebGL2'}""")
p.keyboard.press('n');p.wait_for_timeout(1850)
assert '日景' in p.locator('#night').text_content()
p.keyboard.press('n');p.wait_for_timeout(1550)
assert '夜景' in p.locator('#night').text_content()
stats['dayNight']=True
before=p.locator('#objective').inner_text()
p.keyboard.down('w')
p.wait_for_timeout(1550);p.keyboard.up('w')
after=p.locator('#objective').inner_text()
print('actual W:',before,after,flush=True);assert after!=before
p.mouse.move(492,240);p.mouse.down();p.mouse.move(642,175,steps=3);p.mouse.up()
if version=='流畅':
 p.locator('#pause').click();p.locator('#quality').click();p.locator('#resume').click()
assert ('流畅' if version=='流畅' else '自动') in p.locator('#quality').text_content()
p.evaluate('window.observed=[]')
for i,target in enumerate(['渡云钟','松涛钟','日照钟','金莲']):
 if not p.locator('#interact').is_visible():p.locator('#guide').click()
 p.locator('#interact').wait_for(state='visible',timeout=105000)
 assert target in p.locator('#interact').inner_text()
 p.locator('#interact').click()
 print('actual stop',target,time.strftime('%T'),flush=True)
 if i<3:assert p.locator('#progress').inner_text().startswith(str(i+1))
rows=p.evaluate("observed")
frames=[i[0] for i in rows]
import math,statistics as st
d=sorted(b-a for a,b in zip(frames,frames[1:]))
stats.update(sizes=list(dict.fromkeys(f'{w}×{h}' for t,w,h in rows)),p50_ms=round(st.median(d),2),p95_ms=round(d[math.ceil(.95*len(d))-1],2),p99_ms=round(d[math.ceil(.99*len(d))-1],2),worst1pct_fps=round(1000/st.mean(d[-math.ceil(.01*len(d)):]),2),over50ms_pct=round(sum(i>50 for i in d)*100/len(d),2))
(root/'复验'/(version+'普通页面帧时.json')).write_text(json.dumps(rows),'utf8')
assert len(frames)>4
stats.update(mainPath='三钟与金莲',quality='流畅' if version=='流畅' else '自动',frameCount=len(frames),seconds=round((frames[-1]-frames[0])/1000,3),approximateFPS=round((len(frames)-1)*1000/(frames[-1]-frames[0]),2))
print(stats,flush=True)
p.wait_for_function("document.getElementById('puzzleInfo').textContent.includes('轮到')")
for i in [0,2,1,2]:
 p.locator('#notes button').nth(i).click()
p.locator('#win').wait_for(state='visible')
print('actual end',p.locator('#timing').inner_text(),flush=True)
p.locator('#roam').click()
p.reload();p.locator('#loader').wait_for(state='hidden')
p.locator('#continue').click();assert '自由漫游' in p.locator('#objective').inner_text()
p.keyboard.press('p');p.mouse.wheel(0,-500)
p.wait_for_timeout(300);print('zoom',p.locator('#zoom').inner_text());assert p.locator('#zoom').inner_text()!='1.0×'
p.keyboard.press('p')
p.keyboard.press('Escape');p.locator('#backHome').click()
stats.update(resume=True,photo=True,puzzle=True,http=nw,errors=errors)
print('REALTIME PASS',errors,nw,flush=True)
(root/'复验'/(version+'包试玩.json')).write_text(json.dumps(stats,ensure_ascii=False,indent=2),'utf8')
assert not errors and not nw
quitall()

