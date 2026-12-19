import struct,hashlib
from pathlib import Path
import sys,json,math
from playwright.sync_api import sync_playwright
root=Path(__file__).resolve().parent
out=root/'复验'
views=[('入口',0,53,0,.145),('近钟',-4.7,44.5,0,.12),('石栏',3.1,16,-.79,.025),('山门',0,-34,0,.19),('莲台',0,-65,0,.36),('侧岭',0,-58,1.08,-.13),('金身',0,-67,0,.453),('夜景',0,-67,0,.453),('夜游',0,53,0,.15)]
with sync_playwright() as pw:
 b=pw.chromium.launch(channel='msedge',headless=True,downloads_path=str(out/'导出暂存'),args=['--disable-background-networking','--disable-sync','--disable-component-update','--enable-webgl','--enable-unsafe-swiftshader','--ignore-gpu-blocklist','--no-first-run'])
 p=b.new_page(viewport={'width':940,'height':570},device_scale_factor=1,accept_downloads=True,offline=True)
 errors=[]
 p.on('pageerror',lambda e: errors.append(str(e)[:240]))
 p.on('console',lambda m: errors.append(m.text[:240]) if m.type=='error' else None)
 p.on('request',lambda r:errors.append('http') if r.url.startswith('http') else None)
 p.set_default_timeout(155000)
 p.goto((root/'双击游玩.html').as_uri()+'#check',wait_until='domcontentloaded')
 p.wait_for_function('!!window.demo')
 p.locator('#start').click()
 p.locator('#pause').click();p.locator('#quality').click();p.locator('#resume').click()
 before=p.evaluate('demo.tick(25)')
 with p.expect_download(timeout=170000) as dl:
  length=p.evaluate('demo.exportLevel()')
 fpath=dl.value.path()
 assert length==fpath.stat().st_size
 with fpath.open('rb') as f:
  magic,version,count,chunk,tag=struct.unpack('<4sIII4s',f.read(20))
  assert (magic,version,count,tag)==(b'glTF',2,length,b'JSON')
  g=json.loads(f.read(chunk))
 tri=0
 for n in g['nodes']:
  if 'mesh' in n:
   for pr in g['meshes'][n['mesh']]['primitives']:
    a=g['accessors'][pr.get('indices',pr['attributes']['POSITION'])]
    tri+=a['count']//3
 assert all('bufferView' in a for a in g['images'])
 assert tri==2207585,(tri,len(g['meshes']))
 assert len(g['images'])==8
 after=p.evaluate('demo.tick(2)')
 assert before['tri']==after['tri'] and before['tiers']==after['tiers'],[before,after]
 p.locator('#pause').click();p.locator('#quality').click();p.locator('#resume').click()
 fine=p.evaluate('demo.tick(3)');assert fine['tiers'][1:]==[0,0]
 p.wait_for_timeout(650);p.screenshot(path=out/'精细档.png')
 p.locator('#pause').click();p.locator('#quality').click();p.locator('#resume').click()
 auto=p.evaluate("demo.tick(3)")
 assert sum(auto['tiers'][1:])>10
 p.set_viewport_size({'width':390,'height':844});p.evaluate('demo.tick(10)');p.wait_for_timeout(400)
 p.screenshot(path=out/'竖屏.png')
 assert p.evaluate("""()=>{const r=k=>document.querySelector('#'+k).getBoundingClientRect();return r('clock').left>r('place').right&&r('clock').right<r('controls').left&&r('quest').right<r('controls').left}""")
 assert not errors,errors
 stats=dict(glbBytes=length,meshes=len(g['meshes']),triangles=tri,embeddedImages=len(g['images']),low=before['tri'],lowAfter=after['tri'],fine=fine['tri'],fineTiers=fine['tiers'],auto=auto['tri'],clock390=True,errors=errors)
 print(stats,flush=True)
 (out/'导出与换档.json').write_text(json.dumps(stats,ensure_ascii=False,indent=2),'utf8')
 b.close()
