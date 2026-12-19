"""《门槛》四分钟独立剪辑。"""
from assemble import *
import numpy as np,soundfile as sf,csv,math
from PIL import ImageFont,ImageDraw
from contextlib import ExitStack
import watch
T=WD/'门槛';T.mkdir(exist_ok=True)
P=WD/'精修'
Z=P if (P/'分轨/动作.wav').is_file() else P/'工作/待核'
F=48000
# A: opening, the two pleads, first threshold. B: the iron. C: the price, listening. D: return.
cuts=[(0,8),(34,42),(49,55),(63,101),
      (138,144),(151,181),(201,218),(225,230),
      (254,261),(598,605),(620,627),(724,781),
      (817,853),(869,877)]
total=sum(b-a for a,b in cuts)
assert total==240
chapters=[(0,'先别劈山'),(22,'父亲不让他走'),(60,'刀先到'),(96,'一道门'),(139,'听不见，我就等'),(196,'同一声铁响'),(232,'二哥')]
pts=[dict(ch=i+1,start=k,title=s,dur=(chapters[i+1][0] if i+1<len(chapters)else total)-k) for i,(k,s)in enumerate(chapters)]
def label():
 # Keep the hand-drawn title. One small cinnabar tablet marks the alternate cut.
 title=Image.open(A/'title.png').convert('RGBA')
 plaque=Image.new('RGBA',(81*4,146*4))
 d=ImageDraw.Draw(plaque)
 font=ImageFont.truetype(str(next((WD/'type-src/zcoolxiaowei').glob('*.ttf'))),48*4)
 d.rounded_rectangle((7*4,5*4,74*4,140*4),radius=6*4,fill='#9e3926f8')
 d.rounded_rectangle((10*4,8*4,71*4,137*4),radius=4*4,outline='#edb478e6',width=4)
 for a,k in enumerate('门槛'):
  d.text((41*4,(42+a*58)*4),k,anchor='mm',font=font,fill='#ffebcc')
 logo=Image.new('RGBA',(688,320));logo.alpha_composite(title,(0,0))
 logo.alpha_composite(plaque.resize((73,132),Image.Resampling.LANCZOS),(527,78))
 logo.save(T/'title.png')
def srt_time(n):
 m=int(round(n*1000));return f'{m//3600000:02}:{m//60000%60:02}:{m//1000%60:02},{m%1000:03}'
def prepare():
 label()
 origin=read_srt(WD/'声画交片/全片.srt')
 listing=['ffconcat version 1.0'];data=[];subs=[];start=0
 for i,(a,b)in enumerate(cuts):
  for x,y,ll in origin:
   if a<=x<b:
    assert y<=b
    subs.append((x-a+start,y-a+start,ll))
   assert not x<a<y
  for s in SHOTS:
   left=s['start'];right=left+s['dur']
   if not(left<b and right>a):continue
   assert a<=left
   dur=min(b,right)-left
   listing.append("file '../rushes/"+rush(s).name+"'")
   if b<right:listing.append('outpoint '+str(dur))
   listing.append('duration '+str(dur))
   at=left-a+start;data.append(dict(id=s['id'],name=s['name'],start=at,orig=left,dur=dur,full=s['dur']))
  start+=b-a
 assert start==total==sum(u['dur'] for u in data)
 title='劈山 · 门槛'
 for file,body in [('source.ffconcat','\n'.join(listing)+'\n'),('meta.txt',header(title,pts)),('cue.json',json.dumps(data,ensure_ascii=False,indent=1))]:
  (T/file).write_text(body,encoding='utf8')
 (T/'text.ass').write_text(ass(subs),encoding='utf-8-sig')
 (T/'门槛.srt').write_text(''.join(str(i+1)+'\n'+srt_time(a)+' --> '+srt_time(b)+'\n'+'\n'.join(ll)+'\n\n'for i,(a,b,ll)in enumerate(subs)),encoding='utf-8-sig')
 with (T/'门槛·剪辑表.tsv').open('w',newline='',encoding='utf-8-sig')as z:
  w=csv.writer(z,delimiter='\t');w.writerow(['短片入点','短片出点（不含）','全片入点','原镜号','镜名','使用秒数','使用帧数（24）'])
  for l in data:w.writerow([srt_time(l['start']),srt_time(l['start']+l['dur']),srt_time(l['orig']),l['id'],l['name'],l['dur'],l['dur']*24])
 print('short',len(data),len(subs),'cues',[(d['id'],d['start'])for d in data if d['id']in ['0205','0401','1706','1903']],flush=True)
 return data,subs
