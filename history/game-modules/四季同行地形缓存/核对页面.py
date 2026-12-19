"""Local-only interaction checks for the self-contained S07 viewer."""
from pathlib import Path
import os, sys, json
from contextlib import closing
ROOT=Path(__file__).resolve().parent
os.chdir(ROOT)
for k in ('TMP','TEMP','TMPDIR'):os.environ[k]=str(ROOT/'运行临时')
for k in ('DEBUG','PWDEBUG'):os.environ.pop(k,None)
from playwright.sync_api import sync_playwright
out=(ROOT/sys.argv[1]).resolve()
assert out.is_relative_to(ROOT)
with sync_playwright() as pw,closing(pw.chromium.launch(headless=True,args=['--disable-background-networking','--disable-component-update','--no-proxy-server','--host-resolver-rules=MAP * ~NOTFOUND'])) as b:
    p=b.new_page(viewport={'width':1280,'height':880})
    problems=[]
    p.on('pageerror',lambda e:problems.append(e.name))
    p.route('**/*',lambda r:r.continue_() if r.request.url.startswith('file:') else r.abort())
    p.goto((out/'缓存对照.html').as_uri())
    assert not problems,problems
    assert p.locator('#scene option').count()==8
    assert p.locator('#old rect[fill="#d85440"]').count()==2 and p.locator('#fresh rect[fill="#d85440"]').count()==0
    assert p.locator('#at').inner_text()=='116 / 168　冬区'
    p.screenshot(path=out/'逐帧对照.png',full_page=True)
    p.locator('#next').click(); assert p.locator('#slider').input_value()=='117'
    p.locator('#prev').click(); assert p.locator('#slider').input_value()=='116'
    for size in ('1024x600','1280x720','1600x900','3840x2160'):
        for q in ('full','performance'):
            p.locator('#scene').select_option(size+'-'+q)
            assert p.locator('svg').count()==2
            for where in (1,14,65,116,168):
                p.locator('#slider').fill(str(where))
                assert p.locator('#at').inner_text().startswith(f'{where} / 168')
    p.locator('#jump').click()
    assert p.locator('#scene').input_value()=='3840x2160-full'
    p.set_viewport_size({'width':390,'height':844})
    assert p.evaluate('()=>document.documentElement.scrollWidth<=innerWidth')
    assert not problems,problems
    print('PASS local viewer 8 scenarios, 40 frame checks, winter 2 -> 0, desktop + phone width')
    p.set_viewport_size({'width':1280,'height':760})
    for mode in ['original','center']:
        p.goto((out/f'冬区-{mode}.jpg').as_uri())
        assert p.evaluate('()=>document.images[0].naturalWidth===3840&&document.images[0].naturalHeight===2160')
    print('PASS both winter canvas captures (3840 x 2160)')
