from local import *
def talks(c,i):
 tt=c.pages('thread/turns/list',{'threadId':i,'itemsView':'full','limit':12,'sortDirection':'asc'})
 msgs=[(item['type'],item.get('text'),item.get('content')) for turn in tt for item in turn['items'] if item['type'] in ('userMessage','agentMessage')]
 return tt,msgs
def visible(c,ids,arch=False,allp=False):
 ls=list(ids); got=set()
 for n in range(0,len(ls),70):
  params={'includedThreadIds':ls[n:n+70],'currentAccountOnly':True,'limit':100,'archived':arch}
  if allp:params['modelProviders']=[]
  got.update(v['id'] for v in c.pages('thread/list',params))
 return got
def fork_check(c,f):
 rr=state();got=visible(c,f.values());res={}
 for i,j in f.items():
  a,b=rr[i],rr[j]
  assert b['owner']=='current' and b['model_provider']==rr[ME]['model_provider'] and j in got,(j,b['owner'],j in got)
  before,m1=talks(c,i);after,m2=talks(c,j)
  print(i[:12],j[:12],len(before),len(after),len(m1),len(m2),m1==m2[:len(m1)],sum(x[0]=='userMessage' for x in m1))
  assert m1 and m1==m2[:len(m1)]
  res[j]={'source':i,'turns':len(before),'messages':len(m1),'users':sum(x[0]=='userMessage' for x in m1),'listed':j in got,'identical':True}
 return res
if __name__=='__main__':
 with Client(False) as c:
  f=load(V/'forks.json')
  save(V/'已核对分支.json',fork_check(c,f))
  old=state(B)
  ids=[i for i,r in old.items() if i!=ME and r['kind']=='interactive' and r['thread_source']!='automation' and max(r['updated_at'],r['created_at'])>=int(datetime.datetime(2026,12,14).timestamp())]
  ids=[f.get(i,i) for i in ids]
  got=visible(c,ids)
  print('recent',len(ids),'shown',len(got),'not listed',set(ids)-got)
  data={}
  for i in ids:
   th=c('thread/read',{'threadId':i,'includeTurns':False})['thread']
   turns=c('thread/turns/list',{'threadId':i,'itemsView':'summary','limit':1})['data']
   data[i]=[len(turns),th['canAcceptDirectInput'],i in got,th['status']['type']]
  print('read',collections.Counter(tuple(x) for x in data.values()))
  save(V/'近期核验.json',data)
  assert len(got)==len(ids) and all(a[0] for a in data.values())