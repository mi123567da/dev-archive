from 测路 import *
def read(tag,ver):
 a=json.loads((out/f'{tag}-{ver}.json').read_text('utf8'))
 assert len(a['rows'])==738 and not a['errors']
 assert a['sha256']==hashlib.sha256(paths[ver].read_bytes()).hexdigest(),tag
 return a
def validate(tag):
 x,y=read(tag,'A'),read(tag,'B')
 compare(x,y)
 assert x['version']==y['version']
 assert all((r[3],r[8])==(s[3],s[8]) for r,s in zip(x['rows'],y['rows']))
 return x,y
def performance(data):
 rows=[r for d in data for r in d['rows']]
 turns=[r for r in rows if r[10]>.05]
 def window(d,start,stop):
  q=d['rows'][start:stop+1]
  return dict(peak=max(r[1] for r in q),main=max(r[2] for r in q))
 return dict(all=stats(rows),turns=stats(turns),runs=[dict(fps=d['summary']['fps'],p95=d['summary']['p95'],p99=d['summary']['p99'],max=d['summary']['max'],over50=d['summary']['over50'],loadms=d['loadms'],br=window(d,152,162),last=window(d,592,600),bell=d['rows'][157][1:3],lamp=d['rows'][595][1:3],turn=stats([r for r in d['rows'] if r[10]>.05])) for d in data])
if __name__=='__main__':
 timed=sys.argv[1:]
 pairs=[validate(tag) for tag in timed]
 arc={'tags':timed,'order':[p[0]['order'] for p in pairs],'gpu':pairs[0][0]['gpu'],'version':pairs[0][0]['version'],'dims':[p[0]['dims'] for p in pairs],'route':pairs[0][0]['stops'],'phases':pairs[0][0]['phases']}
 assert all(a['mode']=='timed' and b['mode']=='timed' for a,b in pairs)
 for i,v in enumerate('AB'):
  r=arc[v]=performance([p[i] for p in pairs])
  print(v,r['all'],r['turns'])
  print('peak bridge / last',[(a['br']['peak'],a['last']['peak'],a['lamp']) for a in r['runs']])
 x,y=validate('冷诊断')
 for v,d in zip('AB',(x,y)):
  arc[v]['transfer']=dict(changedBytes=sum(r[12] for r in d['rows']),newBytes=sum(r[11] for r in d['rows']),compiles=sum(r[13] for r in d['rows']),links=sum(a[5] for a in d['events']))
 (out/'测量汇总.json').write_text(json.dumps(arc,ensure_ascii=False,indent=2),'utf8')
