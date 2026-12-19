from pathlib import Path
from playwright.sync_api import sync_playwright
root=Path(__file__).resolve().parent
url=(root.parent/'取件码消消乐-Neon版.html').as_uri()
with sync_playwright() as p:
    c=p.chromium.launch(channel='chrome')
    pg=c.new_page(offline=True,reduced_motion='reduce',color_scheme='light')
    pg.on('pageerror',lambda e:print('ERR',e))
    pg.on('console',lambda msg:print(msg.type,msg.text[:140]) if msg.type=='error' else None)
    pg.goto(url)
    for w,h in [(1366,925),(390,844),(320,645),(850,790)]:
        pg.set_viewport_size(dict(width=w,height=h))
        pg.evaluate("document.fonts.ready")
        print(w,pg.locator('.row').count(), pg.evaluate("document.body.scrollWidth"),pg.locator('h1').bounding_box())
        pg.screenshot(path=str(root/f'playwright/{w}.png'))
    c.close()
