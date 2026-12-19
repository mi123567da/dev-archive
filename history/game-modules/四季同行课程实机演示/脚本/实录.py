"""A25. Capture two independent tabs at native wall clock, no in-game scripting."""
import asyncio as aio,base64,collections,contextlib,hashlib,json,math,os,re,sys,time
from pathlib import Path
from playwright.async_api import async_playwright
root=Path(__file__).resolve().parents[1]
os.chdir(root)
tmp=root/'临时'
tmp.mkdir(exist_ok=True)
for key in ('TMP','TEMP','TMPDIR'): os.environ[key]=str(tmp)
for key in ('DEBUG','PWDEBUG'): os.environ.pop(key,None)
assert sys.flags.optimize==0 and sys.flags.dont_write_bytecode
test='--check' in sys.argv
full='--software' not in sys.argv
folder=root/'output/playwright'/('试录硬件' if test and full else '试录' if test else '双窗')
if folder.exists():folder=folder.with_name(folder.name+'-'+time.strftime('%H%M%S'))
folder.mkdir(parents=True,exist_ok=False)
W,H=1600,900
start=0
actions,events,users=[],[],[]
async def pause(n):
 await aio.sleep(min(n,.16) if test else n)
def seconds(): return round(time.time()-start,4) if start else None
def stamp(name,**evidence):
 row=dict(t=seconds(),name=name,**evidence)
 events.append(row)
 print(row,flush=True)
 with (folder/'阶段.ndjson').open('a',encoding='utf-8') as f:f.write(json.dumps(row,ensure_ascii=False)+'\n')
def save(name,data):
 (folder/name).write_text(json.dumps(data,ensure_ascii=False,indent=1),encoding='utf-8')
def check_source():
 src=root/'演示版'
 data=''.join(f'{hashlib.sha256(p.read_bytes()).hexdigest()}  {p.relative_to(src).as_posix()}\n' for p in sorted(src.rglob('*')) if p.is_file())
 assert data.encode('utf-8')==(root/'运行记录/1218/A25/演示版SHA256.txt').read_bytes()
 return hashlib.sha256(data.encode('utf-8')).hexdigest()
@contextlib.asynccontextmanager
async def local():
 p=await aio.create_subprocess_exec('node',str(root/'脚本/本机服务.mjs'),cwd=str(tmp),stdin=aio.subprocess.PIPE,stdout=aio.subprocess.PIPE)
 try:
  port=int(await aio.wait_for(p.stdout.readline(),15))
  assert 0<port<65536
  yield f'http://127.0.0.1:{port}/'
 finally:
  p.stdin.close()
  try: await aio.wait_for(p.wait(),10)
  except aio.TimeoutError:
   p.kill()
   await p.wait()
   raise
  assert p.returncode==0