def fade(n):
 return (.5-.5*np.cos(np.linspace(0,np.pi,n,endpoint=True)))[:,None]
def mix():
 target=np.zeros((total*F,2),dtype=np.float64)
 proof=json.loads((WD/'声画交片/核查/声源核对-待核.json').read_text(encoding='utf8'))['tracks']
 readings={}
 for part in ['环境','配乐','动作','对白']:
  src=Z/'分轨'/(part+'.wav')
  with src.open('rb')as fd:assert hashlib.file_digest(fd,'sha256').hexdigest()==proof[part]
  p=0;variations=[]
  with sf.SoundFile(src)as v:
   assert v.samplerate==F and v.frames==924*F
   for i,(a,b) in enumerate(cuts):
    incoming=i>0;outgoing=i<len(cuts)-1
    length=(b-a)*F;before=after=0
    if part=='环境':
     before=round(.39*F)if incoming else 0
     after=round(.29*F)if outgoing else 0
     ins=round(.68*F)if incoming else 0
     outs=round(.68*F)if outgoing else round(1.08*F)
    if part=='配乐':
     # Never bring material across the gong or the final reply.
     before=0;after=0
     ins=round(.98*F) if incoming else 0
     outs=round((1.24 if outgoing else 2.12)*F)
    if part=='动作':
     # Let the ring of the forging hammer and the flooded sluice die away.
     before=0
     after=round(.22*F)if outgoing and b in (144,218,230,781,853) else 0
     ins=round(.041*F)if incoming else 0;outs=(after+round(.07*F))if outgoing else int(.61*F)
    if part=='对白':
     ins=round(.035*F)if incoming else 0
     outs=round(.05*F) if outgoing else int(.21*F)
    assert before<=p and p+length+after<=len(target)
    v.seek(a*F-before)
    x=v.read(length+before+after,dtype='float64')
    if ins:x[:ins]*=fade(ins)
    if outs:x[-outs:]*=fade(outs)[::-1]
    target[p-before:p+length+after]+=x
    variations.append([p/F,before/F,after/F,ins/F,outs/F])
    p+=length
   assert p==len(target)
  readings[part]=variations
 dur=np.cumsum([b-a for a,b in cuts])
 changes=[20*np.log10(float(abs(target[k*F]-target[k*F-1]).max())+1e-15) for k in dur[:-1]]
 assert np.isfinite(target).all()and np.max(abs(target))<.96
 print('audio',round(np.max(abs(target)),6),'splice delta max',round(max(changes),2),flush=True)
 sf.write(T/'门槛.wav',target,F,subtype='PCM_24')
 (T/'audio-edits.json').write_text(json.dumps(dict(mix=readings,joins=changes),indent=1,ensure_ascii=False),encoding='utf8')
def movie():
 args=['-nostdin','-v','warning','-xerror','-y','-filter_complex_threads','2','-threads','3','-f','concat','-safe','0','-i','source.ffconcat','-i','门槛.wav','-f','ffmetadata','-i','meta.txt','-loop','1','-framerate','24','-t','6.61','-i','title.png']
 graph='[0:v]fps=24,format=yuv420p[p];[3:v]format=rgba,fade=in:st=1.68:d=1.02:alpha=1,fade=out:st=5.24:d=1.05:alpha=1[t];[p][t]overlay=x=154:y=270:eof_action=pass,format=yuv420p,fade=out:st=238.33:d=1.55,ass=text.ass[r]'
 args+=['-filter_complex',graph,'-map','[r]','-map','1:a:0','-map_chapters','2','-map_metadata','2']
 opts=vidopts();opts[opts.index('medium')]='fast'
 args+=opts+soundopts()+['-t',str(total),'-movflags','faststart','门槛.mp4']
 with (T/'film.log').open('wb')as f:sp.run(['ffmpeg',*args],cwd=T,check=True,stderr=f,stdin=sp.DEVNULL)
 x=good(T/'门槛.mp4',240)
 assert len(x['chapters'])==7 and all(float(k['start_time'])==p['start']for k,p in zip(x['chapters'],pts))
 print('film ready',flush=True)
if __name__=='__main__':
 prepare()
 if 'mix' in sys.argv or len(sys.argv)==1:mix()
 if 'movie'in sys.argv or len(sys.argv)==1:movie()

