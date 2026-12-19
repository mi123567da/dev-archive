import os,sys,json
from pathlib import Path
from contextlib import closing
ROOT=Path(__file__).resolve().parent
os.chdir(ROOT)
for k in ('TMP','TEMP','TMPDIR'):os.environ[k]=str(ROOT/'运行临时')
for k in ('DEBUG','PWDEBUG'):os.environ.pop(k,None)
v=sys.argv[1]
sys.path.insert(0,str(ROOT/('副本' if v=='after' else '备份-修改前')/'tests'))
import ui
out=ROOT/'实测'/v
out.mkdir(exist_ok=True,parents=True)
rows=[]
sizes=[(w,h,z) for w,h in [(1280,720),(1024,600),(1600,900)] for z in (100,125,150)]
def screen(scene,selector,grid=True):
 for w,h,z in (sizes if grid else sizes[:1]):
  scale=z/100
  width,height=round(w/scale),round(h/scale)
  c.send('Emulation.setDeviceMetricsOverride',dict(width=width,height=height,deviceScaleFactor=scale,mobile=False))
  p.evaluate("()=>{window.scrollTo(0,0);document.querySelectorAll('.depart,.modal,.modal-card').forEach(e=>e.scrollTop=0)}")
  p.evaluate('()=>new Promise(r=>requestAnimationFrame(()=>requestAnimationFrame(()=>r())))')
  results=p.evaluate("""sel=>[...document.querySelectorAll(sel)].map(e=>{
   const b=e.getBoundingClientRect();let top=0,bottom=innerHeight,left=0,right=innerWidth;
   for(let t=e.parentElement;t;t=t.parentElement){
    const s=getComputedStyle(t),r=t.getBoundingClientRect();
    if(s.overflowY!='visible'){top=Math.max(top,r.top);bottom=Math.min(bottom,r.bottom)}
    if(s.overflowX!='visible'){left=Math.max(left,r.left);right=Math.min(right,r.right)}
   }
   let hit=document.elementFromPoint(b.x+b.width/2,b.y+b.height/2);
   return {name:e.id||e.className,box:[b.x,b.y,b.right,b.bottom].map(Math.round),full:b.width>0&&b.height>0&&b.x>=left-1&&b.y>=top-1&&b.bottom<=bottom+1&&b.right<=right+1,hit:!!hit&&e.contains(hit),overflow:e.scrollWidth-e.clientWidth}
  })""",selector)
  name=f'{scene}-{w}x{h}-{z}'
  import base64
  from PIL import Image
  photo=out/(name+'.jpg')
  photo.write_bytes(base64.b64decode(c.send('Page.captureScreenshot',dict(format='jpeg',quality=92,fromSurface=True,captureBeyondViewport=False,clip=dict(x=0,y=0,width=w/scale,height=h/scale,scale=1)))['data']))
  with Image.open(photo) as im:
   assert abs(im.width-w)<=1 and abs(im.height-h)<=1,(name,im.size)
   actual=list(im.size)
  rows.append(dict(name=name,pixels=actual,css=[width,height],items=results,toast=p.locator('#toast-container').inner_text(),pet=p.locator('#pet-hud').inner_text()))
  (out/'layout.json').write_text(json.dumps(rows,ensure_ascii=False,indent=1),encoding='utf8')
 print(v,scene,len(rows),flush=True)
 c.send('Emulation.setDeviceMetricsOverride',dict(width=1280,height=720,deviceScaleFactor=1,mobile=False))
with ui.demo() as url,ui.sync_playwright() as pw,closing(pw.chromium.launch(headless=True,args=['--disable-background-networking','--disable-component-update','--no-proxy-server','--host-resolver-rules=MAP * ~NOTFOUND, EXCLUDE 127.0.0.1'])) as browser:
 with closing(browser.new_context(viewport={'width':1280,'height':720},reduced_motion='reduce')) as ctx:
  p=ctx.new_page()
  c=ctx.new_cdp_session(p)
  run=ui.Run(p,1280,'gale','standard',[])
  p.goto(url,wait_until='load')
  run.visible('#connection.online')
  screen('online','#create-btn,#join-btn,#upgrade-btn,#upgrade-btn>small')
  p.locator('.mode-card[data-mode="solo"]').click()
  p.locator('[data-preset=standard]').click()
  for role in ('shade','bloom','blade','gale'):
   p.locator('.portrait-wrap[data-character="'+role+'"]').click()
   screen('select-'+role,'.portrait-wrap,#practice-btn,#upgrade-btn,#upgrade-btn>small,#character-detail',role=='gale')
  p.locator('#practice-btn').click()
  run.visible('#camp-btn:enabled')
  p.keyboard.press('b')
  run.visible('#shop-filters [data-forge-season="summer"]').click()
  run.visible('#shop-filters [data-forge-season="summer"].active')
  screen('camp','#shop-title,#shop-filters,#shop-items [data-camp-action="buy"],#shop-modal .close-button')
  p.locator('#shop-items [data-camp-action="buy"][data-slot="weapon"]').click()
  run.visible('#shop-items [data-slot="weapon"][data-camp-action="upgrade"]')
  screen('equipped','#shop-filters,#shop-items [data-camp-action="upgrade"],#shop-items [data-camp-action="forge"],#shop-items [data-camp-action="buy"]')
  p.keyboard.press('Escape')
  p.locator('#shop-modal').wait_for(state='hidden')
  assert not run.errors,dict(run.errors)
  p.close()
  p=ctx.new_page()
  c=ctx.new_cdp_session(p)
  run=ui.Run(p,1280,'gale','stage',[])
  run.start(url)
  p.keyboard.press('e')
  run.visible('#toast-container .toast')
  screen('before-R','#ability-bar .active-ability',False)
  p.keyboard.press('r')
  p.locator('.pet-chip').filter(has_text='存活 1').wait_for()
  screen('skills','#ability-bar .active-ability,#pet-hud')
  p.keyboard.press('e')
  p.locator('.pet-chip').filter(has_text='↑').wait_for()
  screen('boost','#ability-bar .active-ability,#pet-hud',False)
  p.keyboard.press('F2')
  run.visible('#choice-cards button:nth-child(3):enabled')
  screen('choice','#choice-cards button,#choice-subtitle')
  p.keyboard.press('Digit1')
  p.locator('#choice-modal').wait_for(state='hidden')
  p.keyboard.press('F7')
  run.visible('#result-modal')
  screen('result','#result-title,#result-back,#result-retry')
  print('errors',dict(run.errors),flush=True)
  assert not run.errors

