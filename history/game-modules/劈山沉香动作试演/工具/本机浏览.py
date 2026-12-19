"""只在全新无头上下文打开本地文件。不在主用户浏览器运行。"""
from contextlib import contextmanager
import os,tempfile
from pathlib import Path
R=Path(__file__).resolve().parents[1];O=R/'运行记录/1218';TMP=R/'缓存'
os.chdir(R)
for k in ['TEMP','TMP','TMPDIR']:os.environ[k]=str(TMP)
tempfile.tempdir=str(TMP)
from playwright.sync_api import sync_playwright
@contextmanager
def local(record=False):
 with sync_playwright() as api:
  env={**os.environ,'APPDATA':str(TMP),'LOCALAPPDATA':str(TMP)}
  b=api.chromium.launch(headless=True,env=env,args=['--disable-background-networking','--disable-sync','--disable-component-update','--disable-gpu','--no-first-run','--disable-crash-reporter','--disable-breakpad','--disable-extensions','--disable-default-apps','--no-default-browser-check','--disable-translate'])
  c=b.new_context(viewport={'width':1440,'height':900},offline=True,accept_downloads=False,service_workers='block',reduced_motion='reduce' if record else 'no-preference')
  p=c.new_page();errors=[]
  p.on('console',lambda m:errors.append(m.text) if m.type=='error' else None)
  p.on('pageerror',lambda e:errors.append(str(e)))
  p.on('requestfailed',lambda q:errors.append(q.url+' '+str(q.failure)))
  try:
   p.goto((R/'动作台.html').as_uri())
   p.locator('#clips button').first.wait_for(state='visible',timeout=16000)
   yield p
  finally:
   c.close();b.close()
   if errors:raise RuntimeError(errors[:5])
if __name__=='__main__':
 with local(True) as p:
  p.screenshot(path=str(TMP/'台.png'),full_page=True)
  print(p.evaluate("({title:document.title,num:Object.keys(lab.scenes).length})"))
  print(p.evaluate("()=>{try{return document.querySelector('canvas').toDataURL('image/jpeg').length}catch(e){return String(e)}}"))
  p.evaluate("lab.select('wallKick',false);lab.seek(39)")
  p.set_viewport_size({'width':960,'height':540})
  p.screenshot(path=str(TMP/'墙.png'),full_page=True)