class Seat:
 def __init__(self,key,role,name):
  self.key=key; self.role=role; self.name=name; self.errors=[]
  self.online=False; self.room=None; self.result=None
  self.stream=None;self.idx=[];self.ack=set();self.sent=collections.Counter()
  self.metrics={}; self.combos=[];self.mouse=(0,0)
 async def connect(self,browser,url):
  self.c=await browser.new_context(viewport=dict(width=W,height=H),device_scale_factor=1,locale='zh-CN',service_workers='block',accept_downloads=False)
  self.c.set_default_timeout(7000)
  async def onlylocal(route):
   if route.request.url.startswith(url):await route.continue_()
   else:
    self.errors.append('网络越界拦截')
    await route.abort()
  await self.c.route('**/*',onlylocal)
  self.page=page=await self.c.new_page()
  page.on('pageerror',lambda _:self.errors.append('pageerror'))
  def socket(ws):
   if ws.url!=url.replace('http:','ws:')+'ws':self.errors.append('ws-host')
   ws.on('framereceived',self.recv)
   ws.on('framesent',self.send)
  page.on('websocket',socket)
  await page.goto(url,wait_until='networkidle',timeout=30000)
  await self.see('#connection.online')
  assert self.online and page.url==url and not self.errors
  await self.click('#settings-btn')
  await self.see('#player-name')
  await page.locator('#player-name').fill(self.name)
  await self.click('#save-name')
  await self.click('[data-close="settings-modal"]')
  await self.hide('#settings-modal')
  await self.click('.mode-card[data-mode="online"]')
  await page.mouse.move(93,687)
  self.mouse=(93,687)
 def recv(self,payload):
  if not isinstance(payload,str) or payload.startswith('{"type":"state'):return
  try: m=json.loads(payload)
  except (ValueError,TypeError):return
  t=m.get('type')
  if t=='welcome':self.online=m.get('buildMode')=='demo' and m.get('directorAllowed') is False
  if t=='room':self.room=m['room']
  if t=='error':self.errors.append('拒绝操作')
  if t=='result':
   self.result={k:m['result'].get(k) for k in ['preset','settlement','sessionOnly','sandboxRun']}
 def send(self,payload):
  if not isinstance(payload,str): return
  try: t=json.loads(payload).get('type')
  except (ValueError,TypeError):return
  if t and re.fullmatch('[A-Za-z]+',t):self.sent[t]+=1
 async def see(self,selector,inside=None):
  item=self.page.locator(selector)
  if inside:item=item.filter(has_text=inside)
  await item.wait_for(state='visible')
  return item
 async def hide(self,sel):await self.page.locator(sel).wait_for(state='hidden')
 async def text(self,sel):return (await self.page.locator(sel).inner_text()).strip()
 async def aim(self,x,y,secs=.32,pixel=False):
  if not pixel:x,y=round(x*W/1280),round(y*H/720)
  x0,y0=self.mouse
  n=1 if not start or test else max(1,round(secs*23))
  s=time.perf_counter()
  for i in range(1,n+1):
   w=.5-.5*math.cos(i/n*math.pi)
   px,py=round(x0+w*(x-x0)),round(y0+w*(y-y0))
   await self.page.mouse.move(px,py)
   if start:actions.append([seconds(),self.key,'move',px,py])
   if n>1:await aio.sleep(max(0,s+i*secs/n-time.perf_counter()))
  self.mouse=(x,y)
 async def click(self,selector,delay=.32):
  button=await self.see(selector)
  if start:
   await button.scroll_into_view_if_needed()
   box=await button.bounding_box()
   x,y=map(round,(box['x']+box['width']/2,box['y']+box['height']/2))
   await self.aim(x,y,delay,True)
   if not test:await aio.sleep(.10)
   actions.append([seconds(),self.key,'click',x,y,selector])
  await button.click()
 async def keypress(self,key,method='press'):
  actions.append([seconds(),self.key,method,key])
  await getattr(self.page.keyboard,method)(key)
 async def record(self):
  self.cdp=await self.c.new_cdp_session(self.page)
  self.stream=(folder/(self.key+'.mjpg')).open('xb')
  self.cdp.on('Page.screencastFrame',self.frame)
  await self.cdp.send('Page.startScreencast',dict(format='jpeg',quality=94,maxWidth=W,maxHeight=H,everyNthFrame=1))
 def frame(self,data):
  task=aio.create_task(self.cdp.send('Page.screencastFrameAck',{'sessionId':data['sessionId']}))
  self.ack.add(task);task.add_done_callback(self.ack.discard)
  raw=base64.b64decode(data['data'])
  meta=data['metadata']
  self.idx.append([meta['timestamp'],self.stream.tell(),len(raw)])
  self.stream.write(raw)
 async def stop(self):
  if not self.stream:return
  await self.cdp.send('Page.stopScreencast')
  await aio.gather(*self.ack)
  self.cdp.remove_listener('Page.screencastFrame',self.frame)
  self.stream.close()
  timed=[[round(stamp-start,5),offset,n] for stamp,offset,n in self.idx]
  timed.sort()
  save(self.key+'.json',timed)
  print('CDP',self.key,len(timed),timed[0][0],timed[-1][0],self.sent,self.errors,flush=True)
 async def settle(self):
  await self.see('#result-modal #result-title','已结束本局')
  assert self.result and self.result['preset']=='standard' and self.result['settlement']=='abandoned' and self.result['sessionOnly'] and not self.result['sandboxRun']
  return [await self.text('#result-time'),int(await self.text('#result-kills')),await self.text('#result-coins')]
 async def clock(self):return (await self.text('#run-clock')).split('/')[0].strip()
async def both(a,b,method,*args):
 return await aio.gather(*(getattr(x,method)(*args) for x in (a,b)))
async def cards(a,b,hold=1.8):
 open_cards=[s for s in [a,b] if await s.page.locator('#choice-modal').is_visible()]
 if not open_cards:return False
 stamp('upgrade',players=[x.key for x in open_cards])
 await aio.sleep(hold if not test else .9)
 for s in open_cards:
  await s.keypress('1')
  await s.hide('#choice-modal')
 stamp('chosen')
 return True
