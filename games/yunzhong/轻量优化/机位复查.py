from pathlib import Path
import sys,json,math
from playwright.sync_api import sync_playwright
root=Path(__file__).resolve().parent
out=root/'复验'
views=[('入口',0,53,0,.145),('近钟',-4.7,44.5,0,.12),('石栏',3.1,16,-.79,.025),('山门',0,-34,0,.19),('莲台',0,-65,0,.36),('侧岭',0,-58,1.08,-.13),('金身',0,-67,0,.453),('夜景',0,-67,0,.453),('夜游',0,53,0,.15)]
with sync_playwright() as pw:
 b=pw.chromium.launch(channel='msedge',headless=True,args=['--disable-background-networking','--disable-sync','--disable-component-update','--enable-webgl','--enable-unsafe-swiftshader','--ignore-gpu-blocklist','--no-first-run'])
 for kind in sys.argv[1:]:
  g=root.parent/'云钟山境-高模' if kind.startswith('orig') else root
  p=b.new_page(viewport={'width':1120,'height':648},device_scale_factor=1,offline=True);errors=[];report=[]
  p.on('pageerror',lambda e:errors.append(str(e)[:230]))
  p.on('console',lambda m:errors.append(m.text[:230]) if m.type=='error' else None)
  p.on('request',lambda r:errors.append('http') if r.url.startswith('http') else None)
  p.set_default_timeout(90000)
  p.goto((g/'双击游玩.html').as_uri()+'#check',wait_until='domcontentloaded')
  p.wait_for_function('!!window.demo');p.locator('#start').click()
  if 'auto' not in kind:
   p.locator('#pause').click();p.locator('#quality').click()
   if 'fine' in kind:p.locator('#quality').click()
   p.locator('#resume').click()
  p.evaluate('demo.tick(245,1/60,true)')
  for i,(label,*coords) in enumerate(views):
   if i==6:
    p.keyboard.press('p');p.locator('#zoom').click();p.locator('#zoom').click()
   if i==7:p.keyboard.press('n');p.evaluate('demo.tick(267,1/60,false)')
   if i==8:p.keyboard.press('p')
   stats=p.evaluate('pos=>{demo.place(...pos);return demo.read()}',coords)
   report.append([label,stats]);p.screenshot(path=out/(kind+'_'+label+'.png'))
  print(kind,'captures',len(report),'errors',errors,flush=True)
  (out/(kind+'_机位.json')).write_text(json.dumps(report,ensure_ascii=False,indent=1),'utf8')
  assert not errors,errors
  p.close()
 b.close()
