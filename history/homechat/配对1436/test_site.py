import os, subprocess, sys, time, secrets, hashlib, json, pathlib, httpx
from playwright.sync_api import sync_playwright
p=pathlib.Path(__file__).resolve().parent
test=p/'build'/('qa-'+secrets.token_hex(4))
test.mkdir(exist_ok=True)
local='http://127.0.0.1:18756/'
family='http://127.0.0.1:18757/'
proc=subprocess.Popen([sys.executable,'server.py'],env={**os.environ,'HOMECHAT_PORT':'18756','HOMECHAT_DATA':str(test)},stdout=subprocess.DEVNULL)
def ticket():
    s=secrets.token_urlsafe(32)
    (test/'ticket').write_text(hashlib.sha256(s.encode()).hexdigest())
    return s
def api(page,action,**body):
    return page.request.post(page.url.split('#')[0]+'api/'+action,data=body,headers={'X-Home':'1'})
def snap(page,name):
    page.screenshot(path=p/'evidence'/f'{name}.png')
    assert page.evaluate('document.documentElement.scrollWidth<=innerWidth')
try:
    for i in range(30):
        if proc.poll()!=None:raise RuntimeError('qa port busy')
        try:
            if httpx.get(family,trust_env=False).status_code==200:break
        except Exception:time.sleep(.2)
    with httpx.Client(trust_env=False) as cli:
        pub=test/'public-host'
        def probe(url,proto='https'):
            return cli.get(url,headers={'Host':'test.trycloudflare.com','CF-Ray':'qa','X-Forwarded-Proto':proto}).status_code
        assert probe(family)==403
        pub.write_text('test.trycloudflare.com '+str(int(time.time()+60)))
        try:
            assert probe(local)==403 and probe(family)==200 and probe(family,'http')==403
            pub.write_text('test.trycloudflare.com 1')
            assert probe(family)==403
        finally:pub.unlink(missing_ok=True)
        print('PASS local simulation of guest-only forwarding, HTTPS and expiration checks',flush=True)
    with sync_playwright() as pw:
        browser=pw.chromium.launch(channel='chrome',headless=True,args=['--no-proxy-server'])
        a=browser.new_page(viewport={'width':1366,'height':825})
        b=browser.new_page(viewport={'width':390,'height':844},is_mobile=True,has_touch=True)
        for page in (a,b):page.on('pageerror',lambda err:print('JS',str(err)[:140],flush=True))
        a.goto(local+'#'+ticket())
        a.wait_for_selector('#composer',timeout=5000)
        snap(a,'桌面')
        b.goto(family)
        b.wait_for_selector('#auth',timeout=5000)
        snap(b,'登录')
        assert api(b,'owner',ticket=ticket()).status==403
        assert api(b,'chat',text='hello').status==401
        name='家人'+secrets.token_hex(3)
        pwd=secrets.token_urlsafe(14)
        b.click('#join');b.fill('#name',name);b.fill('#pass',pwd);b.click('#enter')
        b.wait_for_selector('#code',timeout=4000)
        code=b.inner_text('#code')
        uid=api(b,'me').json()['id']
        assert api(b,'chat',text='test').status==403
        assert api(a,'change',id=uid,code='wrong',cap=1,state='active').status==400
        a.click('#manage')
        m=a.locator('.member').filter(has_text=name)
        m.locator('input').first.fill('1')
        m.locator('input').last.fill(code)
        m.locator('.solid').click()
        m.get_by_text(name+' · 已批准').wait_for(timeout=4000)
        a.click('#close')
        b.click('#refresh')
        b.wait_for_selector('#composer',timeout=5000)
        snap(b,'手机')
        assert api(b,'members').status==403
        print('PASS pending, roles, owner isolation, code verification, responsive layouts',flush=True)
        b.fill('#input','你好，8 加 9 是多少？请只用阿拉伯数字回答。')
        b.click('#send')
        b.wait_for_selector('.assistant button',timeout=222000)
        answer=b.locator('.assistant').inner_text()
        print('model',answer[:55],flush=True)
        assert '17' in answer
        snap(b,'真实对话')
        cid=api(b,'list').json()[0]['id']
        assert api(a,'read',id=cid).status==404
        assert api(b,'chat',text='quota').status==429
        assert api(b,'logout').status==200
        assert api(b,'login',name=name,password=pwd).status==200
        assert api(b,'read',id=cid).json()[-1]['content'].strip()==answer.strip()
        assert api(a,'change',id=uid,state='blocked',cap=1).status==200
        assert api(b,'read',id=cid).status==401
        assert api(b,'login',name=name,password=pwd).status==403
        assert a.request.post(local+'api/members',headers={'X-Home':'1','Origin':'https://invalid.example'},data={}).status==403
        print('PASS real Qwen response, quota, ownership, sessions, revocation and origin',flush=True)
        browser.close()
finally:proc.terminate();proc.wait()
