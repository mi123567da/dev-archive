from pathlib import Path
import os, sys, json
root=Path(__file__).resolve().parent
tmp=root/'运行记录'/'1218'/'临时'
tmp.mkdir(exist_ok=True)
os.environ.update(TEMP=str(tmp),TMP=str(tmp),TMPDIR=str(tmp),PYTHONDONTWRITEBYTECODE='1')
from playwright.sync_api import sync_playwright
def launch(fn):
    with sync_playwright() as pw:
        browser=pw.chromium.launch(headless=True,args=['--disable-background-networking','--no-first-run','--disable-default-apps','--disable-component-update','--disable-sync'])
        try:
            ctx=browser.new_context(viewport={'width':1280,'height':720},offline=True)
            page=ctx.new_page()
            errors=[]
            def report(s):
                print(s,flush=True)
                errors.append(s)
            page.on('console',lambda msg: report(msg.text[:240]) if msg.type=='error' else None)
            page.on('pageerror',lambda error:report(str(error)[:240]))
            page.on('request',lambda r: report('外联 '+r.url[:20]) if not r.url.startswith('file:') else None)
            page.goto((root/'动作台.html').as_uri(),wait_until='load')
            page.wait_for_function('!!window.lab',timeout=6000)
            fn(page)
            assert not errors,errors
            ctx.close()
        finally:
            browser.close()
def debug(page):
    for job,(id,mode,f) in enumerate([('shade','split',12),('bloom','corridor',25),('gale','utility',12),('blade','chain',35)],19):
        page.evaluate('([id,key,f])=>lab.select(id,key,0,f)',[id,mode,f])
        print(job,page.evaluate('lab.current'))
        page.screenshot(path=str(tmp/f'S{job}.png'))
if __name__=='__main__':
    launch(debug)
