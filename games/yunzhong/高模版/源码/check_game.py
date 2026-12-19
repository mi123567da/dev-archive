from pathlib import Path
import os,tempfile
root=Path(__file__).resolve().parent.parent
sandbox=tempfile.TemporaryDirectory()
os.chdir(sandbox.name)
import time
from playwright.sync_api import sync_playwright
G=root
browser=sync_playwright().start()
b=browser.chromium.launch(channel='msedge',headless=True,args=['--disable-background-networking','--disable-sync','--disable-component-update','--enable-webgl','--enable-unsafe-swiftshader','--ignore-gpu-blocklist','--no-first-run'])
c=b.new_context(viewport={'width':1280,'height':770},offline=True,accept_downloads=True,device_scale_factor=1)
p=c.new_page();errors=[];nw=[]
p.on('pageerror',lambda e:(errors.append(str(e)[:180]),print('error',str(e)[:180],flush=True)))
p.on('console',lambda m:errors.append(m.text[:160]) if m.type=='error' else None)
p.on('console',lambda m:print(m.type,m.text[:180],flush=True) if m.type in ('log','error','warning') else None)
p.on('request',lambda r:nw.append(r.url[:60]) if r.url.startswith('http') else None)
p.set_default_timeout(30000)
def goto(pg=G/'双击游玩.html',hs=''):
 p.goto(pg.as_uri()+hs,wait_until='domcontentloaded')
def quitall():
 b.close();browser.stop();os.chdir(root);sandbox.cleanup()
goto(hs='#check')
p.wait_for_function("!!window.demo",timeout=90000)
def run(n=1,dt=1/60,draw=True):
 q=p.evaluate('([n,dt,draw])=>demo.tick(n,dt,draw)',[n,dt,draw]);return q
def state():return p.evaluate("demo.read()")
def shot(k):
 p.screenshot(path=f'{k}.png',timeout=50000)
def key(k):p.keyboard.press(k)
def place(x,z,y=0,pitch=.14):p.evaluate('([x,z,y,pi])=>demo.place(x,z,y,pi)',[x,z,y,pitch])
print('init',state(),flush=True);shot('home0')
p.locator('#helpHome').click();assert state()['mode']==2
p.locator('#resume').click();p.locator('#start').click()
p.keyboard.down('w');q=run(60);p.keyboard.up('w');assert q['z']<48
print('walk',q,flush=True);shot('walk0')
p.keyboard.press('Escape');assert run(3,draw=False)['mode']==2
key('Escape');assert state()['mode']==1
place(0,-38)
p.keyboard.down('w');q=run(75,draw=False);p.keyboard.up('w');assert q['z']>=-39.47
print('locked',q['z'],flush=True)
place(0,53)
for i in range(4):
 key('g')
 for j in range(16):
  q=run(60,draw=False)
  if not q['auto']:break
 q=run(44);print(i,q,flush=True);assert q['near'] and not q['auto']
 shot('site'+str(i));key('e')
 if i<3:assert state()['rank']==i+1
 if i==2:
  assert run(120,draw=False)['gate']>.999
  place(0,-33,0,.2);shot('gate')
assert state()['mode']==3
p.wait_for_function('!demo.read().playing');shot('notes')
key('2');assert state()['cursor']==0
for k in '1323':key(k)
assert state()['mode']==6
run(176);shot('vista');q=run(90);assert q['mode']==4 and q['rank']==4;shot('win')
p.locator('#roam').click();key('p');assert state()['mode']==5
with p.expect_download(timeout=45000) as d:
 p.locator('#photoSave').click()
d.value.save_as('photoTest.png')
key('p');key('Escape');p.locator('#backHome').click()
assert p.locator('#continue').is_visible()
p.locator('#continue').click();q=run();assert q['rank']==4
key('Escape');p.locator('#backHome').click();p.locator('#start').click();assert state()['rank']==0 and not run(2)['gate']
p.set_viewport_size({'width':390,'height':844});run(2);shot('tiny')
key('Escape');p.locator('#backHome').click();run(2);shot('tinyhome')
p.set_viewport_size({'width':1440,'height':864})
p.locator('#start').click()
for j,(u,v) in enumerate([(5.35,41.75),(-11.6,-.1),(10.8,-31.6)]):
 place(u,v,0,.08);assert state()['nearWish']==j;run(200)
 if j==0:shot('wish0')
 key('e');q=run(120);assert q['mask']==2**(j+1)-1
assert q['night'];place(0,53,0,.145);run(250);shot('night0')
key('p');run(1);shot('night1')
key('p');key('n');run(260);assert not state()['night']
key('Escape');p.locator('#backHome').click();p.locator('#continue').click()
assert state()['mask']==7
key('g');assert run(150)['near'];key('e');key('g');assert run(500)['near'];key('e')
key('g');assert run(540)['near'];key('e');key('g');assert run(508)['near']
print('PASS WISH, NIGHT, RETURN, UNINTERRUPTED PATH',flush=True)
print('PASS INPUTS, LOCK, FOUR STOPS, PUZZLE, ROAM, PHOTO, RESUME, RESET',errors,nw,flush=True)
assert not errors and not nw
quitall()
