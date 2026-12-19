from 看屏 import ROOT,OUT,browser_init
from playwright.sync_api import sync_playwright
import hashlib,json,csv,struct
from pathlib import Path
def digest(path):return hashlib.sha256(path.read_bytes()).hexdigest()
def source(name):return json.loads((OUT/name).read_text(encoding='utf8'))
def read(path):
    with path.open(encoding='utf-8-sig',newline='') as f:
        return list(csv.DictReader(f))
page=ROOT/'劈山·弓索捷径.html'
browser,main,tolerances=map(source,['浏览器.json','实跑.json','容差.json'])
assert browser['sha256']==main['sha256']==digest(page)
assert browser['status']==tolerances['summary']['status']=='PASS'
assert main['main']['finish']['room']=='S' and main['main']['directions']==62
assert main['main']['finish']['seeds']==17 and main['main']['win']['seeds']==0
assert main['main']['finish']['falls']==0 and main['probe']['finish']['falls']==2
assert len(read(ROOT/'碰撞站立线.csv'))==145 and len(read(ROOT/'落点与门向.csv'))==62
for row in read(ROOT/'资料'/'来源.csv'):assert digest(Path(row['Path']))==row['Hash'].lower()
assert digest(ROOT/'资料'/'旧版山石岔路.png')==read(ROOT/'资料'/'来源.csv')[-1]['Hash'].lower()
shots=0
for test in browser['tests']:
    w,h=test['viewport']
    assert test['realTimeStartToUnderpassAndRestart'] and not test['errors'] and not test['network']
    for result in test['results']:
        finished=main['main' if result['name']=='全程' else 'probe']['finish']
        assert all(result['finish'][k]==v for k,v in finished.items())
        for name,tick,sha in result['screens']:
            pic=OUT/str(w)/(name+'.png')
            assert digest(pic)==sha
            assert struct.unpack('>II',pic.read_bytes()[16:24])==(w,h)
            shots+=1
assert shots==52
with sync_playwright() as p:
    b=browser_init(p)
    try:
        v=b.new_page(viewport=dict(width=1366,height=768),offline=True,accept_downloads=False)
        err=[]
        v.on('pageerror',lambda e:err.append(str(e)))
        v.goto((ROOT/'实机对照.html').as_uri())
        tabs=v.locator('nav button')
        assert tabs.count()==10
        for res in ['1280','1920']:
            v.locator('select').select_option(res)
            for index in range(10):
                tabs.nth(index).click()
                assert v.evaluate("""async()=>{const images=[...document.querySelectorAll('figure img')];await Promise.all(images.map(im=>im.decode()));return images.every(im=>im.naturalWidth>0)}""")
                assert v.evaluate("document.documentElement.scrollWidth<=innerWidth")
                if index==0 and res=='1280' and not (OUT/'对照页.png').exists():v.screenshot(path=str(OUT/'对照页.png'))
        v.locator('#i1').click()
        assert v.locator('dialog').is_visible()
        v.keyboard.press('Escape')
        v.locator('a').click()
        assert v.locator('#room').text_content()=='山脚庭院' and not err,err
    finally:b.close()
print('PASS 首尾状态、原件与交付哈希、52 张实机帧、双档 10 组对照、放大与入口')

