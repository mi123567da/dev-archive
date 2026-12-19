"""对齐两个浏览器的 CDP 合成帧，根据真实时间戳选取最近一帧。"""
from pathlib import Path
import bisect,collections,hashlib,json,sys
root=Path(__file__).resolve().parents[1]
source=root/'output/playwright/双窗'
out=root/'临时'
reports=root/'运行记录/1218/A25'
def sha(p):
 with p.open('rb') as f:return hashlib.file_digest(f,'sha256').hexdigest()
def readjson(f): return json.loads((source/f).read_text(encoding='utf-8'))
def pair():
 log=readjson('实测.json')
 assert log['events'][-1]['name']=='finish' and log['screen']==[1600,900]
 count=round(log['events'][-1]['t']*30)
 report={'frames':count,'fps':30,'seconds':round(count/30,4),'tracks':[]}
 for s in 'AB':
  p=source/(s+'.mjpg')
  rows=sorted(readjson(s+'.json'))
  times=[r[0] for r in rows]
  assert len(rows)==log['players'][ord(s)-65]['frames']
  assert times[0]<=0 and times[-1]>=count/30-.04
  dst=out/(s+'30.mjpg')
  gap=max((t-u for u,t in zip(times,times[1:])))
  assert gap<.65,gap
  n=0;used=set(); diff=[]
  with p.open('rb') as src,dst.with_suffix('.tmp').open('wb') as outpipe:
   for frame in range(count):
    target=frame/30
    i=bisect.bisect_left(times,target)
    t,offset,size=min(rows[max(0,i-1):i+1],key=lambda r:abs(target-r[0]))
    diff.append(abs(target-t));used.add(offset)
    src.seek(offset)
    raw=src.read(size)
    assert len(raw)==size and raw.startswith(b'\xff\xd8') and raw.endswith(b'\xff\xd9')
    outpipe.write(raw)
    n+=1
  assert n==count
  dst.with_suffix('.tmp').replace(dst)
  data={'id':s,'raw':len(rows),'used':len(used),'sha256':sha(p),'index_sha256':sha(source/(s+'.json')),'maxSourceGap_ms':round(gap*1000,1),'medianSelectionError_ms':round(sorted(diff)[len(diff)//2]*1000,1),'p95SelectionError_ms':round(sorted(diff)[int(len(diff)*.95)]*1000,1)}
  print(data,flush=True)
  report['tracks'].append(data)
 (reports/'对时.json').write_text(json.dumps(report,ensure_ascii=False,indent=1),encoding='utf8')
 print('PASS',count,'frame pairs')
if __name__=='__main__':pair()
