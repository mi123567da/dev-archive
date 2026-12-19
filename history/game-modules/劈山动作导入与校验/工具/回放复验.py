from pathlib import Path
import json
from playwright.sync_api import sync_playwright
root=Path(__file__).resolve().parent.parent
out=root/'运行记录/1218-08/P22'
evidence={'tested':{},'errors':[],'captures':[]}
with sync_playwright() as api:
    browser=api.chromium.launch(headless=True,args=['--disable-background-networking','--disable-sync','--no-first-run','--disable-gpu'])
    context=browser.new_context(offline=True,viewport={'width':1280,'height':720})
    page=context.new_page()
    page.set_default_timeout(6000)
    page.on("pageerror",lambda e:evidence['errors'].append(str(e)))
    page.on("console",lambda m:evidence['errors'].append(m.text) if m.type=='error' else None)
    page.goto((out/'动作回放.html').as_uri(),wait_until='load')
    try:page.locator('body[data-ready=yes]').wait_for()
    except Exception:
        print(evidence['errors'][:5])
        raise
    page.locator('#play').click()
    assert page.locator('#play').text_content()=='播放'
    assert page.locator('nav button').count()==13
    def pick(key):
        page.locator('nav button[data-key="'+key+'"]').click()
        assert page.locator('nav button[aria-pressed=true]').get_attribute('data-key')==key
    def frame(i):
        page.locator(f'#steps [data-i="{i}"]').click()
        assert page.locator('#steps [aria-current=true]').get_attribute('data-i')==str(i)
    def capture(name):
        page.evaluate('window.scrollTo(0,0)')
        page.screenshot(path=out/(name+'.png'),full_page=True)
        evidence['captures'].append([name,page.viewport_size])
    page.locator('#next').click()
    page.locator('#next').click()
    assert '第 2 帧' in page.locator('#status').text_content()
    capture('命中对照')
    keys=page.locator('nav button').evaluate_all('buttons=>buttons.map(b=>b.dataset.key)')
    for k in keys:
        pick(k)
        n=page.locator('#steps button').count()
        frame(0);frame(n-1)
        assert '静帧' in page.locator('#clock').text_content()
        page.locator('#flip').click()
        assert '朝右' in page.locator('#flip').text_content()
        page.locator('#flip').click()
        if k:
            for rate in (30,60,120):
                page.locator('#rate').select_option(label=f'{rate} Hz')
                expected=(rate==30 and k in ['bow6','crawl'])
                assert bool(page.locator('#warning').text_content())==expected,(k,rate)
            page.locator('#rate').select_option(label='60 Hz')
        evidence['tested'][k]=n
    for key,i,name in [('bow6',2,'拉弓挂点'),('sword6',3,'持剑挂点'),('hurt',0,'受击对照'),('wall',1,'挂壁对照')]:
        pick(key);frame(i);capture(name)
    page.set_viewport_size({'width':960,'height':540})
    page.locator('#view').select_option(label='960 × 540')
    pick('crawl');frame(7);capture('爬行对照')
    for width in [960,1280]:
        page.set_viewport_size({'width':width,'height':540 if width==960 else 720})
        assert page.evaluate('document.documentElement.scrollWidth<=innerWidth')
    page.locator('#show').uncheck()
    pick('jump');frame(1);page.locator('#prev').click()
    assert '静帧' not in page.locator('#clock').text_content()
    page.locator('#speed').select_option('1')
    page.locator('#chain').check()
    pick('bow6')
    page.locator('#play').click()
    page.locator('nav button[data-key=sword6][aria-pressed=true]').wait_for()
    page.locator('#chain').uncheck()
    page.locator('#play').click()
    assert not evidence['errors'],evidence['errors']
    browser.close()
evidence.update({'offline':True,'headless':True,'controls':'播放、暂停、原速、慢速、逐帧、镜像、连播、两档视口和三档采样'})
(out/'回放复验.json').write_text(json.dumps(evidence,ensure_ascii=False,indent=2),encoding='utf8')
print('REPLAY',len(evidence['tested']),'tracks',len(evidence['captures']),'views',len(evidence['errors']),'errors')
