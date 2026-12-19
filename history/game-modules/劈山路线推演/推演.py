from pathlib import Path
from collections import deque,defaultdict,Counter
from itertools import pairwise
import sys
sys.path.insert(0,str(Path(__file__).resolve().parent))
from 取证 import *
names={k:r['name'] for k,r in rooms.items()}|dict(S='山脚庭院',E='东峰弓台',W='西峰炉庭',U='山脚幽门',D='幽冥归途',T='幽冥魂台',M='中央古道',P='月下山顶')
marks=dict(zip('SEWUDTMP','spawn bow forge upper_portal underworld_portal soul mother_mid summit'.split()))
def name(k):return names[k]
acts=['取后羿弓','射破拘押门','救出工人','随阿梁到井口','察看铁楔','扛第一根梁','撑左侧','扛第二根梁','撑右侧','取铁楔','入炉','落锤一','落锤二','落锤三','试劈斧纹岩','接回母亲残魂','站稳重击救母']
site='E'+'W'*14+'TP'
assert len(acts)==len(site)==17
goals=['未取弓','已得弓','已得斧','已归魂','已救母']
phase=lambda f: (0 if f==0 else 1 if f<15 else f-13)
req=['通行','后羿弓','开山斧','母亲残魂','已救母']
def build(v):
 A=v=='A'
 omit=[] if A else ['arch','root','pearl']
 E=[]
 def edge(a,b,t='',desc='古道'):
  t={'bow':'b','axe':'x','soul':'s'}.get(t,t)
  need=['','b','x','s','w','a'].index(t)
  E.append([a,b,2 if need==5 else need,1<<sum(bool(e[3]) for e in E) if t=='x' else 0,desc])
 for a,b,t in edges:
  if a in omit or b in omit:continue
  if A and a in ['fire','bell'] and b in ['bell','axis']:t='bow'
  edge(a,b,t)
 if not A:
  edge('sun','axis','b','合并穿云涧')
  edge('fern','coal','b','合并盘根洞')
 for a,r in rooms.items():
  if r['anchor']:edge(a,next(k for k,f in marks.items() if f==r['anchor']),'','莲门')
 edge('S','U','','山脚石径')
 edge('U','D','a','幽门双渡')
 edge('T','M','s','随魂升井')
 edge('M','axis','s','中峰井口')
 edge('P','S','w','结局裂隙')
 if not A:
  edge('E','W','b','弓索横渡')
  edge('W','U','a','炉下滑索')
  edge('M','P','s','中央登顶')
 return E
def solve(v):
 E=build(v)
 adj=defaultdict(list)
 for a,b,n,m,t in E:adj[a].append((b,n,m));adj[b].append((a,n,m))
 def moves(z):
  a,f,o=z
  if f<17 and a==site[f]:yield (a,f+1,o),acts[f]
  for b,n,m in sorted(adj[a], key=lambda e:0 if (a,f,e[0])==('axis',16,'wind') else 1):
   if phase(f)<n:continue
   if m and not o&m:yield (a,f,o|m),'破纹往'+name(b)
   else:yield (b,f,o),name(b)
 Q=deque([('S',0,0)]);Z=list(Q);ix={Z[0]:0};rev=defaultdict(list);trans=[];parents={}
 while Q:
  z=Q.popleft();row=[]
  for nz,label in moves(z):
   if nz not in ix:
    ix[nz]=len(Z);Z.append(nz);Q.append(nz);parents[ix[nz]]=(ix[z],label)
   rev[ix[nz]].append(ix[z]);row.append([ix[nz],label])
  trans.append(row)
 def back(condition,walk=False):
  q=deque(i for i,z in enumerate(Z) if condition(z));dist={i:0 for i in q}
  while q:
   i=q.popleft()
   for j in rev[i]:
    if walk and Z[j][1]!=Z[i][1]:continue
    if j not in dist:dist[j]=dist[i]+1;q.append(j)
  return dist
 win=back(lambda z:z[1]==17)
 home=back(lambda z:z[0]=='S',True)
 nxt=back(lambda z:z[1]==17 or z[0]==site[z[1]],True)
 assert len(Z)==len(win)==len(home)==len(nxt)
 assert set(adj)=={z[0] for z in Z if z[1]==17}
 assert all(i in [a for a,_ in trans[j]] for i,row in enumerate(trans) for j,_ in row if Z[i][0]!=Z[j][0])
 path=[0];story=[]
 while win[path[-1]]:
  j,t=next((j,t) for j,t in trans[path[-1]] if win[j]<win[path[-1]])
  story.append(t);path.append(j)
 walk=[name(Z[0][0])]+[name(Z[j][0]) for i,j in pairwise(path) if Z[i][0]!=Z[j][0]]
 stats=dict(nodes=len(adj),edges=len(E),states=len(Z),actions=sum(map(len,trans)),softlocks=len(Z)-len(win),noReturn=len(Z)-len(home),noGoal=len(Z)-len(nxt),maxReturn=max(home.values()),maxWin=max(win.values()),minActions=win[0],hops=len(walk)-1,walk=walk,trace=story)
 print(v,{k:w for k,w in stats.items() if isinstance(w,int)})
 table(v+'全状态.csv',[['ID','位置','进度','已破纹位掩码','至结局','同阶段回家','同阶段到任务','可选下一ID']]+[[i,name(a),f,o,win[i],home[i],nxt[i],' '.join(str(j) for j,t in trans[i])] for i,(a,f,o) in enumerate(Z)])
 return dict(E=E,Z=Z,H=[home[i] for i in range(len(Z))],D=[win[i] for i in range(len(Z))],T=trans,stats=stats)
if __name__=='__main__':
 both={v:solve(v) for v in 'AB'}
 save('双案实证.json',{v:x['stats'] for v,x in both.items()})
 save('推演数据.json',dict(names=names,acts=acts,site=site,req=req,**both))
