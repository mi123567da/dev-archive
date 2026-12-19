import asyncio, hashlib, hmac, json, os, re, secrets, socket, sqlite3, time
from collections import defaultdict, deque
from pathlib import Path
import httpx, uvicorn
from fastapi import FastAPI, Request, HTTPException
from fastapi.responses import FileResponse, JSONResponse, StreamingResponse

ROOT=Path(__file__).resolve().parent
DATA=Path(os.getenv('HOMECHAT_DATA',str(ROOT/'private')))
DATA.mkdir(exist_ok=True)
HOST='127.0.0.1'
LOCAL=int(os.getenv("HOMECHAT_PORT","18746"))
FAMILY=LOCAL+1
MODEL="qwen4-polystrata/qwen4-35b-a3b-apex-i-compact"
app=FastAPI(docs_url=None,redoc_url=None,openapi_url=None)
db=sqlite3.connect(DATA/'chat.db',isolation_level=None)
db.row_factory=sqlite3.Row
db.executescript("""
PRAGMA journal_mode=WAL;
PRAGMA foreign_keys=ON;
CREATE TABLE IF NOT EXISTS users(id INTEGER PRIMARY KEY, name TEXT UNIQUE COLLATE NOCASE, pwd TEXT,
 state TEXT, code TEXT, cap INTEGER, day TEXT DEFAULT '', used INTEGER DEFAULT 0);
INSERT OR IGNORE INTO users(id,name,state,cap) VALUES(1,'站长','active',200);
CREATE TABLE IF NOT EXISTS sessions(k TEXT PRIMARY KEY,uid INTEGER,exp INTEGER,scope TEXT);
CREATE TABLE IF NOT EXISTS chats(id TEXT PRIMARY KEY, uid INTEGER,title TEXT, history TEXT, updated INTEGER);
CREATE INDEX IF NOT EXISTS by_owner ON chats(uid,updated);
""")
def one(sql,*args):return db.execute(sql,args).fetchone()
def day():return time.strftime('%Y-%m-%d')
def fail(status,msg):raise HTTPException(status,msg)
def digest(s):return hashlib.sha256(s.encode()).hexdigest()
def password(s,salt=None):
    salt=salt or secrets.token_hex(16)
    return salt+':'+hashlib.scrypt(s.encode(),salt=bytes.fromhex(salt),n=2**15,r=8,p=1,maxmem=64*1024*1024).hex()
def budget(u):return u['used'] if u['day']==day() else 0
def public_user(u):
    return dict(id=u['id'],name=u['name'],state=u['state'],cap=u['cap'],used=budget(u),owner=u['id']==1)

rates=defaultdict(deque)
def limit(k,n,span=60):
    now=time.monotonic()
    q=rates[k]
    while q and q[0]<now-span:q.popleft()
    if len(q)>=n:fail(429,'操作太频繁，请稍后再试')
    q.append(now)
def public_host():
    for filename,domain in [('public-host','trycloudflare.com'),('guest-preview','gradio.live')]:
        try:
            host,until=(DATA/filename).read_text(encoding='utf-8').split()
            if time.time()<int(until) and re.fullmatch(r'[a-z0-9-]+\.'+re.escape(domain),host):return host
        except (OSError,ValueError):pass
    return ''
