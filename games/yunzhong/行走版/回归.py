from 测路 import *
def hit(code):
 p.evaluate("""code=>{for(const type of ['keydown','keyup'])window.dispatchEvent(new KeyboardEvent(type,{code,bubbles:true}))}""",code)
def click(name):
 p.evaluate("name=>document.getElementById(name).click()",name)
def wait(js):
 p.wait_for_function(js,timeout=120000)
def visible(name):
 wait("!document.getElementById('"+name+"').hidden")
def checkclock():
 assert p.evaluate("""()=>{const c=document.querySelector('#clock'), q=document.querySelector('#quest'),rc=c.getBoundingClientRect(),now=new Date();return c.textContent===[now.getHours(),now.getMinutes()].map(n=>String(n).padStart(2,'0')).join(':')&&rc.left>document.querySelector('#place').getBoundingClientRect().right&&q.getBoundingClientRect().right<document.querySelector('#controls').getBoundingClientRect().left}""")
def saved():return p.evaluate("JSON.parse(localStorage.getItem('cloudbell.adventure.travel.v1'))")
errors=[]
with sync_playwright() as pw:
 await_slot()
 b=start(pw);p=b.new_page(viewport={'width':940,'height':570},device_scale_factor=1,offline=True);lower()
 p.on('pageerror',lambda e:errors.append(str(e)[:200]))
 p.on('console',lambda m:errors.append(m.text[:140]) if m.type=='error' else None)
 p.on('request',lambda r:errors.append('external') if r.url.startswith('http') else None)
 p.set_default_timeout(100000)
 p.goto(paths['B'].as_uri(),wait_until='domcontentloaded');lower()
 wait("document.getElementById('loader').hidden")
 assert p.evaluate("!window.demo&&localStorage.length===0")
 click('start');visible('hud');checkclock()
 p.screenshot(path=out/'普通入山.png')
 hit('KeyN');p.wait_for_timeout(3200);assert '日景' in p.locator('#night').text_content()
 p.screenshot(path=out/'普通夜雾.png')
 hit('KeyN');p.wait_for_timeout(800)
 result={'device':'edge headless '+b.version,'path':[],'clock':True,'archive':hashlib.sha256(paths['B'].read_bytes()).hexdigest()}
 for i,title in enumerate(['渡云钟','松涛钟','日照钟','金莲']):
  hit('KeyG');visible('interact');assert title in p.locator('#interact').text_content(),title
  if i==2:p.screenshot(path=out/'普通第三钟.png')
  hit('KeyE')
  if i<3:assert saved()['stage']==i+1
  result['path'].append(title)
  if i==1:
   p.reload();wait("document.getElementById('loader').hidden");visible('continue');click('continue')
   assert '日照钟' in p.locator('#objective').text_content();checkclock()
   result['resume2']=True
 visible('modal');wait("document.getElementById('puzzleInfo').textContent.includes('轮到')")
 hit('Digit2');assert '再试' in p.locator('#puzzleInfo').text_content()
 for code in ['1','3','2','3']:hit('Digit'+code)
 visible('win');assert saved()['stage']==4;result['puzzle']=True
 click('roam');visible('hud');checkclock()
 hit('KeyP');click('zoom');assert p.locator('#zoom').text_content()!='1.0×'
 click('photoEnd');hit('Escape')
 for label in ['流畅','精细','自动']:
  click('quality');assert label in p.locator('#quality').text_content()
  p.wait_for_timeout(550)
 click('resume');p.set_viewport_size({'width':390,'height':844});p.wait_for_timeout(550);checkclock()
 p.reload();wait("document.getElementById('loader').hidden");visible('continue');click('continue')
 assert '自由漫游' in p.locator('#objective').text_content()
 checkclock()
 result.update(resume4=True,quality=True,zoom=True,narrowClock=True,errors=errors)
 assert not errors,errors
 (out/'普通页回归.json').write_text(json.dumps(result,ensure_ascii=False,indent=2),'utf8')
 print('smoke pass',result,flush=True)
 b.close()