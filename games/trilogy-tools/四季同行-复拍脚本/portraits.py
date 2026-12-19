"""复查14.1 版成片首镜，每帧四角色均与透明 PNG 对位比色。"""
from pathlib import Path
import json,sys,subprocess,hashlib,os
os.environ['OPENBLAS_NUM_THREADS']='1';os.environ['OMP_NUM_THREADS']='1'
import numpy as np
from PIL import Image
root=Path(__file__).resolve().parent
work=Path(sys.argv[1]).resolve(strict=True) if len(sys.argv)>1 else root
def read(p):return json.loads((work/p).read_text('utf8'))
def sha(p):return hashlib.sha256(p.read_bytes()).hexdigest()
role=('shade','bloom','gale','blade')
meta=read('frames/roster/meta.json')
edit=read('edit.json')
verified=read('verified.json')
v=work/edit['filename']
assert verified['sha256']==sha(v) and edit['total']==verified['decoded']==900
assert len(meta['portraits'])==144
head=edit['timeline'][0]
assert head['preRoll']==6 and head['length']==138
base=work/'copy/app/public/assets/roster'
source={}
for r in role:
 f=base/(r+'.png')
 assert sha(f)==verified['roster']['portraits'][r]
 with Image.open(f) as im:
  assert im.size==(512,1024)
  source[r]=np.asarray(im.convert('RGBA'))
def samples(card,frame,ref):
 x,y,w,h=card['rect']
 a,b,c,d=card['card']
 xx=np.arange(round(max(x,a+2)),round(min(x+w,a+c-2)),3)
 yy=np.arange(round(max(y,b+2)),round(min(y+h,b+d-2)),3)
 xx,yy=np.meshgrid(xx,yy)
 I=((xx+.5-x)*512/w).astype(int).clip(0,511)
 J=((yy+.5-y)*1024/h).astype(int).clip(0,1023)
 src=source[card['role']][J,I]
 mask=src[:,:,3]>=250
 raw=ref[yy,xx][mask].astype(np.float32)
 orig=src[mask,:3].astype(np.float32)
 found=frame[yy,xx][mask].astype(np.float32)
 u=orig.mean(1);v=found.mean(1);u-=u.mean();v-=v.mean()
 similarity=float(np.mean(u*v)/(u.std()*v.std()))
 assert len(found)>450 and similarity>.70,(card['role'],len(found),similarity)
 err=float(np.abs(raw-found).mean())
 assert err<13,(card['role'],err)
 return [len(found),round(similarity,5),round(err,4)]
cmd=['ffmpeg','-nostdin','-v','error','-xerror','-threads','1','-i',str(v),'-map','0:v:0','-filter_threads','1','-frames:v','138','-pix_fmt','rgb24','-fps_mode','passthrough','-f','rawvideo','pipe:1']
dec=subprocess.Popen(cmd,stdout=subprocess.PIPE,creationflags=getattr(subprocess,'CREATE_NO_WINDOW',0)|getattr(subprocess,'BELOW_NORMAL_PRIORITY_CLASS',0))
out=[]
try:
 for i in range(head['length']):
  n=i+head['preRoll'];cards=meta['portraits'][n]
  frame=np.frombuffer(dec.stdout.read(1280*720*3),np.uint8).reshape(720,1280,3)
  with Image.open(work/'frames/roster'/f'{n:04d}.png') as ref:rgb=np.asarray(ref.convert('RGB'))
  out.append({r:samples(c,frame,rgb) for r,c in zip(role,cards,strict=True)})
 assert dec.stdout.read(1)==b'' and dec.wait()==0
finally:
 if dec.poll() is None:dec.kill();dec.wait()
report={'frameCount':len(out),'checkedCards':len(out)*4,'sha256':sha(v),'stats':{},'rows':out}
for r in role:
 data=[o[r] for o in out]
 report['stats'][r]={'minSamples':min(d[0] for d in data),'minLumaCorrelation':min(d[1] for d in data),'maxMeanError':max(d[2] for d in data)}
print('PASS',report['checkedCards'],report['stats'])
(work/'portraits-verified.json').write_text(json.dumps(report,ensure_ascii=False,indent=1),encoding='utf8')