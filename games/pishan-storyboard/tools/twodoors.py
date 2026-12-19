"""Keep the two selected 24p Veo streams intact in the 16 second edit. Never crop or paint over their pixels."""
from assemble import *
import numpy as np,soundfile as sf,cv2
from PIL import Image,ImageDraw,ImageFont
from pathlib import Path
FD=OUT/'两道门'
FLOW=WD/'flow'
PAIRS=['A02','B03'];DRAF={'A01':next(FLOW.glob('Father*.mp4'))};DRAF.update({k:FLOW/(k+'.mp4') for k in ['A02','B01','B02','B03']})
FD.mkdir(exist_ok=True)
R=48000
TC=[(71,24),(151,14),(817,8),(830,14)]
# The long version only cuts on original whole shot boundaries, except at the pause outside before Yang takes a step.
PIC=[
 (0,'LAMP'),(2.50,'DOOR'),(7.92,'GRIP'),(13.75,'DOOR'),(16,'A02'),
 (24,'BLADE'),(26.25,'POWER'),(29.96,'YANG'),(34.5,'GATE'),(38,'LAMP'),
 (40.71,'THREE'),(44.08,'ADVANCE'),(46,'B03'),(54,'HAND'),(57.87,'FEET')]
def fades(x,head=.026,tail=.061):
 x=x.copy()
 a=min(len(x),round(head*R));b=min(len(x),round(tail*R))
 if a:x[:a]*=np.sin(np.linspace(0,np.pi*.5,a))[:,None]**2
 if b:x[-b:]*=np.cos(np.linspace(0,np.pi*.5,b))[:,None]**2
 return x
def portion(start,d):
 with sf.SoundFile(MIX/'全片.wav') as f:
  assert f.samplerate==48000;f.seek(round(start*R))
  return f.read(round(d*R),dtype='float32',always_2d=True)
def audio(name,data):
 data*=10**({'ab':7.7,'duplex':9.8}.get(name,0)/20)
 peak=np.max(abs(data));assert peak>0
 if peak>.83:data*=.83/peak
 p=A/(name+'.wav');sf.write(str(p),data,R,subtype='PCM_24');return p
def muxv(vfile,apath,tgt,title,length,silent=False,tag='doors',vf='',recode=False,width=1280):
 tmp=A/(tag+'.tmp.mp4')
 args=['-threads','3','-i',vfile,'-i',apath,'-map','0:v','-map','1:a','-map_metadata','-1','-map_chapters','-1','-metadata','title='+title,'-metadata','comment=Google Flow · Veo 3.1 Lite / A02 + B03 · '+credit]
 if recode:
  if vf:args+=['-filter_threads','2','-vf',vf]
  args+=vidopts()
 else:args+=['-c:v','copy']
 cmd(args+soundopts()+['-t',str(length),'-movflags','+faststart',tmp],tag)
 good(tmp,length,24,True,width);tmp.replace(tgt)
def archive():
 orig=FD/'Flow原片';ret=orig/'其余试拍'
 ret.mkdir(exist_ok=True,parents=True);srcs=FD/'实投提示词';srcs.mkdir(exist_ok=True)
 prompts=json.loads((WD/'flowprompt.json').read_text(encoding='utf8'))
 for e in prompts:
  k=e['id']
  out=(orig if k in PAIRS else ret)/(k+'.mp4')
  shutil.copyfile(DRAF[k],out)
  assert DRAF[k].read_bytes()==out.read_bytes()
  (srcs/(k+'.txt')).write_text(e['prompt']+'\n',encoding='utf8')
  if k in PAIRS:
   p=A/(k+'.video.mp4')
   cmd(['-i',DRAF[k],'-map','0:v:0','-an','-c:v','copy','-video_track_timescale','24000',p],k)
   good(p,8,24,False,1280)