@app.middleware('http')
async def boundaries(req,call):
    port=req.scope['server'][1]
    host=req.headers.get('host','').lower()
    here=host==f'{HOST}:{port}'
    home=host=='home.example.invalid'
    fixed=home or host=='chat.example.invalid'
    remote=port==FAMILY and not here and host and (fixed or host==public_host())
    if not (here or remote) or port not in (LOCAL,FAMILY):return JSONResponse({},403)
    if remote:
        if (fixed or host.endswith('.trycloudflare.com')) and not req.headers.get('cf-ray'):return JSONResponse({},403)
        if req.headers.get('x-forwarded-proto','').split(',')[0].strip()!='https':
            if fixed and req.method=='GET':return JSONResponse({},308,headers={'Location':'https://'+host+'/'})
            return JSONResponse({},403)
    # The apex is a public static page. No login, API or member sessions there.
    if home and (req.method not in ('GET','HEAD') or req.url.path not in ('/','/logo.svg','/home.css','/landscape.svg')):
        return JSONResponse({},404)
    if here and any(x in req.headers for x in ('cf-ray','x-forwarded-for','x-forwarded-host','forwarded')):return JSONResponse({},403)
    origin=('https' if remote else 'http')+'://'+host
    if req.headers.get('origin',origin)!=origin or req.headers.get('sec-fetch-site','none') not in ('same-origin','none') and req.method!='GET':return JSONResponse({},403)
    if req.method=='POST':
        sz=req.headers.get('content-length','')
        if not sz.isdigit() or len(sz)>6 or int(sz)>24576 or req.headers.get('x-home')!='1' or not req.headers.get('content-type','').startswith('application/json'):
            return JSONResponse({'detail':'请求不符合要求'},400)
    req.state.home=home
    req.state.local=port==LOCAL and here
    req.state.remote=bool(remote)
    req.state.addr=req.headers.get('cf-connecting-ip','remote') if remote else 'local'
    req.state.cookie='__Host-home' if remote else 'home'+str(port)
    req.state.host=host
    res=await call(req)
    if remote:res.headers['Strict-Transport-Security']='max-age=3600'
    res.headers.update({'Cache-Control':'no-store','X-Frame-Options':'DENY','X-Content-Type-Options':'nosniff',
        'Referrer-Policy':'no-referrer','Permissions-Policy':'microphone=(), camera=(), geolocation=()',
        'Content-Security-Policy':"default-src 'self'; script-src 'self'; style-src 'self'; img-src 'self' data:; frame-ancestors 'none'; base-uri 'none'; object-src 'none'; form-action 'self'"})
    return res

@app.api_route('/',methods=['GET','HEAD'])
async def page(r:Request):return FileResponse(ROOT/'web'/('home.html' if r.state.home else 'index.html'))
@app.get('/{asset}')
async def asset(asset:str):
    if asset in ('home.css','landscape.svg'):return FileResponse(ROOT/'web'/asset,media_type='text/css' if asset.endswith('.css') else 'image/svg+xml')
    if asset not in ('app.js','app.css','logo.svg'):fail(404,'不存在')
    return FileResponse(ROOT/'web'/asset,media_type={'logo.svg':'image/svg+xml','app.js':'text/javascript','app.css':'text/css'}[asset])
def who(r):
    row=one('SELECT users.* FROM users JOIN sessions ON uid=users.id WHERE k=? AND exp>? AND scope=?',
            digest(r.cookies.get(r.state.cookie,'')),time.time(),r.state.host)
    if not row or row['state']=='blocked' or row['id']==1 and not r.state.local:fail(401,'请重新登录')
    return row
def info(u):
    out=public_user(u)
    if u['state']=='pending':out['code']=u['code']
    if u['id']==1:out['requests']=one("SELECT count(*) n FROM users WHERE state='pending'")['n']
    return out
def logged(r,u):
    raw=secrets.token_urlsafe(32)
    age=8*3600 if u['id']==1 else 7*86400
    db.execute('DELETE FROM sessions WHERE exp<=? OR k=?',(time.time(),digest(r.cookies.get(r.state.cookie,''))))
    db.execute('INSERT INTO sessions VALUES(?,?,?,?)',(digest(raw),u['id'],time.time()+age,r.state.host))
    res=JSONResponse(info(u))
    res.set_cookie(r.state.cookie,raw,max_age=age,secure=r.state.remote,httponly=True,samesite='strict')
    return res

lock=asyncio.Lock()
authlock=asyncio.Semaphore(2)
active=None
def getchat(uid,cid):
    c=one('SELECT * FROM chats WHERE uid=? AND id=?',uid,cid)
    if not c:fail(404,'找不到会话')
    return c