async def walk(a,b,t,*keys):
 for k in keys:await both(a,b,'keypress',k,'down')
 try:await aio.sleep(t)
 finally:
  for k in keys:await both(a,b,'keypress',k,'up')
async def story(a,b):
 global start
 await both(a,b,'record')
 await aio.sleep(.5);start=time.time()
 stamp('intro')
 await pause(.5)
 await a.aim(796,295,1.15)
 await pause(1.65)
 stamp('roles')
 await a.click('[data-character="gale"].portrait-wrap')
 await pause(.8)
 await a.click('[data-character="shade"].portrait-wrap')
 await a.see('.portrait-wrap[data-character="shade"][aria-pressed="true"]')
 await pause(1.4)
 stamp('bloom')
 await b.click('.portrait-wrap[data-character="bloom"]')
 await b.see('.portrait-wrap[data-character="bloom"][aria-pressed="true"]')
 await pause(1.9)
 stamp('create')
 await a.click('#preset-options [data-preset="standard"]')
 await pause(.6)
 await a.click('#create-btn')
 code=(await (await a.see('#lobby-code')).inner_text()).strip()
 assert code==a.room['code'] and re.fullmatch('[0-9A-Z]{4,8}',code)
 await pause(1.8)
 stamp('join')
 await b.click('#room-code')
 await b.page.keyboard.type(code,delay=170 if not test else 35)
 actions.append([seconds(),'B','type','本局房间码'])
 await pause(.65)
 await b.click('#join-btn')
 for s in [a,b]:
  await s.see('#lobby-players .lobby-player:not(.empty):nth-child(2)')
  await s.see('#lobby-stage','标准征途')
  assert (await s.text('#lobby-code'))==code
  names=await s.text('#lobby-players')
  assert a.name in names and b.name in names
 await b.hide('#start-btn')
 await a.see('#start-btn:disabled')
 stamp('ready',sameRoom=True,names=['玩家甲','玩家乙'])
 await pause(1.0)
 await a.click('#ready-btn')
 await b.see('#lobby-players .ready')
 await a.see('#start-btn:disabled')
 await pause(.9)
 await b.click('#ready-btn')
 await both(a,b,'see','#lobby-players .ready + .ready')
 stamp('start')
 await pause(.9)
 await a.click('#start-btn:enabled')
 for s in [a,b]:
  await s.see('#game-canvas')
  await s.see('#camp-btn:enabled')
  await s.hide('#director-bar')
  r=s.room
  assert r['status']=='playing' and r['preset']=='standard' and r['code']==code and len(r['players'])==2
  assert all(p['connected'] and not p.get('isBot') for p in r['players'])
  assert {p['name']:p['character'] for p in r['players']}=={a.name:a.role,b.name:b.role}
  assert len({p['id'] for p in r['players']})==2
 stamp('camp',preset='standard',players=2,bots=0,director=False)
 await both(a,b,'aim',775,325)
 await pause(2.2)
 stamp('shop')
 await b.keypress('b')
 await b.see('#shop-modal .camp-shop-mode')
 await a.see('#pause-banner','队友正在交易')
 stamp('shopOpen',peer=await a.text('#pause-banner'))
 await pause(2.1)
 await b.click('#shop-filters [data-forge-season="summer"]')
 await b.see('#shop-items h3','夏火·向阳灵杖')
 stamp('summer')
 await pause(1.55)
 await b.click('#shop-items [data-slot="weapon"][data-camp-action="buy"]:enabled')
 await b.see('#shop-items [data-slot="weapon"][data-camp-action="upgrade"]')
 stamp('bought')
 await pause(1.78)
 await b.keypress('Escape')
 await b.hide('#shop-modal')
 await a.hide('#pause-banner')
 await b.see('#weapon-hud[data-season="summer"] strong','夏火·向阳灵杖')
 stamp('armed',tradePause=True,weapon='夏火·向阳灵杖')
 await pause(1.68)
 await both(a,b,'aim',660,238)
 stamp('leave')
 before=await a.clock()
 await walk(a,b,2.64,'w')
 for s in [a,b]:
  assert '中央营地' not in await s.text('#stage-hud')
  assert '暂停' not in await s.text('#run-clock')
 stamp('field',stages=await both(a,b,'text','#stage-hud'),times=await both(a,b,'clock'))
 await a.aim(775,321,.17)
 await a.keypress('g')
 await aio.sleep(1.42)
 stamp('garden')
 await b.keypress('q')
 await both(a,b,'see','#team-cue','花庭已展开')
 await aio.sleep(1.38)
 await a.keypress('d','down')
 await aio.sleep(.10)
 await a.keypress('q')
 await a.keypress('d','up')
 await both(a,b,'see','#combo-banner','花影回廊')
 stamp('corridor',labels=await both(a,b,'text','#combo-banner'))
 await aio.sleep(2.04)
 await walk(a,b,.72,'d')
 await b.keypress('r')
 await a.keypress('e')
 await b.keypress('e')
 stamp('skills',kills=await both(a,b,'text','#kill-count'))
 await aio.sleep(.86)
 if test:
  await cards(a,b)
  await walk(a,b,2.15,'w')
  await cards(a,b)
  stamp('trial',readout=await both(a,b,'text','#stage-hud'),kills=await both(a,b,'text','#kill-count'))
 else:
  await fight(a,b)
 await cards(a,b)
 await both(a,b,'hide','#choice-modal')
 assert await a.clock()!=before
 stamp('rest')
 await a.keypress('Escape')
 await a.see('#rest-status','战斗与计时已暂停')
 await b.see('#pause-banner','队友暂停了游戏')
 times=await both(a,b,'clock')
 await aio.sleep(1.0 if test else 3.30)
 assert times==await both(a,b,'clock')
 stamp('resume',clocks=times,banner=await b.text('#pause-banner'))
 await a.click('#resume-run')
 await both(a,b,'hide','#pause-banner')
 await walk(a,b,1.28,'d')
 await cards(a,b)
 assert await a.clock()!=times[0]
 stamp('end',clocks=await both(a,b,'clock'))
 await pause(1.25)
 await b.click('#game-menu-btn')
 await b.see('#rest-status','战斗与计时已暂停')
 await pause(1.35)
 await b.click('#quit-run')
 final=await both(a,b,'settle')
 assert final[0]==final[1] and final[0][1]>0
 stamp('result',final=final,settlement='abandoned',sessionOnly=True)
 await pause(5.65)
 stamp('finish')
 await aio.sleep(.28)
