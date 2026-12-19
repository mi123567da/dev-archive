import base64, io, gzip
from datetime import datetime, timezone, timedelta
from contextlib import aclosing
from PIL import Image
import asyncio, hashlib, hmac, json, os, re, secrets, socket, sqlite3, time
from collections import defaultdict, deque
from pathlib import Path
import httpx, uvicorn
from fastapi import FastAPI, Request, HTTPException
from fastapi.responses import FileResponse, JSONResponse, StreamingResponse, Response

ROOT=Path(__file__).resolve().parent
DATA=Path(os.getenv('HOMECHAT_DATA',str(ROOT/'private')))
DATA.mkdir(exist_ok=True)
HOST='127.0.0.1'
LOCAL=int(os.getenv("HOMECHAT_PORT","18746"))
FAMILY=LOCAL+1
MEMBER_MODELS={
    'deepseek':('DeepSeek V4.1 Flash','workbuddy/deepseek-v4.1-flash'),
    'glm':('GLM 5.3 Flash','workbuddy/glm-5.3-flash'),
    'minimax':('MiniMax M3.1 Flash','workbuddy/minimax-m3.1-flash'),
}
PERSONAL_MODELS={
    'astra':('GPT-6.3 Astra','codex/gpt-6.3-astra'),
    'sol':('GPT-6.2 Sol','codex/gpt-6.2-sol'),
}
def models(uid):
    return {**MEMBER_MODELS,**PERSONAL_MODELS} if uid==1 else {**MEMBER_MODELS,'astra':PERSONAL_MODELS['astra']}

import billing
MAX_JOBS=2
secret_file=DATA/'pairing.key'
if not secret_file.exists():
    with secret_file.open('xb') as f:f.write(secrets.token_bytes(32))
SIGNING_SECRET=secret_file.read_bytes()
if len(SIGNING_SECRET)!=32:raise RuntimeError('Invalid pairing key')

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
CREATE TABLE IF NOT EXISTS approvals(k TEXT PRIMARY KEY REFERENCES sessions(k) ON DELETE CASCADE,
    approved INTEGER NOT NULL,proof TEXT NOT NULL);
