"""Use synthetic members, isolated SQLite & fake SSE only. No personal credentials or real upstream."""
import os,sys,asyncio,json,tempfile,importlib,time,hashlib,httpx
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import patch

async def verify(tmp):
    os.environ.update(HOMECHAT_DATA=tmp,HOMECHAT_PORT='18766')
    sys.path.insert(0,str(Path(os.getenv('TEST_APP','server.py')).resolve().parent))
    import server as s
    requests=[];started=asyncio.Event();release=asyncio.Event();holding=set()
    async def fake(req):
        j=json.loads(req.content)
        assert req.url.host=='127.0.0.1' and j['store'] is False
        requests.append(j['model'])
        text=j['messages'][-1]['content']
        if text.startswith('wait'):
            holding.add(text)
            if len(holding)==2:started.set()
            try:await release.wait()
            finally:holding.discard(text)
        return httpx.Response(200,text='data: {"choices":[{"delta":{"content":"yes"}}]}\n\ndata: [DONE]\n')
    mock=SimpleNamespace(AsyncClient=lambda **opts:httpx.AsyncClient(transport=httpx.MockTransport(fake),**opts))
    def client(port=18767):
        return httpx.AsyncClient(base_url='http://127.0.0.1:'+str(port),transport=httpx.ASGITransport(app=s.app),headers={'X-Home':'1','X-Home-Model':'magpie'})
    owner=client(18766)
    async def post(c,action,**data):return await c.post('/api/'+action,json=data)
    async def me(c):return (await post(c,'me')).json()
    async def chat(c,text='t',model='astra'):return await post(c,'chat',text=text,model=model,temporary=False)
    async def pair(c,uid=0):
        pending=(await post(c,'device')).json()
        assert 'code' in pending and (await chat(c)).status_code==401
        assert (await post(owner,'approve',id=uid,link=bool(uid),cap=80,code=pending['code'])).status_code==200
        return (await me(c))['id']
    a,b,c,link,d,old=[client() for i in range(6)]
    (Path(tmp)/'ticket').write_text(hashlib.sha256(b'test-owner').hexdigest())
    with patch.object(s,'httpx',mock):
        assert (await post(owner,'owner',ticket='test-owner')).status_code==200
        uid=await pair(a)
        assert await pair(link,uid)==uid
        await pair(b);await pair(c);await pair(d)
        assert (await post(a,'guard-mode',strict=True)).status_code==403
        assert (await post(a,'resume',confirm=True)).status_code==403
        assert (await chat(a,model='sol')).status_code==403
        assert (await chat(a,model='codex/gpt-6.3-astra')).status_code==403
        for x in [a,b,c]:
            for i in range(5):
                r=await chat(x)
                assert r.status_code==200 and json.loads(r.text.splitlines()[-1])['temporary']
                assert requests[-1]=='codex/gpt-6.3-astra'
            assert (await chat(link if x==a else x)).status_code==429
        assert len(requests)==15 and (await me(link))['astra']['person']==0
        assert (await me(d))['astra']['site']==0
        assert (await chat(d)).status_code==429 and (await chat(owner)).status_code==429
        assert (await me(d))['used']==0 and (await post(a,'list')).json()==[]
        assert (await chat(d,model='glm')).status_code==200
        assert (await post(link,'logout')).status_code==200 and await pair(link,uid)==uid
        assert (await me(link))['astra']['person']==0
        print('PASS per member 5, all site 15 including owner, authenticated multi-device & re-pair, no fallback')
        old.cookies.set('home18767','test-unverified')
        s.db.execute('INSERT INTO sessions VALUES(?,?,?,?)',(s.digest('test-unverified'),uid,time.time()+500,'127.0.0.1:18767'))
        assert (await post(old,'device')).status_code==401
        assert not s.one('SELECT 1 FROM sessions WHERE k=?',s.digest('test-unverified'))
        s.db.execute("UPDATE approvals SET proof='invalid' WHERE k=?",(s.digest(link.cookies['home18767']),))
        assert (await post(link,'me')).status_code==401
        assert (await post(a,'me')).status_code==200
        print('PASS unverified and altered pairing revoked, sibling device unaffected')
        s.db.close()
        importlib.reload(s)
        s.httpx=mock
        assert (await chat(d)).status_code==429 and (await me(a))['astra']['person']==0
        with patch.object(s,'day',return_value='2099-12-31'):
            assert (await me(a))['astra']['person']==5
            assert (await chat(a)).status_code==200 and (await me(a))['astra']['site']==14
        print('PASS restart persistence, new day, signed approval survives restart')
        for strict in (False,True):
            assert (await post(owner,'guard-mode',strict=strict)).json()['guard']['strict']==strict
            release.clear();started.clear()
            t1=asyncio.create_task(chat(a,'wait-one','glm'))
            t2=asyncio.create_task(chat(b,'wait-two','deepseek'))
            await asyncio.wait_for(started.wait(),3)
            assert (await me(owner))['guard']['running']==2
            before=len(requests)
            assert (await post(c,'list')).status_code==200
            assert (await chat(c,model='sol')).status_code==403 and len(s.jobs)==2
            r=await chat(c,model='glm')
            assert r.status_code==(401 if strict else 409) and len(requests)==before
            if not strict:
                assert len(holding)==2 and not s.paused() and (await me(c))['used']==5
                release.set()
            out=await asyncio.wait_for(asyncio.gather(t1,t2),4)
            assert not s.jobs and not holding
            for resp in out:
                final=json.loads(resp.text.splitlines()[-1])
                assert final.get('revoked') if strict else final.get('done')
            if strict:
                assert s.paused() and not s.temporary_chats
                assert (await post(a,'me')).status_code==401
                assert (await post(c,'device')).status_code==401
                assert (await chat(owner,model='glm')).status_code==503
                assert not s.one('select 1 from sessions where uid>1')
                s.db.close();importlib.reload(s)
                assert (await me(owner))['guard']['paused']
                assert (await post(owner,'resume',confirm=True)).status_code==200
                assert (await post(a,'me')).status_code==401
                assert 'code' in (await post(a,'device')).json()
            print('PASS concurrency', 'strict: cut both streams, revoke sessions, pause persists, local resume' if strict else 'standard: deny third without charge, first two finish')
    for x in [owner,a,b,c,d,link,old]:await x.aclose()
    s.db.close()
if __name__=='__main__':
    with tempfile.TemporaryDirectory() as tmp:asyncio.run(verify(tmp))
