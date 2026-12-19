"""End-to-end device, quota and emergency revocation using only a simulated gateway."""
import sys,os,time,hashlib,subprocess,httpx,tempfile,secrets,json,asyncio
from pathlib import Path
if __name__=='__main__' and '--serve' in sys.argv:
    import runpy
    assert os.environ['HOMECHAT_PORT']=='18806'
    real=httpx.AsyncClient
    async def gateway(request):
        assert request.url.host=='127.0.0.1' and request.url.port==3425
        j=json.loads(request.content)
        if j['messages'][-1]['content'].startswith('slow'):await asyncio.sleep(30)
        return httpx.Response(200,text='data: {"choices":[{"delta":{"content":"Mock OK"}}]}\n\ndata: [DONE]\n')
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
            p=a
            p.click('#model')
            p.click('[data-model=astra]')
            for i in range(5):
                p.fill('#input','mock '+str(i))
                p.click('#send')
                p.locator('.assistant button').nth(i).wait_for()
            assert api(a,'me').json()['astra']['person']==0
            p.reload()
            p.click('#model')
            assert 'GPT-6.3' in p.inner_text('#content')
            assert p.evaluate('document.documentElement.scrollWidth<=innerWidth && document.getElementById("modal").scrollWidth<=document.getElementById("modal").clientWidth+1')
            p.screenshot(path='evidence/会员额度用尽.png')
            p.click('#close')
            assert api(owner,'guard-mode',strict=True).status==200
            for p in [b,c]:
                p.fill('#input','slow '+str(p.viewport_size['width']))
                p.click('#send')
            for i in range(40):
                if api(owner,'me').json()['guard']['running']==2:break
                time.sleep(.05)
            else:raise AssertionError('missing tasks')
            assert api(a,'chat',model='glm',text='test').status==401
            for p in [b,c]:p.wait_for_selector('#gate',timeout=9500)
            owner.reload()
            owner.click('#manage')
            owner.wait_for_selector('.member summary')
            owner.screenshot(path='evidence/站长保护暂停.png')
            assert api(owner,'me').json()['guard']['paused']
            assert api(b,'me').status==401
            assert api(owner,'resume',confirm=True).status==200
            assert api(c,'me').status==401
            print('PASS real HTTP simulated gateway: mobile 5 turns, three concurrent devices, forced signout, local recovery',flush=True)
            browser.close()
    finally:
        proc.terminate()
        proc.wait()
if __name__=='__main__':
    with tempfile.TemporaryDirectory() as tmp:run(tmp)
