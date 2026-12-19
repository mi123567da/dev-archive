from local import *
from recent import cwd
from verify import fork_check
def recover(c,limit):
 f=load(V/'forks.json');ref=state(B)
 for i in load(V/'历史候选.json')[:limit]:
  r=ref[i]
  if i not in f:
   wd=cwd(r)
   if not wd.is_dir():
    assert i.startswith('01a10b08-')
    wd=D.parent/'Codex/archive/history/C-Documents-Codex/2026-10-05/python-telegram-tag-2'
   assert wd.is_dir() and not r['archived'] and r['kind']=='interactive'
   args={'threadId':i,'excludeTurns':True,'deferGoalContinuation':True,'modelProvider':ref[ME]['model_provider'],'cwd':str(wd),'threadSource':'user'}
   new=c('thread/fork',args)['thread']
   j=new['id']
   f[i]=j
   save(V/'forks.json',f)
   print('forked',i[:12],j)
   assert j!=i and new['forkedFromId']==i
  j=f[i];rr=state()[j]
  assert rr['owner']=='current'
  if not rr['name'] and r['name']:c('thread/name/set',{'threadId':j,'name':r['name']})
  from preview import recover_preview
  recover_preview(c,i,j)
  val=load(V/'已核对分支.json')
  val.update(fork_check(c,{i:j}))
  save(V/'已核对分支.json',val)
if __name__=='__main__':
 with Client(False) as c:recover(c,int(sys.argv[1]))