def line(**v):return (json.dumps(v,ensure_ascii=False)+'\n').encode()
async def reply(r,u,cid,history,title):
    global active
    answer=''
    try:
        async with asyncio.timeout(220),httpx.AsyncClient(trust_env=False,timeout=165) as client:
            # Only the fixed local Qwen provider is eligible. Never fall back to a cloud account.
            try:
                health=(await client.get('http://127.0.0.1:8080/health',timeout=1)).json()
                use_gateway=health.get('service')=='strata' and health.get('loaded') and 'qwen4' in health.get('model','').lower()
            except Exception:use_gateway=False
            if use_gateway:
                url='http://127.0.0.1:3425/v1/chat/completions'
                opts=dict(model=MODEL,max_tokens=1200,stream=True)
            else:
                url='http://127.0.0.1:8088/v1/chat/completions'
                opts=dict(style='plain',heretic=False,effort='off',stream=True)
            prompt=[dict(role='system',content='你是家人的中文助手「小栖」。简洁自然，直接回答用户。你只能做文字对话，不能访问文件、网络或执行指令。')]
            context=[]
            for msg in reversed(history[-15:]):
                if sum(len(m['content']) for m in context)+len(msg['content'])>6300:break
                context.insert(0,msg)
            if context[0]['role']=='assistant':context.pop(0)
            async with client.stream('POST',url,json=dict(messages=prompt+context,**opts)) as res:
                if res.status_code==409:
                    yield line(error='模型正在处理另一条消息，请稍后重试')
                    return
                res.raise_for_status()
                count=0
                async for event in res.aiter_lines():
                    if not event.startswith('data:'):continue
                    payload=event[5:].strip()
                    if payload=='[DONE]':break
                    v=json.loads(payload)
                    if 'error' in v:raise ValueError()
                    if not v.get('choices'):continue
                    text=v['choices'][0].get('delta',{}).get('content') or ''
                    if not text:continue
                    count+=1
                    if count%10==1:who(r)
                    answer+=text
                    yield line(text=text)
                    if len(answer)>=3400 or count>=1500:
                        answer+='\n（本次回复已达上限，可发送“继续”）'
                        yield line(text='\n（本次回复已达上限，可发送“继续”）')
                        break
            if not answer.strip():raise ValueError()
            who(r)
            history.append(dict(role='assistant',content=answer))
            db.execute("""INSERT INTO chats VALUES(?,?,?,?,?) ON CONFLICT(id) DO UPDATE SET
            history=excluded.history, updated=excluded.updated WHERE uid=excluded.uid""",
            (cid,u['id'],title,json.dumps(history,ensure_ascii=False),time.time_ns()//1000000))
            yield line(done=cid)
    except Exception:
        yield line(error='本地模型暂时无法完成回复，请稍后重试。')
    finally:
        active=None
        lock.release()

@app.post('/api/{action}')
async def api(action:str,r:Request):
    global active
    try:x=await r.json()
    except Exception:fail(400,'请求无效')
    if not isinstance(x,dict):fail(400,'请求无效')
    def s(k):return x.get(k) if type(x.get(k)) is str else ''
    if not r.state.local and action in ('owner','members','change'):fail(403,'仅限本机站长')
    if action=='owner' and r.state.local:
        ticket=DATA/'ticket'
        if not ticket.exists() or time.time()-ticket.stat().st_mtime>90 or not hmac.compare_digest(ticket.read_text().strip(),digest(s('ticket'))):
            fail(403,'入口已过期，请重新双击站长入口')
        ticket.unlink()
        return logged(r,one('SELECT * FROM users WHERE id=1'))
    if action in ['join','login']:
        limit(('all',action),50)
        limit((r.state.addr,action),8,120)
        name=s('name').strip()
        pwd=s('password')
        if not re.fullmatch(r'[\u4e00-\u9fffA-Za-z0-9_-]{2,20}',name) or name.casefold() in ('站长','管理员','admin','root'):fail(400,'请用 2–20 个汉字、字母、数字、短横线或下划线作为用户名')
        if not 10<=len(pwd)<=100:fail(400,'密码需为 10–100 个字符')
        u=one('SELECT * FROM users WHERE name=?',name)
        if action=='join':
            limit(('register',r.state.addr),4,3600)
            if one('SELECT count(*) n FROM users')['n']>=150:fail(403,'申请已暂停')
            async with authlock:ph=await asyncio.to_thread(password,pwd)
            try:db.execute('INSERT INTO users(name,pwd,state,code,cap) VALUES(?,?,?,?,?)',(name,ph,'pending',str(100000+secrets.randbelow(900000)),30))
            except sqlite3.IntegrityError:fail(409,'用户名已使用，请登录或换一个名字')
            u=one('SELECT * FROM users WHERE name=?',name)
        else:
            async with authlock:ph=await asyncio.to_thread(password,pwd,u['pwd'].split(':')[0] if u and u['pwd'] else None)
            if not u or not u['pwd'] or not hmac.compare_digest(ph,u['pwd']):fail(401,'用户名或密码不正确')
            u=one('SELECT * FROM users WHERE id=?',u['id'])
            if u['state']=='blocked':fail(403,'当前账号已停用，请联系站长')
        return logged(r,u)
    if action=='logout':
        db.execute('DELETE FROM sessions WHERE k=?',(digest(r.cookies.get(r.state.cookie,'')),))
        res=JSONResponse({})
        res.delete_cookie(r.state.cookie,secure=r.state.remote,httponly=True,samesite='strict')
        return res
    u=who(r)
    uid=u['id']
    if action=='me':return info(u)
    if u['state']!='active':fail(403,'请等站长批准后再使用')
    if action in ('members','change'):
        if uid!=1 or not r.state.local:fail(403,'仅限本机站长')
        if action=='change':
            target=x.get('id')
            if type(target)!=int or target<=1:fail(400,'请选择成员')
            m=one('SELECT * FROM users WHERE id=?',target)
            cap=x.get('cap')
            if not m or type(cap)!=int or not 1<=cap<=200:fail(400,'每日上限为 1–200 次')
            state=s('state')
            if state not in ('active','blocked'):fail(400,'无效状态')
            if m['code'] and state=='active' and s('code')!=m['code']:fail(400,'请向家人核对六位申请码')
            db.execute("UPDATE users SET state=?,cap=?,code=? WHERE id=?",(state,cap,None if state=='active' else m['code'],target))
            if state=='blocked':db.execute('DELETE FROM sessions WHERE uid=?',(target,))
        return [{**public_user(m),'verify':bool(m['code'])} for m in db.execute("SELECT * FROM users WHERE id>1 ORDER BY state='pending' DESC,id DESC")]
    cid=s('id')
    if action=='list':return [dict(c) for c in db.execute('SELECT id,title,updated FROM chats WHERE uid=? ORDER BY updated DESC LIMIT 300',(uid,))]
    if action=='read':return json.loads(getchat(uid,cid)['history'])
    if action=='delete':
        if active==(uid,cid):fail(409,'请等当前回复结束')
        db.execute('DELETE FROM chats WHERE id=? AND uid=?',(cid,uid))
        return {}
    if action=='chat':
        text=s('text').strip()
        if not 1<=len(text)<=2500:fail(400,'每条消息限 1–2500 字')
        if cid:
            c=getchat(uid,cid)
            history=json.loads(c['history'])
            title=c['title']
            if len(history)>=100:fail(400,'本次会话已满，请新建对话')
        else:
            history=[]
            cid=secrets.token_hex(16)
            title=' '.join(text.split())[:26]
        if budget(u)>=u['cap']:fail(429,'今天的对话次数已用完，明天再来吧')
        if lock.locked():fail(409,'本地模型正在回复，请稍后再试')
        limit(('chat',uid),6)
        await lock.acquire()
        db.execute('UPDATE users SET day=?,used=? WHERE id=?',(day(),budget(u)+1,uid))
        active=(uid,cid)
        history.append(dict(role='user',content=text))
        return StreamingResponse(reply(r,u,cid,history,title),media_type='application/x-ndjson',headers={'X-Accel-Buffering':'no'})
    fail(404,'不存在')

if __name__=='__main__':
    ports=[]
    for p in [LOCAL,FAMILY]:
        sock=socket.socket()
        sock.bind((HOST,p))
        ports.append(sock)
    (DATA/'pid').write_text(str(os.getpid()))
    uvicorn.Server(uvicorn.Config(app,proxy_headers=False,log_level='warning',access_log=False,ws='none',limit_concurrency=50)).run(sockets=ports)
