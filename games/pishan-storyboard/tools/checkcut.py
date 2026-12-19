from watch import *
import audiorev as au
from threshold import T
import cv2 as cv
from itertools import chain
from statistics import mean
TR=WD/'screening/recut';EDIT=WD.parent/'再制作'
def stream(f,fps):
 with av.open(str(f))as a:
  v=a.streams.video[0];v.codec_context.thread_count=2
  for i,x in enumerate(a.decode(v)):
   assert abs(x.time-i/fps)<.0001,(f,i,x.time)
   assert x.format.name=='yuv420p',x.format.name
   y=np.frombuffer(x.planes[0],dtype='uint8',count=x.height*x.planes[0].line_size).reshape(x.height,-1)[:,:x.width]
   yield y
def quick(y):
 return cv.resize(y,(320,180),interpolation=cv.INTER_AREA)
def auth(file,sections,sub,flow=False,fade=False):
 n=0;checks=[];white=[];handled=[]
 caption={round((a+b)*12):[a,b,ll]for a,b,ll in read_srt(sub)}
 expected=24*sum(s['dur']for s in sections);master=stream(file,24)
 meta=good(file,expected/24,24)
 assert float(meta['format']['duration'])==expected/24 and all(float(k['start_time'])==0 for k in meta['streams'])
 for sh in sections:
  k=sh['id'];s=next(z for z in SHOTS if z['id']==k)
  special=flow and k in ('0205','1903')
  count=sh['dur']*24
  assert n==sh['start']*24
  if special:
   src=EDIT/'试拍'/(k+'.mp4')
   ref=[quick(y)for y in stream(src,24)]
   assert len(ref)==count
   observed=[]
  else:ref=stream(rush(s),12)
  edge=[];maxmean=0
  for j in range(count):
   y=next(master)
   if n in caption:
    c=caption[n];pix=int(np.sum(y[883:1030,280:1640]>219));white.append([n,pix,''.join(c[-1])])
   if special:
    a=quick(y);d=float(cv.absdiff(a,ref[j]).mean())
    observed.append(a)
   else:
    if j%2==0:r=next(ref).copy() if j in (0,count-2) else next(ref)
    if j in (0,1,count-2,count-1)or j%12==1:
     h=856
     if fade and n>=238*24: h=0
     x0=810 if k=='0101'else 0
     d=float(cv.absdiff(y[:h:4,x0::4],r[:h:4,x0::4]).mean())if h else 0
    else:d=0
   if j in (0,1,count-2,count-1):edge.append(round(d,4))
   maxmean=max(maxmean,d)
   n+=1
  if special:
   rows=[]
   for j,g in enumerate(observed):
    metrics=[(float(cv.absdiff(g,ref[q]).mean()),q-j) for q in range(max(0,j-3),min(j+4,count))]
    best=min(metrics);rows.append([round(next(a for a,b in metrics if b==0),4),best[1]])
   handled.append(dict(id=k,count=count,offset=collections.Counter(t[1]for t in rows),max=round(maxmean,4),mean=round(mean(r[0]for r in rows),4)))
   print('comparison',handled[-1],flush=True)
  else:ref.close()
  checks.append([k,round(maxmean,4),*edge])
 assert next(master,None)is None
 assert n==expected
 report={'file':file.name,'frames':n,'captions':white,'compare':checks,'flow':handled,'sha256':au.sha(file)}
 print('frames',n,'sub',len(white),'min white',min(w[1]for w in white),'max delta',sorted(checks,key=lambda x:-x[1])[:6],flush=True)
 return report
def recut():
 file=next((TR/'full').glob('*.mp4'))
 r=auth(file,SHOTS,au.R/'全片.srt',True)
 r['matching_audio']=au.h(file)==au.h(au.R/'劈山.mp4')
 (TR/'test_full.json').write_text(json.dumps(r,ensure_ascii=False,indent=1),encoding='utf8')
 assert len(r['captions'])==116 and min(z[1]for z in r['captions'])>400
 assert len(r['flow'])==2 and all(f['count']==192 and f['max']<5 and f['offset'][0]>186 for f in r['flow'])
 assert all(e[1]<5 for e in r['compare'])
 assert r['matching_audio']
 print('full verified')
def short():
 f=T/'门槛.mp4';src=json.loads((T/'cue.json').read_text(encoding='utf8'))
 r=auth(f,src,T/'门槛.srt',False,True)
 clip=sp.check_output(['ffmpeg','-v','error','-xerror','-threads','2','-i',str(f),'-vn','-map','0:a:0','-f','f32le','-ac','1','-ar','48000','-'])
 aa=np.frombuffer(clip,np.float32)
 assert len(aa)in range(240*48000-48,240*48000+2048)
 sync=[]
 with sf.SoundFile(T/'门槛.wav')as out:
  for s in src:
   t=s['start'];out.seek(t*48000)
   a=out.read(96000,dtype='float32').mean(axis=1);b=aa[t*48000:t*48000+len(a)]
   corr=float(np.corrcoef(a,b)[0,1])
   dt=int(np.argmax(signal.correlate(b,a,mode='full',method='fft'))-len(a)+1)
   sync.append([s['id'],dt,round(corr,6)])
 r['align']=sync
 import watch
 watch.V=T
 r['levels']=watch.measure(f)
 print('audio',min(a[2]for a in sync),max(abs(a[1])for a in sync),r['levels'][:312],flush=True)
 (T/'verified.json').write_text(json.dumps(r,ensure_ascii=False,indent=1),encoding='utf8')
 assert all(a[2]>.99 and a[1]==0 for a in sync)
 assert len(r['captions'])==25 and min(z[1]for z in r['captions'])>400 and all(e[1]<5 for e in r['compare'])
 assert len(r['compare'])==34
 print('short verified')
if __name__=='__main__': short()if 'short'in sys.argv else recut()

