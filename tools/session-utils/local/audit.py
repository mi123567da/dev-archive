from local import *
from verify import visible
def audit(c):
 orig=state(B);f=load(V/'forks.json')
 hh=db('thread_history_1.sqlite',B)
 extras={i for i, in hh.execute("select distinct thread_id from thread_turns") if i not in orig}
 ids=[i for i,r in orig.items() if r['kind']=='interactive' and r['owner']!='current']
 report={};errs={}
 listed=set()
 for arch in (True,False):
  sel=[f.get(i,i) for i in ids if bool(orig[i]['archived'])==arch]
  listed.update(visible(c,sel,arch))
 for n,i in enumerate(ids+sorted(extras)):
  j=f.get(i,i)
  try:
   rd=c('thread/read',{'threadId':j,'includeTurns':False})['thread']
   ts=c.pages('thread/turns/list',{'threadId':j,'itemsView':'summary','limit':80,'sortDirection':'asc'})
   ctr=collections.Counter(m['type'] for t in ts for m in t['items'])
   v={'id':rd['id'],'target':j,'turns':len(ts),'user':ctr['userMessage'],'assistant':ctr['agentMessage'],'listed':j in listed,'type':('extra' if i in extras else 'auto' if orig[i]['thread_source']=='automation' else 'archived' if orig[i]['archived'] else 'chat')}
   report[i]=v
  except Exception as e:
   errs[i]=clean(e)
  if n%100==0:print(n,len(errs),flush=True)
 save(V/'核验.json',report);save(V/'核验异常.json',errs)
 print('read',len(report),'errors',len(errs),list(errs.values())[:3])
 print(collections.Counter((r['type'],r['listed'],r['turns']>0,r['user']>0,r['assistant']>0,r['id']==r['target']) for r in report.values()))
 print('missing',[(i[:10],r['turns'],r['user'],r['assistant']) for i,r in report.items() if r['type'] in ('chat','archived') and not r['listed']])
 print('extra',[(i[:10],r['id'][:10],r['turns'],r['user'],r['assistant']) for i,r in report.items() if r['type']=='extra'])
if __name__=='__main__':
 with Client(False) as c:audit(c)