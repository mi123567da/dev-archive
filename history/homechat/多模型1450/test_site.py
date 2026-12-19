import os, subprocess, sys, time, secrets, hashlib, json, pathlib, httpx
from playwright.sync_api import sync_playwright
p=pathlib.Path(__file__).resolve().parent
test=p/'build'/('qa-'+secrets.token_hex(4))
test.mkdir(exist_ok=True)
local='http://127.0.0.1:18756/'
family='http://127.0.0.1:18757/'
proc=subprocess.Popen([sys.executable,os.getenv('TEST_APP','server.py')],env={**os.environ,'HOMECHAT_PORT':'18756','HOMECHAT_DATA':str(test)},stdout=subprocess.DEVNULL)
def ticket():
    s=secrets.token_urlsafe(32)
    (test/'ticket').write_text(hashlib.sha256(s.encode()).hexdigest())
    return s
def api(page,action,**body):
    return page.request.post(page.url.split('#')[0]+'api/'+action,data=body,headers={'X-Home':'1','X-Home-Model':'magpie'})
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
        b.wait_for_selector('#code',timeout=6000)
        assert b.locator('input[type=password]').count()==0
        b.fill('#nickname','松果')
        b.click('#saveNick')
        b.get_by_text('昵称已保存').wait_for(timeout=4000)
        code=b.inner_text('#code').replace(' ','')
        assert len(code)==8 and code.isdigit()
        assert api(b,'chat',text='test').status==401
        assert api(b,'approve',id=0,cap=1,code=code).status==403
        assert api(b,'login').status==410
        assert api(a,'approve',id=0,code='00000000',cap=1).status==400
        a.click('#manage')
        a.fill('#pairCode',code)
        a.fill('#newNote','仅站长可见的测试备注')
        a.fill('.activate input[type=number]','1')
        a.click('.activate .solid')
        a.locator('.member').first.wait_for(timeout=4000)
        assert api(a,'approve',id=0,code=code,cap=1).status==400
        a.click('#close')
        b.wait_for_selector('#composer',timeout=8200)
        b.reload()
        b.wait_for_selector('#composer',timeout=4500)
        who=api(b,'me').json()
        assert who['name']=='松果' and 'note' not in who
        uid=who['id']
        assert api(b,'members').status==403
        b.click('#profile')
        b.fill('#content .nickLine input','晚风')
        b.click('#content .nickLine button')
        b.locator('#modal').wait_for(state='hidden',timeout=3000)
        assert api(b,'me').json()['name']=='晚风'
        assert api(a,'members').json()[0]['note']=='仅站长可见的测试备注'
        assert '测试备注' not in b.locator('body').inner_text()
        a.click('#manage')
        a.fill('.member input[type=text]','第二条站长备注')
        a.click('.member .solid')
        a.get_by_text('会员设置已保存').wait_for(timeout=3000)
        a.click('#close')
        assert api(a,'members').json()[0]['note']=='第二条站长备注'
        assert all('备注' not in api(b,api_name).text() for api_name in ('me','status','device','list'))
        snap(b,'免密会员')
        print('PASS pairing, one-time code, nickname, private notes, persistence and limits',flush=True)
        b.fill('#input','你好，8 加 9 是多少？请只用阿拉伯数字回答。')
        b.locator('#toast').wait_for(state='hidden',timeout=6000)
        b.click('#send')
        b.wait_for_selector('.assistant button, #toast:not([hidden])',timeout=185000)
        if not b.locator('.assistant button').count(): raise Exception(b.locator('#toast').inner_text())
        answer=b.locator('.assistant').inner_text()
        assert '17' in answer
        snap(b,'免密实聊')
        cid=api(b,'list').json()[0]['id']
        assert api(a,'read',id=cid).status==404
        assert api(b,'chat',text='quota').status==429
        assert api(b,'logout').status==200
        assert api(b,'read',id=cid).status==401
        pair=api(b,'device').json()
        assert api(a,'approve',id=uid,code=pair['code']).status==400
        assert api(a,'approve',id=uid,link=True,code=pair['code']).status==200
        assert '17' in api(b,'read',id=cid).json()[-1]['content']
        assert api(a,'change',id=uid,state='blocked',cap=1).status==200
        assert api(b,'read',id=cid).status==401
        assert a.request.post(local+'api/members',headers={'X-Home':'1','X-Home-Model':'magpie','Origin':'https://invalid.example'},data={}).status==403
        print('PASS Magpie 8+9, quota, re-pairing, history isolation, disabled session and cross-site requests',flush=True)
        browser.close()
finally:proc.terminate();proc.wait()

