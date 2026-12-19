from twodoors import *
from collections import defaultdict
import statistics
V=WD/'screening';cv2.setNumThreads(1)
def decode_files(f,size=(480,270),crop=.72):
 dec=cv2.VideoCapture(str(f),cv2.CAP_FFMPEG,[cv2.CAP_PROP_N_THREADS,3]);assert dec.isOpened()
 while 1:
  ok,bgr=dec.read()
  if not ok:break
  a=cv2.resize(bgr,size,interpolation=cv2.INTER_AREA)[:int(size[1]*crop)]
  yield a.astype('int16')
 dec.release()
def test():
 pics={}
 flows={}
 for t,k in PIC:
  if k in PAIRS:flows[k]=list(decode_files(DRAF[k]))
  else:
   im=cv2.imdecode(np.fromfile(OUT/'参考图'/(k+'.png'),dtype=np.uint8),cv2.IMREAD_COLOR)
   assert im is not None
   pics[k]=cv2.resize(im,(480,270),interpolation=cv2.INTER_AREA)[:int(.72*270)].astype('int16')
 idx=0;res=defaultdict(list)
 for fr,a in enumerate(decode_files(FD/'先听见刀.mp4')):
  if idx<len(PIC)-1 and fr>=round(PIC[idx+1][0]*24):idx+=1
  t,k=PIC[idx]
  b=flows[k][fr-round(t*24)] if k in PAIRS else pics[k]
  res[k+'-'+str(idx)].append(float(np.abs(a-b).mean()))
 assert fr==1439
 results={n:[len(t),round(statistics.mean(t),2),round(max(t),2)]for n,t in res.items()}
 (V/'edits.json').write_text(json.dumps(results,ensure_ascii=False,indent=2),encoding='utf8')
 print('movie',len(res),len(pics),len(flows),max(t[2]for t in results.values()),flush=True);assert max(t[2]for t in results.values())<9
 # Check all 4 panels after one decode and every source matched at 12 or 24 frames per second.
 four=[rush(next(s for s in SHOTS if s['id']==l)) for l in ('0205','1903')]+[DRAF[p] for p in PAIRS]
 bb=[list(decode_files(f,(320,180),1))for f in four]
 issues=[[]for _ in range(4)]
 for n,frame in enumerate(decode_files(FD/'同秒四格.mp4',(640,360),1)):
  for u in range(4):
   y,x=divmod(u,2);sub=frame[y*180:(y+1)*180,x*320:(x+1)*320]
   issues[u].append(float(np.abs(sub-bb[u][n//2 if u<2 else n]).mean()))
 assert n==191
 print('quad',[(len(s),round(max(s),2))for s in issues],flush=True)
 (V/'panels.json').write_text(json.dumps([[len(s),round(max(s),2)]for s in issues]),encoding='utf8')
 assert max(map(max,issues))<4
def exact():
 h=hashlib.sha256()
 for stream in PAIRS:
  for x in decode_files(DRAF[stream],(1280,720),1):h.update(x.astype('uint8').data)
 q=hashlib.sha256();n=0
 for x in decode_files(OUT/'两道门.mp4',(1280,720),1):q.update(x.astype('uint8').data);n+=1
 print('pair',n,h.hexdigest()==q.hexdigest())
 assert h.hexdigest()==q.hexdigest() and n==384
 (V/'pair.json').write_text(json.dumps({'decodedBGR':q.hexdigest(),'frames':n,'diff':0}),encoding='utf8')
if __name__=='__main__':test();exact()

