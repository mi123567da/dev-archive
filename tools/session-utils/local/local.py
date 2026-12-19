from pathlib import Path
import os,sqlite3 as sql,json,subprocess,threading,queue,collections,sys,hashlib,re,time,contextlib,datetime
D=Path(__file__).resolve().parent
H=Path.home()/'.codex'
B=D/'备份-修改前'
V=D/'校验'
ME=json.loads((D/'.lock.json').read_text('utf8'))['session_id'] if (D/'.lock.json').exists() else os.environ['SESSION_THREAD_ID']
def now():return datetime.datetime.now().strftime('%F %T')
def db(n='state_5.sqlite',root=H):
 c=sql.connect((root/n).as_uri()+'?mode=ro',uri=True,timeout=12)
 c.row_factory=sql.Row
 return c
def save(p,j):
 tmp=p.with_suffix(p.suffix+'.working')
 tmp.write_text(json.dumps(j,ensure_ascii=False,indent=1),'utf8')
 os.replace(tmp,p)
def load(p):return json.loads(p.read_text('utf8'))
def log(action,result,where=H,status='已验证',back=B):
 with (D/'行动日志.md').open('a',encoding='utf8') as f:f.write(f"{now()} | Codex | {status} | {action} | {where} | {back} | {result}\n")
def state(root=H):
 c=db(root=root)
 rows={r['id']:dict(r) for r in c.execute('select id,source,archived,creator_account_id,creator_user_id,cwd,name,title,project_id,model_provider,updated_at,created_at,rollout_path,originator,attached_thread_parent_id,thread_source from threads')}
 for r in rows.values():
  r['owner']='prior' if not r['creator_account_id'] else 'current' if r['creator_account_id']==rows[ME]['creator_account_id'] else 'other'
  r['kind']='interactive' if r['source'] in ('cli','vscode') else 'exec' if r['source']=='exec' else 'sub'
 c.close()
 return rows
def clean(s):return re.sub(r'(?i)(api.?key|secret|password|bearer|sk-|token|cookie|authorization|https?://|account[_ ]?id|user[_ ]?id).*','[hidden]',str(s))[:240]
class Client:
 def __init__(self,proxy=True,home=None):
  bin=next((Path(os.environ['APPDATA'])/'npm/node_modules/@openai/codex/node_modules/@openai/codex-win32-x64/vendor').glob('*/bin/codex.exe'))
  args=[str(bin),'app-server']
  if proxy: args.append('proxy')
  else:
   import tomllib
   args+=['--stdio']
   for k in tomllib.loads((H/'config.toml').read_text('utf-8-sig')).get('mcp_servers',{}):
    args+=['-c',f'mcp_servers.{k}.enabled=false']
  env=os.environ.copy()
  if home:env['CODEX_HOME']=str(home)
  self.proc=subprocess.Popen(args,stdin=subprocess.PIPE,stdout=subprocess.PIPE,stderr=subprocess.DEVNULL,cwd=H.parent,env=env,creationflags=subprocess.CREATE_NO_WINDOW)
  self.q=queue.Queue();self.i=0
  threading.Thread(target=self.receive,daemon=True).start()
  self.init=self('initialize',{'clientInfo':{'name':'local_recovery','title':'Local recovery','version':'1.0'},'capabilities':{'experimentalApi':True}})
  self.send({'method':'initialized'})
 def __enter__(self):return self
 def __exit__(self,*a):
  self.proc.stdin.close()
  try:self.proc.wait(timeout=4)
  except subprocess.TimeoutExpired:self.proc.terminate()
 def send(self,m):
  self.proc.stdin.write(json.dumps(m).encode()+b'\n');self.proc.stdin.flush()
 def receive(self):
  try:
   for z in self.proc.stdout:
    j=json.loads(z)
    if 'id' in j and 'method' not in j:self.q.put(j)
  finally:self.q.put(None)
 def __call__(self,m,p):
  self.i+=1;self.send({'id':self.i,'method':m,'params':p})
  r=self.q.get(timeout=40)
  if r is None:raise RuntimeError('proxy ended')
  assert r['id']==self.i
  if 'error' in r:raise RuntimeError((m,r['error']['code'],clean(r['error']['message'])))
  return r['result']
 def pages(self,m,p={}):
  a=[];cur=None
  for _ in range(500):
   r=self(m,dict({'limit':100},**p,cursor=cur))
   a+=r['data'];cur=r.get('nextCursor')
   if not cur:return a
  raise ValueError('pagination exceeded')
if __name__=='__main__':
 rows=state()
 with Client(False) as c:
  print('local server',list(c.init))
  ps=c.pages('project/list'); print('projects',len(ps),list(ps[0]) if ps else [])
  out={}
  for name,pars in [('default',{}),('account',{'currentAccountOnly':True}),('archived',{'currentAccountOnly':True,'archived':True}),('all',{'modelProviders':[]}),('archiveAll',{'modelProviders':[],'archived':True})]:
   li=c.pages('thread/list',pars)
   ids=[r['id'] for r in li];out[name]=ids
   print(name,len(ids),collections.Counter(rows.get(i,{}).get('owner') for i in ids))
  save(V/'baseline.json',out)
  for owner in ('other','prior','current'):
   i=next(i for i,r in rows.items() if r['owner']==owner and r['kind']=='interactive' and not r['archived'] and not Path(r['rollout_path']).exists() and i in out['all'])
   try:
    rd=c('thread/read',{'threadId':i,'includeTurns':False})['thread'];tt=c('thread/turns/list',{'threadId':i,'limit':1,'itemsView':'full'})
    print(owner,i,len(tt['data']),[len(a['items']) for a in tt['data']],list(rd)[:35])
   except Exception as err: print(err)
