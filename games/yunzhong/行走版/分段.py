from 汇总 import *
from html import escape
from statistics import median as md
from itertools import chain
def loadjson(p):return json.loads((out/p).read_text('utf8'))
summ=loadjson('测量汇总.json')
tags=summ['tags']
a,b=validate('冷诊断')
pairs=[validate(t) for t in tags]
def masks(rows):return sorted({r[15] for r in rows})
assert len(pairs)>=4
for pair in pairs:
 for d in pair:
  assert d['mode']=='timed' and d['dims']==[940,570,827,501] and d['version']==summ['version']
  assert d['gpu']==summ['gpu'] and d['sha256'] in {a['sha256'],b['sha256']}
  assert d['stops']==summ['route'] and masks(d['rows'])==[0,1,3,7]
  assert d['rows'][-1][14:]==[3,7,1]
  compare(a,d)
  assert all((x[3],x[8])==(y[3],y[8]) for x,y in zip(a['rows'],d['rows']))
fresh={j for i,r in enumerate(a['rows']) if r[11] and i<738 for j in [i,i+1] if j<738}
turns={i for i,r in enumerate(a['rows']) if r[10]>.05}
touched={i:{s for s,v in d[0].get('overlapAfter',[])} for i,d in enumerate(pairs)}
bands={'全程':range(738),'大幅转镜':turns,'新增缓冲及后一帧':fresh,'第三灯前后':range(592,601),'悬云桥中段':range(152,163)}
def getv(i,v,loc):return [pairs[i][v]['rows'][j] for j in sorted(loc)]
def both(i,loc):return [stats(getv(i,v,loc)) for v in (0,1)]
def total(loc,omit=False):
 return [stats([row for i in range(len(pairs)) for row in getv(i,v,[j for j in loc if not omit or j//32 not in touched[i]])]) for v in (0,1)]
data={'tags':tags,'label':('行走' if final else '预绘') if extra else '预热','samples':len(pairs),'initial':len(fresh),'sensitivity':touched,'areas':{}}
for key,loc in bands.items():
 sec=data['areas'][key]={'both':total(loc),'runs':[both(i,loc) for i in range(len(pairs))]}
 if extra and any(touched.values()):sec['excludingFlaggedBlocks']=total(loc,True)
def lamps(v,j):return [pair[v]['rows'][595][j] for pair in pairs]
for j,name in [(1,'dt'),(2,'submit')]:
 u,v=lamps(0,j),lamps(1,j)
 data[name]={'A':u,'B':v,'median':[round(md(u),3),round(md(v),3)],'wins':sum(l<k for k,l in zip(u,v))}
data['firstGpuPass']=[d['events'][next(j for j,e in enumerate(d['events']) if e[0]==595)] for d in (a,b)]
data['times']=[{'order':p[0]['order'],'load':[d['loadms'] for d in p],'waited':p[0].get('waitedBefore',[]),'detectedAfter':p[0].get('overlapAfter',[])} for p in pairs]
data['sensitivity']={k:sorted(s) for k,s in touched.items()}
(out/'分段统计.json').write_text(json.dumps(data,indent=1,ensure_ascii=False),'utf8')
print(data['dt'],data['submit'],data['firstGpuPass'],data['sensitivity'])
for key,sec in data['areas'].items():print(key,[(s['p95'],s['p99'],s['low1'],s['over50'],s['over80'],s['cpu']) for s in sec['both']])
