"""Local Playwright runner. Captures browser output verbatim. No image editing."""
from pathlib import Path
from contextlib import contextmanager
from playwright.sync_api import sync_playwright
import os, re, base64, subprocess, tempfile, json, sys
ROOT=Path(__file__).resolve().parent
APP=ROOT/'行路样板'
PUBLIC=APP/'source/app/public'
LOG=ROOT/'运行记录/1218-行路'
def capture(path,url):
    assert url.startswith('data:image/') and ';base64,' in url
    data=base64.b64decode(url.split(',',1)[1],validate=True)
    path.parent.mkdir(exist_ok=True,parents=True)
    tmp=path.with_suffix(path.suffix+'.part')
    tmp.write_bytes(data)
    tmp.replace(path)
def save(path,data):
    path.write_text(json.dumps(data,ensure_ascii=False,indent=2)+'\n',encoding='utf8')
@contextmanager
def local():
    os.chdir(ROOT)
    errors=[]
    with tempfile.TemporaryDirectory(dir=ROOT,prefix='.browser-') as scratch:
        old={k:os.environ.get(k) for k in ['TEMP','TMP','TMPDIR']}
        os.environ.update({key:scratch for key in old})
        proc=subprocess.Popen(['node','demo.mjs','--pipe'],cwd=APP,stdin=subprocess.PIPE,stdout=subprocess.PIPE,encoding='utf8')
        try:
            addr=proc.stdout.readline().strip()
            assert re.fullmatch(r'http://127\.0\.0\.1:\d+/',addr),addr
            with sync_playwright() as pw:
                browser=pw.chromium.launch(headless=True,args=['--disable-background-networking','--disable-component-update','--disable-sync','--disable-breakpad'])
                try:
                    ctx=browser.new_context(viewport={'width':1280,'height':720},service_workers='block')
                    ctx.route('**/*',lambda r:r.continue_() if r.request.url.startswith(addr) else r.abort())
                    page=ctx.new_page()
                    page.on('pageerror',lambda e: errors.append(str(e)))
                    page.on('console',lambda e: errors.append(e.text[:200]) if e.type=='error' else None)
                    yield addr,page,errors
                    assert not errors,errors
                finally:
                    browser.close()
        finally:
            proc.communicate('stop\n',timeout=12)
            for key,val in old.items():
                if val is None: os.environ.pop(key,None)
                else: os.environ[key]=val
def build():
    with local() as (url,page,errors):
        page.goto(url+'weave.html',wait_until='commit')
        page.locator('html[data-ready]').wait_for(state='attached',timeout=150000)
        print('Atlas ready (ms)',page.evaluate('compile.elapsed'),flush=True)
        def take(path,*args):
            capture(path,page.evaluate('a=>compile.export(...a)',args))
        take(LOG/'S16/全图层次.png','composite',0,0,1440,960)
        take(LOG/'S15/营地至夏区.png','ground',2110,935,1280,720)
        take(LOG/'S16/浅溪与岸影.png','environment',2110,935,1280,720)
        for layer in ['ground','environment']:
            take(PUBLIC/f'assets/B-{layer}.webp',layer,0,0,4800,3200,'image/webp')
        # S15 full-density cutouts. They retain shared edge continuity and contain no props.
        tiles=[]
        for y in range(0,3200,512):
            for x in range(0,4800,512):
                w=min(512,4800-x);h=min(512,3200-y)
                name=f'g-{x}-{y}.png'
                take(LOG/'S15/图块'/name,'ground',x,y,w,h)
                tiles.append(dict(x=x,y=y,width=w,height=h,file=name))
        save(LOG/'S15/图块/索引.json',tiles)
        print('B atlas layers and',len(tiles),'PNG tiles saved',flush=True)
if __name__=='__main__':
    build()


