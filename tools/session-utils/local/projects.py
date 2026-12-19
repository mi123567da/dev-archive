from local import *
def data():
 return load(V/'项目变更.json') if (V/'项目变更.json').exists() else {}
def targets():
 c=db(root=B)
 rr=c.execute('select p.id,p.name,r.path from projects p join project_roots r on p.id=r.project_id')
 return {i:(n,Path(p)) for i,n,p in rr}
def register(c):
 f=load(V/'forks.json')
 ps=data()
 for pref,name in [('01a27956','Magpie分发版'),('01a27960','实验室Agent')]:
  th=next(v for k,v in f.items() if k.startswith(pref))
  path=D.parent/('2026-12-15-'+name)
  assert (path/'工作报告.md').is_file()
  if name not in ps:
   assert not any(str(path).lower()==t[0].lower() for t in db().execute('select path from project_roots'))
   log('登记'+name,'仅关联新建分支，原目录不移动',path,'待执行')
   req={'name':name,'roots':[{'path':str(path)}],'idempotencyKey':'local-recovery-'+th}
   res=c('project/create',req)
   p=res['project']
   ps[name]={'id':p['id'],'new':str(path),'thread':th}
   save(V/'项目变更.json',ps)
  pid=ps[name]['id']
  if not state()[th]['project_id']:c('thread/metadata/update',{'threadId':th,'projectId':pid})
  assert state()[th]['project_id']==pid
  assert any(t['id']==th for t in c.pages('thread/list',{'projectId':pid,'currentAccountOnly':True}))
  print('registered',name,th)
def fix(c):
 ps=data()
 for pid,(name,path) in targets().items():
  if path.is_dir():continue
  assert name in ['记录','AgentHub Desktop','Autodl','提示词','AionUi']
  dst=Path('./archive') if name=='记录' else D.parent/'Codex'/'2026-10-26_旧产出-Documents-ChatGPT'/name
  assert dst.is_dir()
  if name not in ps:
   old=c('project/read',{'projectId':pid})['project']
   assert len(old['roots'])==1 and Path(old['roots'][0]['path'])==path
   log('修复目录 '+name,'项目登记改为已找到的存档目录',path,'待执行')
   ps[name]={'id':pid,'new':str(dst),'old':str(path)}
   save(V/'项目变更.json',ps)
   c('project/update',{'projectId':pid,'roots':[{'path':str(dst)}]})
  new=c('project/read',{'projectId':pid})['project']
  assert Path(new['roots'][0]['path'])==dst
  print('updated',name)
if __name__=='__main__':
 with Client(False) as c:
  if sys.argv[1]=='recent':register(c)
  if sys.argv[1]=='historical':fix(c)
  print('projects',len(c.pages('project/list')))