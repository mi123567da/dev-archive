from local import *
from verify import fork_check,visible
from inspect_archive import extract
import urllib.parse
old=state(B);live=state()
assert set(old)<=set(live)
assert all(old[i][k]==live[i][k] for i in old if i!=ME for k in ('creator_account_id','creator_user_id','cwd','project_id','name','archived'))
print('Original records kept',len(old))
sha=0
for nm,root in [('SHA256.txt',B),('近期SHA256.txt',B/'近期'),('历史SHA256.txt',B/'历史'),('新分支SHA256.txt',B)]:
 for row in (B/nm).read_text('utf8').splitlines():
  digest,name=row.split('  ',1)
  assert hashlib.file_digest((root/name).open('rb'),'sha256').hexdigest()==digest,name
  sha+=1
print('Backups verified',sha)
for n in ('state_5.sqlite','thread_history_1.sqlite','.codex-global-state.sqlite'):
 with db(n) as cn:assert cn.execute('pragma quick_check').fetchone()[0]=='ok'
f=load(V/'forks.json')
a=load(V/'核验.json')
verified={}
with Client(False) as c:
 checks=fork_check(c,f)
 print('Fork messages',sum(x['messages'] for x in checks.values()))
 for typ in ('chat','archived'):
  ids=[f.get(i,i) for i,r in a.items() if r['type']==typ and r['user']>0]
  assert len(ids)==len(set(ids))==(469 if typ=='chat' else 57)
  got=visible(c,ids,arch=typ=='archived')
  assert set(ids)==got,(typ,len(ids),len(got),list(set(ids)-got)[:3])
  for i in ids:
   rd=c('thread/read',{'threadId':i,'includeTurns':False})['thread']
   assert rd['id']==i and c('thread/turns/list',{'threadId':i,'limit':1,'itemsView':'summary'})['data']
  verified[typ]=len(ids)
  print(typ,len(ids),'visible and readable')
 originals=load(V/'近期核验.json')
 assert set(originals)==visible(c,originals)
 assert len(originals)==27
 projects=c.pages('project/list')
 assert all(Path(r['path']).is_dir() for p in projects for r in p['roots'])
 for k,v in load(V/'项目变更.json').items():
  p=next(p for p in projects if p['id']==v['id'])
  assert p['name']==k and Path(p['roots'][0]['path'])==Path(v['new'])
  if 'thread' in v:assert live[v['thread']]['project_id']==v['id']
 verified['projects']=len(projects);verified['recent']=len(originals)
 print('Projects',len(projects),'recent',len(originals))
 parts={}
 for j in load(V/'核验异常.json'):
  p=next((H/'sessions').glob('*/*/*/*'+j+'*.zst'))
  meta=json.loads(next(extract(p)))['payload'];i=meta['id']
  assert meta['history_base']['thread_id']==i and p.samefile(Path(old[i]['rollout_path']+'.zst'))
  assert i in a and a[i]['user']>0
  turns=c.pages('thread/turns/list',{'threadId':i,'itemsView':'summary'})
  extra={x[0] for x in db('thread_history_1.sqlite',B).execute('select turn_id from thread_turns where thread_id=?',(j,))}
  parts[j]={'logical':i,'extra':len(extra),'covered':len(extra & {z['id'] for z in turns})}
 print('segments',[(x['extra'],x['covered']) for x in parts.values()])
 save(V/'分段归属.json',parts)
for j in ('本地会话.md','近两天.md','项目.md','其他记录.md','ChatGPT标题.md'):
 text=(D/j).read_text('utf8')
 for path in re.findall(r'\]\(<([^>\n]+)>\)',text):
  assert (D/urllib.parse.unquote(path)).exists(),path[:70]
 ids=re.findall(r'codex://threads/([0-9a-f-]{36})',text)
 assert all(i in live for i in ids)
 print(j,len(ids))
assert len(list((D/'历史续聊').glob('*.lnk')))==469
assert len(list((D/'近两天续聊').glob('*.lnk')))==27
verified.update(time=now(),sources=len(old),forks=len(f),messages=sum(v['messages'] for v in checks.values()),backupFiles=sha)
save(V/'验收结果.json',verified)
print('PASS',verified)