async def fight(a,b):
 stamp('move')
 for i,(dx,dy,duration,key) in enumerate([(734,245,1.68,'w'),(451,365,2.0,'a'),(827,360,1.69,'d'),(592,191,1.16,'w'),(420,305,1.72,'a'),(858,315,1.72,'d')]):
  await cards(a,b)
  await both(a,b,'aim',dx,dy,.28)
  if i==1:await a.keypress('r')
  if i==3:
   await b.keypress('q')
   await aio.sleep(.3)
   await a.keypress('q')
  if i==4:await both(a,b,'keypress','e')
  if i==5: await b.keypress('r')
  await both(a,b,'keypress',key,'down')
  if i in (0,4):await both(a,b,'keypress','Space')
  await aio.sleep(duration)
  await both(a,b,'keypress',key,'up')
  await cards(a,b)
  stamp('fight'+str(i+1),time=await a.clock(),kills=await a.text('#kill-count'),region=await a.text('#stage-hud'))
  await aio.sleep(.40)
async def main():
 fingerprint=check_source()
 print('PASS 169 files',fingerprint,flush=True)
 print('输出',folder.name,flush=True)
 async with local() as url,async_playwright() as pw:
  browser=await pw.chromium.launch(headless=True,channel='chromium' if full else None,args=['--mute-audio','--disable-background-timer-throttling','--disable-renderer-backgrounding','--disable-backgrounding-occluded-windows','--disable-background-networking'])
  a,b=Seat('A','shade','玩家甲'),Seat('B','bloom','玩家乙')
  try:
   await both(a,b,'connect',browser,url)
   await aio.sleep(2.3)
   await story(a,b)
  finally:
   await both(a,b,'stop')
   save('动作.json',actions)
   save('实测.json',dict(browser=browser.version,screen=[W,H],sha256=fingerprint,events=events,players=[dict(role=s.role,name=s.name,frames=len(s.idx),counts=s.sent,errors=s.errors) for s in [a,b]]))
   await browser.close()
  assert all(not s.errors and s.sent['director']==0 and s.sent['input']>0 and len(s.idx)>10 for s in [a,b])
 assert check_source()==fingerprint
 print('PASS 双端完成、原始帧和动作已保留、程序摘要复核一致')
if __name__=='__main__':aio.run(main())

