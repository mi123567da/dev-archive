from pathlib import Path
import statistics as st,json,math
opt=Path(__file__).resolve().parent
folder=opt/'复验'
def stats(rows):
 d=sorted(row[1] for row in rows)
 q=lambda p:round(d[math.ceil(len(d)*p)-1],2)
 return {'frames':len(d),'fps':round(1000/st.mean(d),2),'p50_ms':q(.5),'p95_ms':q(.95),'p99_ms':q(.99),'worst1pct_fps':round(1000/st.mean(d[-math.ceil(len(d)*.01):]),2),'over50ms_pct':round(sum(t>50 for t in d)/len(d)*100,2),'mean_tri':round(st.mean(x[2] for x in rows)),'mean_calls':round(st.mean(x[3] for x in rows)),'p50_cpu_ms':round(st.median(x[4] for x in rows),2)}

data={}
for key in 'abcd':
 for name in ['orig','new']:
  trial=f'{name}-low-{key}'
  data[trial]=json.loads((folder/(trial+'.json')).read_text('utf8'))
base=next(iter(data.values()))
for k,v in data.items():
 for f in ['gpu','dims','samples','route','version']:
  assert v[f]==base[f],(k,f)
 assert len(v['data'])==398 and not v['errors']
 assert [s[0] for s in v['data']]==[s[0] for s in base['data']]
 assert v['summary']==stats(v['data'])
assert base['dims']==[940,570,658,399]
result={f:base[f] for f in ['gpu','dims','route','version','samples']}
result['equalPaths']=True
result['individual']={k:v['summary'] for k,v in data.items()}
for run in ['ab','cd','abcd']:
 r=result[run]={}
 for name in ['orig','new']:
  rows=sum([data[f'{name}-low-{c}']['data'] for c in run],[])
  r[name]=dict(summary=stats(rows),stops=[stats([a for a in rows if a[0]==i]) for i in range(4)],max_ms=max(a[1] for a in rows))
 print(run,r['orig']['summary'],r['new']['summary'],flush=True)
(folder/'成绩汇总.json').write_text(json.dumps(result,indent=2,ensure_ascii=False),'utf8')
