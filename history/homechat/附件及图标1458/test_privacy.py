"""Isolated ASGI test with a recording fake in place of Magpie."""
import asyncio, json, os, tempfile, sys, time, httpx
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import patch

async def verify(root):
    os.environ['HOMECHAT_DATA']=root
    sys.path.insert(0,str(Path(os.getenv('TEST_APP','server.py')).resolve().parent))
    import server as s
    calls=[]
    def mock(request):
        assert request.url==httpx.URL('http://127.0.0.1:3425/v1/chat/completions')
        opt=json.loads(request.content)
        assert set(opt)=={'messages','model','max_tokens','stream','store'} and opt['store'] is False
        calls.append(opt)
        return httpx.Response(200,text='data: {"choices":[{"delta":{"content":"test-output"}}]}\n\ndata: [DONE]\n')
    client=httpx.AsyncClient
    fake=SimpleNamespace(AsyncClient=lambda **opts:client(transport=httpx.MockTransport(mock),**opts))
    async def post(action,cookie='one',**body):
        headers={'X-Home':'1','X-Home-Model':'magpie','Cookie':'home18746='+cookie}
        async with client(transport=httpx.ASGITransport(app=s.app),base_url='http://127.0.0.1:18746') as c:
            return await c.post('/api/'+action,json=body,headers=headers)
    for login in ['one','two']:
        s.db.execute('INSERT INTO sessions VALUES(?,?,?,?)',(s.digest(login),1,time.time()+500,'127.0.0.1:18746'))
    def done(res):
        assert res.status_code==200
        return json.loads(res.text.splitlines()[-1])
    with patch.object(s,'httpx',fake):
        msg=done(await post('chat',model='astra',text='test-private',temporary=False))
        assert msg['temporary'] and calls[-1]['model']=='codex/gpt-6.3-astra'
        cid=msg['done']
        assert (await post('read',id=cid)).status_code==404
        assert (await post('chat','two',model='astra',id=cid,text='retry')).status_code==404
        assert (await post('chat',model='sol',id=cid,text='retry')).status_code==409
        assert (await post('chat',model='glm',id=cid,text='retry')).status_code==404
        assert len(calls)==1
        assert done(await post('chat',model='astra',id=cid,text='again'))['done']==cid
        assert [m['content'] for m in calls[-1]['messages'][1:]]==['test-private','test-output','again']
        assert (await post('list')).json()==[]
        assert 'test-private' not in '\n'.join(s.db.iterdump())
        assert 'test-output' not in '\n'.join(s.db.iterdump())
        assert (await post('forget',id=cid)).status_code==200 and not s.temporary_chats
        first=done(await post('chat',model='sol',text='second'))['done']
        assert calls[-1]['model']=='codex/gpt-6.2-sol' and len(calls[-1]['messages'])==2
        assert 899<s.temporary_chats[first]['timer'].when()-asyncio.get_running_loop().time()<=900
        assert (await post('logout')).status_code==200 and not s.temporary_chats
        for route in ('glm','minimax'):
            assert not done(await post('chat','two',model=route,text='ordinary'))['temporary']
            assert calls[-1]['model']==s.MEMBER_MODELS[route][1] and len(calls[-1]['messages'])==2
        assert len((await post('list','two')).json())==2
    s.db.close()
    print('PASS isolated fake upstream: personal forced temporary, scoped login, fixed model, no SQLite transcript, expiry timer, logout, ordinary history')
if __name__=='__main__':
    with tempfile.TemporaryDirectory() as root:asyncio.run(verify(root))
