"""Controlled HUD-only replay. Real defeat and revival are tested separately in 边界.mjs."""
import sys,os,json
from pathlib import Path
from contextlib import closing
root=Path(__file__).resolve().parent
os.chdir(root)
for k in ('TMP','TEMP','TMPDIR'):os.environ[k]=str(root/'运行临时')
for k in ('DEBUG','PWDEBUG'):os.environ.pop(k,None)
sys.path.insert(0,str(root/'副本/tests'))
import ui
def fixture(route):
 src=(root/'副本/source/app/public/app.js').read_text(encoding='utf8')
 k="const ownPets=(state.pets||[]).filter(p=>p.ownerId===own.id)"
 assert src.count(k)==1
 src=src.replace(k,k+".map(p=>window.testWindDown&&p.kind==='spirit'?{...p,hp:0,reviveLeft:30}:p)")
 route.fulfill(status=200,content_type='application/javascript',body=src)
with ui.demo() as url,ui.sync_playwright() as pw,closing(pw.chromium.launch(headless=True,args=['--disable-background-networking','--no-proxy-server','--host-resolver-rules=MAP * ~NOTFOUND, EXCLUDE 127.0.0.1'])) as browser:
 with closing(browser.new_context(viewport={'width':1024,'height':600},reduced_motion='reduce')) as ctx:
  p=ctx.new_page()
  p.route('**/app.js*',fixture)
  run=ui.Run(p,1280,'gale','stage',[])
  run.start(url)
  p.keyboard.press('r')
  p.locator('.pet-chip').filter(has_text='存活 1').wait_for()
  p.evaluate('window.testWindDown=true')
  p.locator('.pet-chip').filter(has_text='E 立即复活').wait_for()
  down=p.locator('#pet-hud').inner_text()
  p.screenshot(path='实测/风灵倒地-受控回放.jpg',type='jpeg',quality=92,animations='disabled')
  p.evaluate('window.testWindDown=false')
  p.locator('.pet-chip').filter(has_text='存活 1').wait_for()
  up=p.locator('#pet-hud').inner_text()
  assert '立即复活' not in up and not run.errors
  Path('实测/受控回放.json').write_text(json.dumps(dict(note='页面仅模拟风灵倒地的快照字段，服务端另验',down=down,up=up,errors=dict(run.errors)),ensure_ascii=False,indent=1),encoding='utf8')
  print(down,up)
