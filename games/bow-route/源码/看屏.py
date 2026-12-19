"""Playwright 本机 Chrome 无头、临时独立资料和离线策略。"""
import os, json, sys, tempfile, time, hashlib
from pathlib import Path
ROOT=Path(__file__).resolve().parents[1]
OUT=ROOT/'运行记录'/'1218'/'P12'
OUT.mkdir(exist_ok=True,parents=True)
HTML=ROOT/'劈山·弓索捷径.html'
TEMP=OUT/'临时'
TEMP.mkdir(exist_ok=True)
tempfile.tempdir=str(TEMP)
for key in ['TEMP','TMP','TMPDIR']: os.environ[key]=str(TEMP)
from playwright.sync_api import sync_playwright
def browser_init(p):
    return p.chromium.launch(headless=True,executable_path=r'C:\Program Files\Google\Chrome\Application\chrome.exe',
        args=['--disable-background-networking','--disable-extensions','--disable-sync','--no-first-run',
              '--disable-component-update','--disable-breakpad','--disable-crash-reporter','--disable-gpu',
              '--disable-features=Translate','--disable-default-apps','--mute-audio','--no-default-browser-check',
              '--host-resolver-rules=MAP * ~NOTFOUND'])
def run():
    events=[]
    with sync_playwright() as p:
        b=browser_init(p)
        try:
            ctx=b.new_context(viewport=dict(width=1280,height=720),offline=True,service_workers='block',accept_downloads=False)
            page=ctx.new_page()
            page.on('pageerror',lambda e:events.append(str(e)))
            page.goto(HTML.as_uri()+'#replay')
            assert page.evaluate('!!window.P12'),events
            page.screenshot(path=str(OUT/'01-山脚.png'))
            page.keyboard.down('d')
            print(page.evaluate('P12.keyboard(65)'))
            page.keyboard.up('d')
            page.evaluate('P12.keyboard(14)')
            page.screenshot(path=str(OUT/'02-下穿前.png'))
            page.keyboard.down('ArrowDown')
            page.keyboard.press('Space')
            page.keyboard.up('ArrowDown')
            s=page.evaluate('P12.keyboard(40)')
            print(s)
            assert s['f']==1 and s['y']==504 and not events,events
            page.screenshot(path=str(OUT/'03-下穿后.png'))
            ctx.close()
        finally:
            b.close()
if __name__=='__main__':run()