CREATE TABLE IF NOT EXISTS daily_astra(day TEXT NOT NULL,uid INTEGER NOT NULL,used INTEGER NOT NULL,PRIMARY KEY(day,uid));
CREATE TABLE IF NOT EXISTS guard(id INTEGER PRIMARY KEY CHECK(id=1),paused INTEGER NOT NULL DEFAULT 0,strict INTEGER NOT NULL DEFAULT 0,at INTEGER,reason TEXT);
INSERT OR IGNORE INTO guard(id) VALUES(1);
CREATE TABLE IF NOT EXISTS chats(id TEXT PRIMARY KEY, uid INTEGER,title TEXT, history TEXT, updated INTEGER);
CREATE TABLE IF NOT EXISTS pairings(k TEXT PRIMARY KEY,scope TEXT NOT NULL,pin TEXT UNIQUE,nick TEXT,exp INTEGER);
CREATE TABLE IF NOT EXISTS nicknames(uid INTEGER PRIMARY KEY REFERENCES users(id),nick TEXT NOT NULL);
CREATE TABLE IF NOT EXISTS owner_notes(uid INTEGER PRIMARY KEY REFERENCES users(id),note TEXT NOT NULL);
CREATE TABLE IF NOT EXISTS chat_models(cid TEXT PRIMARY KEY REFERENCES chats(id) ON DELETE CASCADE,model TEXT NOT NULL);
INSERT OR IGNORE INTO chat_models SELECT id,'deepseek' FROM chats;
CREATE INDEX IF NOT EXISTS by_owner ON chats(uid,updated);
""")
def one(sql,*args):return db.execute(sql,args).fetchone()
def day():return datetime.now(timezone(timedelta(hours=8))).date().isoformat()
def fail(status,msg):raise HTTPException(status,msg)
def digest(s):return hashlib.sha256(s.encode()).hexdigest()
billing.install(db)
db.execute("""CREATE TABLE IF NOT EXISTS workspace_files(uid INTEGER NOT NULL REFERENCES users(id),name TEXT NOT NULL,
 version INTEGER NOT NULL,body TEXT NOT NULL,updated INTEGER NOT NULL,PRIMARY KEY(uid,name))""")
def workspace(uid,action,x):
    if action=='files':
        return [dict(row) for row in db.execute('SELECT name,version,length(body) size,updated FROM workspace_files WHERE uid=? ORDER BY updated DESC',(uid,))]
    name=x.get('name')
    if not isinstance(name,str) or not re.fullmatch(r'[\w-][\w .-]{0,79}',name) or name.endswith(('.', ' ')):fail(400,'请使用简单文件名，最多 80 字')
    old=one('SELECT version,body FROM workspace_files WHERE uid=? AND name=?',uid,name)
    if action=='open-file':
        if not old:fail(404,'文件不存在')
        return dict(old)
    if type(x.get('version'))!=int or x['version']!=(old['version'] if old else 0):fail(409,'文件版本已变化，请重新打开后再保存')
    if action=='delete-file':
        db.execute('DELETE FROM workspace_files WHERE uid=? AND name=?',(uid,name))
        return {}
    body=x.get('body')
    if not isinstance(body,str) or len(body)>60000 or '\x00' in body:fail(400,'每个文件最多 6 万字')
    if not old and one('SELECT COUNT(*) n FROM workspace_files WHERE uid=?',uid)['n']>=50:fail(409,'每位会员最多保存 50 个文件')
    db.execute('INSERT OR REPLACE INTO workspace_files VALUES(?,?,?,?,?)',(uid,name,x['version']+1,body,int(time.time())))
    return dict(version=x['version']+1)

def public_user(u):
    nick=one('SELECT nick FROM nicknames WHERE uid=?',u['id'])
    return dict(id=u['id'],name=nick['nick'] if nick else u['name'],state=u['state'],wallet=billing.wallet(db,u['id']),owner=u['id']==1)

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
    if home and (req.method not in ('GET','HEAD') or req.url.path not in ('/','/logo.svg','/mark.png','/mark.webp','/home.css','/landscape.svg')):
        return JSONResponse({},404)
    if here and any(x in req.headers for x in ('cf-ray','x-forwarded-for','x-forwarded-host','forwarded')):return JSONResponse({},403)
    origin=('https' if remote else 'http')+'://'+host
    if req.headers.get('origin',origin)!=origin or req.headers.get('sec-fetch-site','none') not in ('same-origin','none') and req.method!='GET':return JSONResponse({},403)
    req.state.home=home
    req.state.local=port==LOCAL and here
    req.state.remote=bool(remote)
    req.state.addr=req.headers.get('cf-connecting-ip','remote') if remote else 'local'
    req.state.cookie='__Host-home' if remote else 'home'+str(port)
    req.state.host=host
    if req.method=='POST':
        sz=req.headers.get('content-length','')
        ceiling=24576
        if req.url.path in ('/api/chat','/api/save-file') and sz.isdigit() and len(sz)<=8 and int(sz)>ceiling:
            try:who(req)
            except HTTPException:return JSONResponse({'detail':'请先登录'},401)
            ceiling=9*1024*1024 if req.url.path=='/api/chat' else 400000
        if not sz.isascii() or not sz.isdigit() or len(sz)>8 or int(sz)>ceiling or req.headers.get('x-home')!='1' or not req.headers.get('content-type','').startswith('application/json'):
            return JSONResponse({'detail':'请求不符合要求'},400)
    res=await call(req)
    if remote:res.headers['Strict-Transport-Security']='max-age=3600'
    res.headers.update({'Cache-Control':'no-store','X-Frame-Options':'DENY','X-Content-Type-Options':'nosniff',
        'Referrer-Policy':'no-referrer','Permissions-Policy':'microphone=(), camera=(), geolocation=()',
        'Content-Security-Policy':"default-src 'self'; script-src 'self'; style-src 'self'; img-src 'self' data:; frame-ancestors 'none'; base-uri 'none'; object-src 'none'; form-action 'self'"})
    if req.method=='GET' and req.url.path in ('/mark.webp','/theme.css','/client.js') and res.status_code==200:
        res.headers['Cache-Control']='private, max-age=86400'
    if req.url.path=='/' and not home and req.method in ('GET','HEAD') and res.status_code==200:
        csp=res.headers['Content-Security-Policy']
        for role,hashval in SHELL_HASH.items():
            csp=csp.replace(role+"-src 'self'",role+"-src 'self' 'sha256-"+hashval+"'")
        res.headers['Content-Security-Policy']=csp
        res.headers['Cache-Control']='private, max-age=60, must-revalidate, no-transform'
        res.headers['Vary']='Accept-Encoding'
    return res

# Only the public, data-free UI shell is inlined. API replies are never cached.
SHELL=(ROOT/'web/shell.html').read_bytes().replace(b'\r\n',b'\n')
SHELL_GZ=gzip.compress(SHELL,compresslevel=9,mtime=0)
SHELL_HASH={}
for role in ('style','script'):
    data=SHELL.split(f'<{role}>'.encode(),1)[1].split(f'</{role}>'.encode(),1)[0]
    SHELL_HASH[role]=base64.b64encode(hashlib.sha256(data).digest()).decode()

@app.api_route('/',methods=['GET','HEAD'])
async def page(r:Request):
    if r.state.home:return FileResponse(ROOT/'web/home.html')
    if 'gzip' in r.headers.get('accept-encoding',''):
        return Response(SHELL_GZ,media_type='text/html',headers={'Content-Encoding':'gzip'})
    return Response(SHELL,media_type='text/html')
@app.get('/{asset}')
async def asset(asset:str):
    bundles={'theme.css':'text/css','client.js':'text/javascript','mark.webp':'image/webp'}
    if asset in bundles:return FileResponse(ROOT/'web'/asset,media_type=bundles[asset])
    if asset in ('mark.png','ideas.png','glyphs.png','attachments.js','polish.css'):
        return FileResponse(ROOT/'web'/asset,media_type='image/png' if asset.endswith('.png') else 'text/css' if asset.endswith('.css') else 'text/javascript')
    if asset in ('home.css','landscape.svg'):return FileResponse(ROOT/'web'/asset,media_type='text/css' if asset.endswith('.css') else 'image/svg+xml')
    if asset not in ('app.js','app.css','logo.svg'):fail(404,'不存在')
    return FileResponse(ROOT/'web'/asset,media_type={'logo.svg':'image/svg+xml','app.js':'text/javascript','app.css':'text/css'}[asset])
@app.get('/vendor/{asset}')
async def vendor(asset:str):
    if asset not in ('pdf.min.mjs','pdf.worker.min.mjs','index.js','fflate-LICENSE.txt','pdfjs-LICENSE.txt'):fail(404,'不存在')
    return FileResponse(ROOT/'web/vendor'/asset,media_type='text/plain' if asset.endswith('txt') else 'text/javascript')
@app.get('/vendor/cmaps/{asset}')
async def cmap(asset:str):
    if not re.fullmatch(r'[a-zA-Z0-9_-]+\.bcmap',asset) or not (ROOT/'web/vendor/cmaps'/asset).is_file():fail(404,'不存在')
    return FileResponse(ROOT/'web/vendor/cmaps'/asset,media_type='application/octet-stream')
def proof(key,uid,scope,at):
    body=json.dumps(['manual',key,uid,scope,at],separators=(',',':')).encode()
    return hmac.digest(SIGNING_SECRET,body,'sha256').hex()

def enforce_approval(key,uid,scope):
    a=one('SELECT * FROM approvals WHERE k=?',key)
    if a and hmac.compare_digest(str(a['proof']).encode(),proof(key,uid,scope,a['approved']).encode()):return
    db.execute('DELETE FROM sessions WHERE k=?',(key,))
    clear_temporary(key=key)
    cancel_jobs(key=key)
    fail(401,'此设备没有有效的站长配对记录，已退出。请重新配对并关联原会员。')

def paused():return bool(one('SELECT paused FROM guard WHERE id=1')['paused'])
def who(r):
    row=one('SELECT users.* FROM users JOIN sessions ON uid=users.id WHERE k=? AND exp>? AND scope=?',
            digest(r.cookies.get(r.state.cookie,'')),time.time(),r.state.host)
    if not row or row['state']=='blocked' or row['id']==1 and not r.state.local:fail(401,'请重新登录')
    if row['id']!=1:
        if paused():fail(401,'全站聊天已暂停，请联系站长')
        enforce_approval(digest(r.cookies.get(r.state.cookie,'')),row['id'],r.state.host)
    return row
def info(u):
    out=public_user(u)
    if out['wallet']['pending']:
        for b in db.execute('SELECT id FROM bills WHERE uid=? AND amount IS NULL',(u['id'],)):
            if not any(j['uid']==u['id'] for j in jobs.values()):billing.schedule(db,b['id'])
    if u['id']==1:
        out['guard']=dict(one('SELECT paused,at,reason,strict FROM guard WHERE id=1'))
        out['guard']['running']=len(jobs)
    out['models']=[dict(id=k,name=v[0],temporaryOnly=k in PERSONAL_MODELS) for k,v in models(u['id']).items()]
    if u['state']=='pending':fail(401,'请重新配对')
    if u['id']==1:out['requests']=one("SELECT count(*) n FROM pairings WHERE exp>?",time.time())['n']
    return out
def check_nick(name):
    name=name.strip()
    if not 1<=len(name)<=20 or not name.isprintable() or name.casefold() in ('站长','管理员','admin','root'):
        fail(400,'昵称需为 1–20 个可见字符，不能使用管理员名称')
    return name
def pending(pair):
    return dict(state='pending',name=pair['nick'],code=pair['pin'],left=max(0,int(pair['exp']-time.time())))
def logged(r,u):
    raw=secrets.token_urlsafe(32)
    age=8*3600 if u['id']==1 else 180*86400
    db.execute('DELETE FROM sessions WHERE exp<=? OR k=?',(time.time(),digest(r.cookies.get(r.state.cookie,''))))
    db.execute('INSERT INTO sessions VALUES(?,?,?,?)',(digest(raw),u['id'],time.time()+age,r.state.host))
    res=JSONResponse(info(u))
    res.set_cookie(r.state.cookie,raw,max_age=age,secure=r.state.remote,httponly=True,samesite='strict')
    return res

# One event loop owns the admission table. No await between checking and reserving.
jobs={}
def cancel_jobs(**match):
    for job in list(jobs.values()):
        if all(job[k]==v for k,v in match.items()):
            job['cancelled']=True
            if job['task'] is not None:job['task'].cancel()

def trip():
    db.execute('BEGIN IMMEDIATE')
    try:
        db.execute("UPDATE guard SET paused=1,at=?,reason='全站第 3 个并发任务' WHERE id=1",(int(time.time()),))
        db.execute('DELETE FROM sessions WHERE uid>1')
        db.execute('DELETE FROM pairings')
        db.execute('COMMIT')
    except BaseException:
        db.execute('ROLLBACK')
        raise
    clear_temporary()
    cancel_jobs()

def admit(uid,key,cid,model):
    date=day()
    if paused():fail(503,'聊天已暂停，请在成员管理中恢复')
    w=billing.wallet(db,uid)
    if w['pending']:fail(409,'上次请求正在与 Magpie 对账，请稍后再试')
    if not w['balance']:fail(429,'账号积分已用完')
    if (uid,cid) in jobs:fail(409,'该对话正在回复，请勿重复提交')
    if len(jobs)>=MAX_JOBS:
        if not one('SELECT strict FROM guard WHERE id=1')['strict']:
            fail(409,'全站已有两个任务运行，请稍后再试。本次不扣次数。')
        trip()
        fail(503 if uid==1 else 401,'已触发全站并发保护，会员已退出，请联系站长')
    marker='xiaoqi-'+secrets.token_hex(12)
    bill=db.execute('INSERT INTO bills(uid,model,ts,marker) VALUES(?,?,?,?)',(uid,models(uid)[model][1],time.time(),marker)).lastrowid
    job=dict(uid=uid,key=key,cid=cid,cancelled=False,task=None,bill=bill,marker=marker,sent=False)
    jobs[uid,cid]=job
    return job

class ChatStream(StreamingResponse):
    def __init__(self,job,source):
        self.job=job
        super().__init__(source,media_type='application/x-ndjson',headers={'X-Accel-Buffering':'no'})
    async def stream_response(self,send):
        job=self.job
        await send({'type':'http.response.start','status':self.status_code,'headers':self.raw_headers})
        try:
            job['task']=asyncio.current_task()
            async with aclosing(self.body_iterator):
                if not job['cancelled']:
                    async for chunk in self.body_iterator:
                        if job['cancelled']:break
                        await send({'type':'http.response.body','body':chunk,'more_body':True})
        except asyncio.CancelledError:
            if not job['cancelled']:raise
        finally:
            job['task']=None
        msg=line(error='任务已中断，请重新确认授权',revoked=job['uid']!=1) if job['cancelled'] else b''
        await send({'type':'http.response.body','body':msg,'more_body':False})
    async def __call__(self,scope,receive,send):
        try:await super().__call__(scope,receive,send)
        finally:
            jobs.pop((self.job['uid'],self.job['cid']),None)
            if self.job['sent']:billing.schedule(db,self.job['bill'])
            else:db.execute('DELETE FROM bills WHERE id=? AND amount IS NULL',(self.job['bill'],))

def getchat(uid,cid):
    c=one('SELECT chats.*,model FROM chats JOIN chat_models ON cid=id WHERE uid=? AND id=?',uid,cid)
    if not c:fail(404,'找不到会话')
    return c
def line(**v):return (json.dumps(v,ensure_ascii=False)+'\n').encode()
# Temporary context is tied to a single login, never shared with linked devices.
temporary_chats={}
def forget(cid):
    old=temporary_chats.pop(cid,None)
    if old:old['timer'].cancel()
def clear_temporary(**match):
    for cid,c in list(temporary_chats.items()):
        if all(c[k]==v for k,v in match.items()):forget(cid)
def remember(cid,uid,key,model,history):
    forget(cid)
    if len(temporary_chats)>=128:forget(next(iter(temporary_chats)))
    if any(isinstance(m['content'],list) for m in history):
        rich=[k for k,c in temporary_chats.items() if any(isinstance(m['content'],list) for m in c['history'])]
        if len(rich)>=12:forget(rich[0])
    timer=asyncio.get_running_loop().call_later(900,forget,cid)
    temporary_chats[cid]=dict(uid=uid,key=key,model=model,history=history[-16:],timer=timer)
def attachment_content(text,files):
    parts=[dict(type='text',text=text or '请概述附件的主要内容。')]
    chars=0
    for i,f in enumerate(files,1):
        if not isinstance(f,dict) or not isinstance(f.get('data'),str):fail(400,'附件格式不正确')
        value=f['data']
        if f.get('kind')=='text':
            chars+=len(value)
            if not value.strip() or chars>60000:fail(400,'附件需有可读文字，合计最多 6 万字')
            parts.append(dict(type='text',text=f'\n[附件 {i}，以下为文档内容]\n'+value+'\n[文档结束]\n'))
        elif f.get('kind')=='image':
            if not 0<len(value)<=2097152:fail(400,'压缩后每张图片最多 1.5 MB')
            try:
                raw=base64.b64decode(value,validate=True)
                with Image.open(io.BytesIO(raw),formats=['JPEG']) as im:
                    if max(im.size)>2048 or im.format!='JPEG':raise ValueError()
                    im.verify()
            except Exception:fail(400,'请重新选择图片')
            parts.append(dict(type='image_url',image_url=dict(url='data:image/jpeg;base64,'+value)))
        else:fail(400,'不支持该附件类型')
    if all(p['type']=='text' for p in parts):return [dict(type='text',text='\n'.join(p['text'] for p in parts))]
    return parts

async def reply(r,u,cid,history,title,model,temporary,key):
    answer=''
    try:
        who(r)
        async with asyncio.timeout(220),httpx.AsyncClient(trust_env=False,timeout=165) as client:
            # Never forward client-supplied endpoints, tools, identity or provider session IDs.
            url='http://127.0.0.1:3425/v1/chat/completions'
            opts=dict(model=models(u["id"])[model][1],max_tokens=1200,stream=True,store=False)
            prompt=[dict(role='system',content='你是家人的中文助手「小栖」。简洁自然，直接回答用户。你只能做文字对话，不能访问文件、网络或执行指令。')]
            context=[]
            chars=0
            for msg in reversed(history[-15:]):
                content=msg['content']
                chars+=len(content) if isinstance(content,str) else 0
                if chars>12000:break
                context.insert(0,msg)
            if context[0]['role']=='assistant':context.pop(0)
            context=[dict(role=m['role'],content=m['content'][0]['text']) if isinstance(m['content'],list) and len(m['content'])==1 else m for m in context]
            job=jobs[u['id'],cid]
            job['sent']=True
            async with client.stream('POST',url,headers={'User-Agent':job['marker']+'/1.0'},json=dict(messages=prompt+context,**opts)) as res:
                if res.status_code in (400,401,403,404,409,413,422,429):job['sent']=False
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
                    if v.get('id') and not job.get('seen'):
                        db.execute('UPDATE bills SET resp=? WHERE id=?',(billing.hashed(v['id']),job['bill']))
                        job['seen']=True
                    if 'error' in v:raise ValueError()
                    if not v.get('choices'):continue
                    text=v['choices'][0].get('delta',{}).get('content') or ''
                    if not text:continue
                    count+=1
                    who(r)
                    answer+=text
                    yield line(text=text)
                    if len(answer)>=3400 or count>=1500:
                        answer+='\n（本次回复已达上限，可发送“继续”）'
                        yield line(text='\n（本次回复已达上限，可发送“继续”）')
                        break
            if not answer.strip():raise ValueError()
            who(r)
            history.append(dict(role='assistant',content=answer))
            if temporary:
                remember(cid,u['id'],key,model,history)
            else:
                db.execute('BEGIN IMMEDIATE')
                try:
                    db.execute("""INSERT INTO chats VALUES(?,?,?,?,?) ON CONFLICT(id) DO UPDATE SET
                        history=excluded.history, updated=excluded.updated WHERE uid=excluded.uid""",
                        (cid,u['id'],title,json.dumps(history,ensure_ascii=False),time.time_ns()//1000000))
                    db.execute('INSERT OR IGNORE INTO chat_models VALUES(?,?)',(cid,model))
                    db.execute('COMMIT')
                except BaseException:
                    db.execute('ROLLBACK')
                    raise
            await asyncio.wait({billing.schedule(db,job['bill'])},timeout=2.5)
            yield line(done=cid,temporary=temporary)
    except Exception as exc:
        with (DATA/'model-status.log').open('a',encoding='utf-8') as log:
            print(time.strftime('%Y-%m-%d %H:%M:%S'),type(exc).__name__,getattr(getattr(exc,'response',None),'status_code',0),file=log)
        yield line(error='Magpie 暂时未能返回回复，请稍后重试。')

@app.post('/api/{action}')
async def api(action:str,r:Request):
    try:x=await r.json()
    except Exception:fail(400,'请求无效')
    if not isinstance(x,dict):fail(400,'请求无效')
    def s(k):return x.get(k) if type(x.get(k)) is str else ''
    if action=='chat' and r.headers.get('x-home-model')!='magpie':
        fail(409,'模型已改为 Magpie 云端，请刷新后再发送。')
    if not r.state.local and action in ('owner','members','change','approve','member-detail','resume','guard-mode'):fail(403,'仅限本机站长')
    if action=='owner' and r.state.local:
        ticket=DATA/'ticket'
        if not ticket.exists() or time.time()-ticket.stat().st_mtime>90 or not hmac.compare_digest(ticket.read_text().strip(),digest(s('ticket'))):
            fail(403,'入口已过期，请重新双击站长入口')
        ticket.unlink()
        return logged(r,one('SELECT * FROM users WHERE id=1'))
    if action in ('join','login'):fail(410,'已改用设备配对，请刷新页面')
    key=digest(r.cookies.get(r.state.cookie,''))
    if not r.state.local and action!='logout' and paused():fail(401,'全站聊天已暂停，请联系站长')
    if action in ('device','status','rename'):
        if r.state.local:fail(401,'请双击电脑上的「站长入口」')
        now=int(time.time())
        member=one("SELECT users.* FROM users JOIN sessions ON uid=users.id WHERE k=? AND scope=? AND exp>? AND state='active' AND uid>1",key,r.state.host,now)
        if member:
            enforce_approval(key,member['id'],r.state.host)
            if action=='rename':
                nick=check_nick(s('name'))
                db.execute('INSERT OR REPLACE INTO nicknames VALUES(?,?)',(member['id'],nick))
            if action=='device':
                # A browser that returns with a valid old session keeps the same member identity.
                db.execute("UPDATE sessions SET exp=? WHERE k=?",(now+180*86400,key))
                res=JSONResponse(info(member))
                res.set_cookie(r.state.cookie,r.cookies[r.state.cookie],max_age=180*86400,secure=r.state.remote,httponly=True,samesite='strict')
                return res
            return info(member)
        pair=one('SELECT * FROM pairings WHERE k=? AND scope=? AND exp>?',key,r.state.host,now)
        if pair:
            if action=='rename':
                nick=check_nick(s('name'))
                db.execute('UPDATE pairings SET nick=? WHERE k=?',(nick,key))
                pair=one('SELECT * FROM pairings WHERE k=?',key)
            return pending(pair)
        if action!='device':fail(401,'配对码过期或授权已撤销，请重新配对')
        limit(('device',r.state.addr),12,600)
        limit('devices',60)
        db.execute('DELETE FROM pairings WHERE exp<=?',(now,))
        if one('SELECT count(*) n FROM pairings')['n']>=300:fail(429,'等待配对的设备较多，请稍后再试')
        token=secrets.token_urlsafe(32)
        pin=str(10000000+secrets.randbelow(90000000))
        while one('SELECT 1 FROM pairings WHERE pin=?',pin):pin=str(10000000+secrets.randbelow(90000000))
        db.execute('INSERT INTO pairings VALUES(?,?,?,?,?)',(digest(token),r.state.host,pin,'新朋友'+str(secrets.randbelow(9000)+1000),now+600))
        res=JSONResponse(pending(one('SELECT * FROM pairings WHERE k=?',digest(token))))
        res.set_cookie(r.state.cookie,token,max_age=180*86400,secure=r.state.remote,httponly=True,samesite='strict')
        return res
    if action=='logout':
        cancel_jobs(key=key)
        clear_temporary(key=key)
        db.execute('DELETE FROM pairings WHERE k=?',(key,))
        db.execute('DELETE FROM sessions WHERE k=?',(digest(r.cookies.get(r.state.cookie,'')),))
        res=JSONResponse({})
        res.delete_cookie(r.state.cookie,secure=r.state.remote,httponly=True,samesite='strict')
        return res
    u=who(r)
    uid=u['id']
    if action=='me':return info(u)
    if action in ('files','open-file','save-file','delete-file'):return workspace(uid,action,x)
    if action=='ledger':
        return [dict(model=b['model'].split('/')[-1],at=int(b['ts']),cost=None if b['amount'] is None else b['amount']/10000)
            for b in db.execute('SELECT model,ts,amount FROM bills WHERE uid=? ORDER BY id DESC LIMIT 20',(uid,))]
    if action=='guard-mode':
        if uid!=1 or not r.state.local:fail(403,'仅限本机站长')
        if type(x.get('strict')) is not bool:fail(400,'请选择保护模式')
        db.execute('UPDATE guard SET strict=? WHERE id=1',(int(x['strict']),))
        return info(u)
    if action=='resume':
        if uid!=1 or not r.state.local:fail(403,'仅限本机站长')
        if jobs:fail(409,'正在关闭任务，请稍后再试')
        if x.get('confirm') is not True:fail(400,'请确认恢复')
        db.execute('UPDATE guard SET paused=0 WHERE id=1')
        return info(u)
    if u['state']!='active':fail(403,'请等站长批准后再使用')
    if action in ('members','approve','change','member-detail'):
        if uid!=1 or not r.state.local:fail(403,'仅限本机站长')
        target=x.get('id')
        if action=='member-detail':
            if type(target)!=int or target<=1:fail(400,'请选择会员')
            m=one("SELECT * FROM users WHERE id=? AND state!='pending'",target)
            if not m:fail(404,'会员不存在')
            return dict(id=target,name=public_user(m)['name'])
        cap=30
        note=s('note').strip()
        if len(note)>120:fail(400,'备注请控制在 120 字以内')
        if action=='approve':
            if paused():fail(409,'请先恢复聊天')
            limit('confirm',15)
            pin=s('code').replace(' ','').replace('-','')
            if not re.fullmatch('[0-9]{8}',pin):fail(400,'请输入设备上的 8 位配对码')
            db.execute('BEGIN IMMEDIATE')
            try:
                pair=one('SELECT * FROM pairings WHERE pin=? AND exp>?',pin,time.time())
                if not pair:fail(400,'配对码不正确、已用过或已过期')
                if target==0 and type(target)==int:
                    target=db.execute("INSERT INTO users(name,state,cap) VALUES(?,'active',?)",('member-'+secrets.token_hex(12),cap)).lastrowid
                    db.execute('INSERT INTO nicknames VALUES(?,?)',(target,pair['nick']))
                    db.execute('INSERT INTO owner_notes VALUES(?,?)',(target,note))
                elif type(target)!=int or target<=1 or x.get('link') is not True or not one("SELECT id FROM users WHERE id=? AND state='active'",target):
                    fail(400,'请选择有效会员')
                db.execute('INSERT INTO sessions VALUES(?,?,?,?)',(pair['k'],target,time.time()+180*86400,pair['scope']))
                at=int(time.time())
                db.execute('INSERT INTO approvals VALUES(?,?,?)',(pair['k'],at,proof(pair['k'],target,pair['scope'],at)))
                db.execute('DELETE FROM pairings WHERE k=?',(pair['k'],))
                db.execute('COMMIT')
            except BaseException:
                db.execute('ROLLBACK')
                raise
        if action=='change':
            if type(target)!=int or target<=1:fail(400,'请选择成员')
            m=one('SELECT * FROM users WHERE id=?',target)
            if not m or m['state']=='pending':fail(400,'请选择有效会员')
            state=s('state')
            if state not in ('active','blocked'):fail(400,'无效状态')
            db.execute('UPDATE users SET state=? WHERE id=?',(state,target))
            if 'note' in x:db.execute('INSERT OR REPLACE INTO owner_notes VALUES(?,?)',(target,note))
            if state=='blocked':
                cancel_jobs(uid=target)
                clear_temporary(uid=target)
                db.execute('DELETE FROM sessions WHERE uid=?',(target,))
        return [dict(id=m['id'],state=m['state'],wallet=billing.wallet(db,m['id']),note=m['note'] or '') for m in db.execute("SELECT u.*,n.note FROM users u LEFT JOIN owner_notes n ON u.id=n.uid WHERE u.id>1 AND u.state!='pending' ORDER BY u.id DESC")]
    cid=s('id')
    if action=='list':return [dict(c) for c in db.execute('SELECT id,title,updated,model FROM chats JOIN chat_models ON cid=id WHERE uid=? ORDER BY updated DESC LIMIT 300',(uid,))]
    if action=='read':return json.loads(getchat(uid,cid)['history'])
    if action=='forget':
        if (uid,cid) in jobs:fail(409,'请等当前回复结束')
        if temporary_chats.get(cid,{}).get('key')==key:forget(cid)
        return {}
    if action=='delete':
        if (uid,cid) in jobs:fail(409,'请等当前回复结束')
        db.execute('DELETE FROM chats WHERE id=? AND uid=?',(cid,uid))
        return {}
    if action=='chat':
        text=s('text').strip()
        files=x.get('files',[])
        if not isinstance(files,list) or len(files)>4:fail(400,'每次最多 4 个附件')
        if len(text)>2500 or not (files or text):fail(400,'每条消息限 1–2500 字')
        model=x.get('model','deepseek')
        if not isinstance(model,str) or model not in models(uid):fail(403,'此账号不可使用该模型')
        if type(x.get('temporary',False)) is not bool:fail(400,'无效的对话模式')
        temporary=bool(files) or model in PERSONAL_MODELS or x.get('temporary',False)
        if cid and temporary:
            c=temporary_chats.get(cid)
            if not c or c['uid']!=uid or c['key']!=key:fail(404,'临时对话已结束，请新建对话')
            if c['model']!=model:fail(409,'切换模型请新建对话')
            history=c['history'].copy()
            title=''
        elif cid:
            c=getchat(uid,cid)
            if c['model']!=model:fail(409,'切换模型请新建对话')
            history=json.loads(c['history'])
            title=c['title']
            if len(history)>=100:fail(400,'本次会话已满，请新建对话')
        else:
            history=[]
            cid=secrets.token_hex(16)
            title=' '.join(text.split())[:26]
        if paused():fail(503,'聊天已暂停，请在成员管理中恢复')
        limit(('chat',uid),60)
        if files:
            text=attachment_content(text,files)
            history=[dict(role='user',content='[前一批附件已移除]') if isinstance(m['content'],list) else m for m in history]
        job=admit(uid,key,cid,model)
        history.append(dict(role='user',content=text))
        return ChatStream(job,reply(r,u,cid,history,title,model,temporary,key))
    fail(404,'不存在')

if __name__=='__main__':
    ports=[]
    for p in [LOCAL,FAMILY]:
        sock=socket.socket()
        sock.bind((HOST,p))
        ports.append(sock)
    (DATA/'pid').write_text(str(os.getpid()))
    uvicorn.Server(uvicorn.Config(app,proxy_headers=False,log_level='warning',access_log=False,ws='none',limit_concurrency=50)).run(sockets=ports)
