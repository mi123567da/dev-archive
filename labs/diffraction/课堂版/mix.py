from synth import *
import re,math
import numpy as np,soundfile as sf,scipy.signal as signal
import subprocess as sp
R=24000; FPS=24
clean=lambda s:re.sub('[^一-鿿a-zA-Z0-9]','',s)
def decode(p):
 return np.frombuffer(sp.check_output(['ffmpeg','-v','error','-i',str(p),'-ac','1','-ar','24000','-f','f32le','-']),'<f4').astype('float64')
def filt(z):
 return signal.sosfilt(signal.butter(2,65,fs=R,btype='highpass',output='sos'),z)
def stamp(f):
 ms=round(f*1000/24)
 return f'{ms//3600000:02}:{ms//60000%60:02}:{ms//1000%60:02},{ms%1000:03}'
def screen(v):
 return v.rstrip('，。').replace('X射线',' X 射线').replace('零点一纳米',' 0.1 纳米').replace('三十度',' 30°').replace('零点五',' 0.5').replace('二乘以 0.5','2 × 0.5').strip()
def encode():
 audio=[np.zeros(3000)];start=3;times=[];allwords=[]
 for n,rows,rate,txt,p in scripts():
  meta=json.loads(p.with_suffix('.json').read_text(encoding='utf8'))
  z=filt(decode(p.with_suffix('.mp3')))
  active=np.nonzero(abs(z)>.0035)[0];z=z[:int(active[-1]+.115*R)]
  rms=np.sqrt(np.mean(z*z));z=z*min(1.7,.102/rms)
  z[:240]*=np.linspace(0,1,240);z[-480:]*=np.linspace(1,0,480)
  z=np.sign(z)*np.where(np.abs(z)>.73,.73+.145*np.tanh((abs(z)-.73)/.145),abs(z))
  gap=[.62,.53,.69,.72,.56,2.50,.75,.65,1.36][n]
  seg_frames=math.ceil(len(z)/1000+gap*24)
  audio += [z,np.zeros(seg_frames*1000-len(z))]
  code=clean(txt);idx=0;locs=[]
  for w,a,l in meta:
   locs.extend(a+v*l/len(clean(w)) for v in range(len(clean(w))))
   allwords.append([w,start/24+a,start/24+a+l])
  assert code==clean(''.join(w for w,_,_ in meta))
  for g,j,row in rows:
   for k,chunk in enumerate(row.split('|')):
    a=start+round(locs[idx]*24)-2
    if not times:a=0
    times.append([g,j,k,screen(chunk),a,0])
    idx+=len(clean(chunk))
  start+=seg_frames
 for z,nxt in zip(times,times[1:]+[[None]*4+[start,None]]):z[-1]=nxt[-2]
 for line in times:
  print(*line[:3],round(line[4]/24,1),round((line[5]-line[4])/24,1),line[3])
 out=np.concatenate(audio)
 assert len(out)==start*1000
 sf.write('课堂讲解.wav',out,R,subtype='PCM_24')
 Path('timeline.json').write_text(json.dumps(times,ensure_ascii=False,indent=1),encoding='utf8')
 Path('words.json').write_text(json.dumps(allwords,ensure_ascii=False),encoding='utf8')
 Path('课堂字幕.srt').write_text('\n'.join(f'{i+1}\n{stamp(a)} --> {stamp(b)}\n{s}\n' for i,(_,_,_,s,a,b) in enumerate(times)),encoding='utf-8-sig')
if __name__=='__main__':encode()


