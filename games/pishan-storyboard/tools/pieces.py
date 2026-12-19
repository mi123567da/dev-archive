"""Per-shot silent-picture masters, with the final mixed sound aligned to frame zero."""
from assemble import *
import audiorev
from watch import av,np,sf,signal
import os
KIT=OUT/'单镜';R=WD/'screening/单镜'
M=WD/'精修/全片.wav'
def streams(p,d,with_audio=False):
 sha=hashlib.sha256()
 count=0;ac=[];sz=0
 with av.open(str(p)) as src:
  v=src.streams.video[0]
  assert v.width==1920 and v.height==1080 and v.frames==d*12 and v.start_time==0
  assert v.average_rate==12
  if with_audio:
   a=src.streams.audio[0]
   assert a.start_time==0 and a.sample_rate==48000 and a.channels==2 and abs(float(a.duration*a.time_base)-d)<.00001
   assert 'GuqinSonGest' in src.metadata['comment'] and '4.0' in src.metadata['comment']
   assert src.duration==d*1000000
  for z in src.demux():
   if z.stream.type=='video':
    if z.size:
     assert abs(float(z.pts*z.time_base)-count/12)<.00001
     sha.update(z);count+=1
   elif with_audio and z.stream.type=='audio':
    for f in z.decode():ac.append(f.to_ndarray().mean(axis=0))
  assert count==d*12
 return sha.hexdigest(),np.concatenate(ac)if ac else None
def job(s):
 k=s['id'];dest=KIT/(k+'.mp4');tmp=R/(k+'.mp4')
 src=rush(s);dt=s['dur'];at=s['start']
 if 'verify'not in sys.argv and (not dest.exists()or 'force'in sys.argv):
  args=['ffmpeg','-hide_banner','-nostdin','-xerror','-v','error','-y','-i',src,'-ss',at,'-t',dt,'-i',M,'-map','0:v:0','-map','1:a:0','-c:v','copy','-analyzeduration','0'][:-2]
  args+=soundopts()+['-threads:a','1','-map_chapters','-1','-map_metadata','-1','-metadata','title=劈山 · '+k+'　'+s['name'],'-metadata','comment='+credit,'-video_track_timescale','24000','-t',dt,'-movflags','faststart',tmp]
  sp.run(list(map(str,args)),stdout=sp.DEVNULL,check=True,stdin=sp.DEVNULL)
 else:tmp=dest
 h,r=streams(src,dt)
 hv,a=streams(tmp,dt,True)
 assert h==hv and len(a)>=48000*dt and len(a)<48000*dt+1024,(k,h,hv,len(a))
 with sf.SoundFile(M)as g:
  g.seek(at*48000);v=g.read(dt*48000,dtype='float32').mean(axis=1)
 c=[]
 for u in (0,len(v)-48000):
  x=a[u:u+48000];y=v[u:u+48000]
  dt1=int(np.argmax(signal.correlate(x,y,mode='full',method='fft'))-len(x)+1)
  c.append((dt1,round(float(np.corrcoef(x,y)[0,1]),6)))
 corr=float(np.corrcoef(a[:len(v)],v)[0,1])
 assert corr>.985 and all(i==0 and z>.97 for i,z in c),(k,corr,c)
 if tmp!=dest:tmp.replace(dest)
 return dict(id=k,start=at,dur=dt,video_payload=h,samples=48000*dt,corr=round(corr,6),edges=c,sha256=audiorev.sha(dest))
def main():
 for d in [KIT,R]:d.mkdir(exist_ok=True,parents=True)
 assert audiorev.sha(M)==audiorev.jread(WD/'声画交片/核查/声音.json')['WAV']
 selects=SHOTS if 'one'not in sys.argv else [s for s in SHOTS if s['id']in ['0101','0205','1706','1914']]
 rows=[]
 with cf.ThreadPoolExecutor(max_workers=3)as ex:
  for i,r in enumerate(ex.map(job,selects)):
   rows.append(r)
   if i%21==0:print('核对镜号',r['id'],r['corr'],flush=True)
 assert len(rows)==len(selects)
 if len(rows)==126:
  assert sum(x['dur']for x in rows)==924 and sum(x['samples']for x in rows)==44352000
  (R/'verified.json').write_text(json.dumps(rows,indent=1,ensure_ascii=False),encoding='utf8')
  print(len(rows),min(q['corr']for q in rows),min(j[-1]for q in rows for j in q['edges']),flush=True)
if __name__=='__main__':main()

