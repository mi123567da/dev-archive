from pathlib import Path
import json, os
from playwright.sync_api import sync_playwright
root=Path(__file__).resolve().parent.parent
d=root/'隔离工程/assets/hero_actions_v2'
data=json.loads((d/'portrait_manifest.json').read_text())
cards=[]
for k,rs in data.items():
    for i in ([0,3,7,13] if len(rs)>4 and k!='crawl' else [0,6,7,14] if k=='crawl' else range(4)):
        row=rs[i]; path=d/row['file']
        w=512 if len(rs)>4 else 640
        atlas=path.suffix=='.tres'
        if atlas:path=path.with_name('axe_atlas.png')
        url=path.as_uri()
        cards.append(f'<section><span>{k} · {i}</span><div style="transform:scale(.32);width:{w}px;height:{w}px;background:url({url}) {-(i%2)*w if atlas else 0}px {-i//2*w if atlas else 0}px no-repeat;background-position:{-(i%2)*w if atlas else 0}px {-(i//2)*w if atlas else 0}px;bottom:{(row["bottom"]-w)*.32+4}px;left:{(220-w*.32)/2}px"></div></section>')
with sync_playwright() as p:
    browser=p.chromium.launch(headless=True,args=['--disable-background-networking','--disable-sync','--no-first-run','--disable-gpu'])
    context=browser.new_context(offline=True,viewport={'width':1320,'height':1470})
    page=context.new_page()
    index=root/'隔离运行/抽样.html'
    index.write_text('<!doctype html><meta charset="utf-8"><style>body{margin:0;display:flex;flex-wrap:wrap;background:#dfdacb}section{height:210px;width:220px;box-sizing:border-box;position:relative;border-bottom:1px solid #819ba3}span{font:13px Consolas;color:#543;position:relative;z-index:2}div{position:absolute;transform-origin:bottom left}</style>'+''.join(cards),encoding='utf-8')
    page.goto(index.as_uri(),wait_until='networkidle')
    page.screenshot(path=root/'运行记录/1218-08/P22/原帧抽样.png',full_page=True)
    browser.close()
