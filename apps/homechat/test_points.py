"""End-to-end device, quota and emergency revocation using only a simulated gateway."""
import sys,os,time,hashlib,subprocess,httpx,tempfile,secrets,json,asyncio
from pathlib import Path
if __name__=='__main__' and '--serve' in sys.argv:
    import runpy
    assert os.environ['HOMECHAT_PORT']=='18806'
    sys.path.insert(0,str(Path(os.getenv('TEST_APP','server.py')).resolve().parent))
    import billing
    reports=[]
    billing.read_usage=lambda ts:list(reports)
    real=httpx.AsyncClient
    async def gateway(request):
        assert request.url.host=='127.0.0.1' and request.url.port==3425
        j=json.loads(request.content)
        if j['messages'][-1]['content'].startswith('slow'):await asyncio.sleep(30)
        from datetime import datetime
        rid=secrets.token_hex(16)
        reports.append(dict(model=j['model'].split('/')[-1],response_id=rid,time=datetime.now().astimezone().isoformat(),cost_usd='0.25'))
        body=dict(id=rid,choices=[dict(delta=dict(content='Mock OK'))])
        return httpx.Response(200,text='data: '+json.dumps(body)+'\n\ndata: [DONE]\n')
    httpx.AsyncClient=lambda **kwargs:real(transport=httpx.MockTransport(gateway),**kwargs)
    runpy.run_path(os.getenv('TEST_APP','server.py'),run_name='__main__')
    sys.exit()

from playwright.sync_api import sync_playwright
def run(tmp):
    proc=subprocess.Popen([sys.executable,__file__,'--serve'],env={**os.environ,'HOMECHAT_DATA':tmp,'HOMECHAT_PORT':'18806'})
    local='http://127.0.0.1:18806/'
    guest='http://127.0.0.1:18807/'
    ticket=secrets.token_urlsafe(32)
    (Path(tmp)/'ticket').write_text(hashlib.sha256(ticket.encode()).hexdigest())
    def api(p,action,**kw):
        return p.request.post(p.url.split('#')[0]+'api/'+action,data=kw,headers={'X-Home':'1','X-Home-Model':'magpie'})
    try:
        for i in range(40):
            assert proc.poll()==None
            try:
                if httpx.get(local,trust_env=False).status_code==200:break
            except httpx.HTTPError:time.sleep(.15)
        with sync_playwright() as pw:
            browser=pw.chromium.launch(channel='chrome',args=['--no-proxy-server'])
            owner=browser.new_page()
            owner.goto(local+'#'+ticket)
            owner.wait_for_selector('#manage')
            pages=[]
            for width in (360,390,430):
                p=browser.new_page(viewport={'width':width,'height':800},is_mobile=True,has_touch=True)
                p.set_default_timeout(9000)
                p.goto(guest)
                code=p.inner_text('#code').replace(' ','')
                assert api(owner,'approve',id=0,cap=40,code=code).status==200
                p.reload()
                p.wait_for_selector('#input')
                pages.append(p)
            a,b,c=pages
            assert api(a,'save-file',name='demo.json',body='{"a":1}',version=0).status==200
            assert api(b,'open-file',name='demo.json').status==404
            assert api(b,'files').json()==[]
            assert api(b,'delete-file',name='demo.json',version=1).status==409
            assert api(a,'open-file',name='demo.json').json()['version']==1
            assert api(a,'save-file',name='../demo',body='',version=0).status==400
            a.click('#expand')
            a.click('#workspace')
            a.get_by_text('demo.json',exact=True).click()
            a.get_by_text('格式化 JSON',exact=True).click()
            assert '  "a"' in a.input_value('.fileEditor')
            a.click('#close')
            a.click('#veil',position={'x':350,'y':300})
            p=a
            p.on('pageerror',lambda e:print('err',str(e)[:100],flush=True))
            p.on('response',lambda r:print('status',r.status,flush=True) if r.status>=400 else None)
            p.click('#model')
            p.click('[data-model=astra]')
            assert api(a,'me').json()['wallet']['balance']==500
            for i in range(6):
                p.fill('#input','mock '+str(i))
                p.click('#send')
                try:p.locator('.assistant button[aria-label="复制回复"]').nth(i).wait_for(timeout=6000)
                except Exception:
                    print(p.text_content('#toast'),api(a,'me').json()['wallet'],flush=True)
                    if (Path(tmp)/'model-status.log').exists():print((Path(tmp)/'model-status.log').read_text())
                    raise
            assert api(a,'me').json()['wallet']['balance']==350
            assert api(b,'me').json()['wallet']['balance']==500
            assert len(api(a,'ledger').json())==6
            assert api(a,'ledger').json()[0]['cost']==25
            owner.click('#manage')
            owner.wait_for_selector('.member summary')
            assert '积分' in owner.inner_text('.member summary')
            owner.click('#close')
            p.reload()
            p.click('#model')
            assert 'GPT-6.3' in p.inner_text('#content')
            assert p.evaluate('document.documentElement.scrollWidth<=innerWidth && document.getElementById("modal").scrollWidth<=document.getElementById("modal").clientWidth+1')
            p.screenshot(path='evidence/新版积分.png')
            p.click('#close')
            for i in range(14):
                res=api(a,'chat',text='amount',model='glm')
                assert res.status==200,res.text()[:40]
            assert api(a,'me').json()['wallet']['balance']==0
            assert api(a,'chat',text='denied',model='glm').status==429
            assert api(owner,'guard-mode',strict=True).status==200
            for p in [b,c]:
                p.fill('#input','slow '+str(p.viewport_size['width']))
                p.click('#send')
            for i in range(40):
                if api(owner,'me').json()['guard']['running']==2:break
                time.sleep(.05)
            else:raise AssertionError('missing tasks')
            assert api(owner,'chat',model='glm',text='test').status==503
            for p in [b,c]:p.wait_for_selector('#gate',timeout=9500)
            owner.reload()
            owner.click('#manage')
            owner.wait_for_selector('.member summary')
            owner.screenshot(path='evidence/站长保护暂停.png')
            assert api(owner,'me').json()['guard']['paused']
            assert api(b,'me').status==401
            assert api(owner,'resume',confirm=True).status==200
            assert api(c,'me').status==401
            print('PASS real HTTP simulated gateway: mobile 6 turns and 150 points, three concurrent devices, forced signout, local recovery',flush=True)
            browser.close()
    finally:
        proc.terminate()
        proc.wait()
if __name__=='__main__':
    with tempfile.TemporaryDirectory() as tmp:run(tmp)