def match():
 from render import frame
 for side in ['retreat','block']:
  sh=next(s for s in SHOTS if s['act']==side)
  for t in (.01,1.76,3.04,4.48,6.44,7.98):
   (FD/f"{side}-{t:05.2f}.svg").write_text(frame(sh,t),encoding='utf8')
 right=portion(830,8);left=portion(87,8)
 dry=audio('ab',np.vstack([fades(left,.12,.11),fades(right,.11,.37)]))
 lst=joinlist([A/(s+'.video.mp4') for s in PAIRS],'ab')
 v=A/'doorvideo.mp4';cmd(['-f','concat','-safe','0','-i',lst,'-c','copy',v],'doorvideo')
 good(v,16,24,False,1280)
 muxv(v,dry,OUT/'两道门.mp4','两道门 · 退与守',16,tag='original_pair')
 def digest(paths):
  h=hashlib.sha256();n=0
  for file in paths:
   f=cv2.VideoCapture(str(file),cv2.CAP_FFMPEG,[cv2.CAP_PROP_N_THREADS,2])
   assert f.isOpened()
   while True:
    ok,a=f.read()
    if not ok:break
    h.update(a.data);n+=1
   f.release()
  return (h.hexdigest(),n)
 one=digest([DRAF[k] for k in PAIRS]);two=digest([OUT/'两道门.mp4']);assert one==two and one[1]==384
 (A/'flow_pixels.txt').write_text(str(one))
 print('Flow decoded identical',one,flush=True)
 # Compare the two blocking plans and their two photographed solutions in one aperture.
 both=.63*fades(left,.23,.5)*[1,.43]+.63*fades(right,.23,.5)*[.43,1]
 wave=audio('duplex',both)
 source=[rush(next(s for s in SHOTS if s['id']==l)) for l in ('0205','1903')]+[DRAF[p] for p in PAIRS]
 inp=['-filter_complex_threads','2']
 for x in source:inp+=['-threads','2','-i',x]
 grid=';'.join(f'[{i}:v]fps=24,scale=1280:720:flags=lanczos,setsar=1[v{i}]' for i in range(4))+';[v0][v1][v2][v3]xstack=inputs=4:layout=0_0|1280_0|0_720|1280_720,format=yuv420p[screen]'
 f=A/'quad.mp4'
 cmd(inp+['-filter_complex',grid,'-map','[screen]','-an']+vidopts()+[f],'quad')
 muxv(f,wave,FD/'同秒四格.mp4','两道门 · 同一秒的四个画面',8,tag='four',width=2560)
def movie():
 ll=[];parts=[];base=0
 for a,d in TC:
  parts.append(fades(portion(a,d),.092,.083 if a!=830 else .33))
  for st,en,lines in read_srt(MIX/'全片.srt'):
   if a<=st<a+d:ll.append((st+base-a,min(en,a+d)+base-a,lines))
  base+=d
 assert base==60
 wave=audio('door60',np.vstack(parts))
 (A/'door60.ass').write_text(ass(ll,60,63),encoding='utf-8-sig')
 # Intercut pristine full-width held photography with the two uninterrupted motion takes.
 lst=[]
 for i,(t,item) in enumerate(PIC):
  nxt=PIC[i+1][0] if i+1<len(PIC) else 60
  frames=round(24*nxt)-round(24*t)
  if item in PAIRS:
   assert frames==192
   f=A/(item+'.video.mp4')
  else:
   f=A/(f'hold{i:02d}.mp4')
   cmd(['-loop','1','-framerate','24','-i',OUT/'参考图'/(item+'.png'),'-vf','scale=1280:720:flags=lanczos,setsar=1,format=yuv420p','-an','-c:v','libx264','-threads','4','-profile:v','high','-crf','13','-frames:v',str(frames),'-bf','0','-video_track_timescale','24000',f],item+'-hold')
  lst.append(f)
 temp=A/'picture60.mp4'
 cmd(['-f','concat','-safe','0','-i',joinlist(lst,'photo60'),'-c:v','copy','-an',temp],'story60')
 good(temp,60,24,False,1280)
 muxv(temp,wave,FD/'先听见刀.mp4','两道门 · 先听见刀',60,tag='door60',vf='ass=door60.ass',recode=True)
 ledger=['秒数\t素材\t画格']
 for i,(t,it) in enumerate(PIC):
  nxt=PIC[i+1][0] if i+1<len(PIC) else 60;ledger.append(f"{round(t*24)/24:06.3f}–{round(nxt*24)/24:06.3f}\t{it+('.mp4' if it in PAIRS else '.png')}\t{round(t*24)}–{round(nxt*24)-1}")
 (FD/'先听见刀·剪辑表.tsv').write_text('\n'.join(ledger),encoding='utf-8-sig')
if __name__=='__main__':
 if not sys.argv[1:]:archive();match()
 movie()

