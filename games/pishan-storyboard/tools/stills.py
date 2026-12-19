"""Extract referenced exposure on original 12fps. Produce SVG and original 16:9 colour proofs from independent renderers."""
from ink import *
from render import frame
from PIL import Image,ImageDraw
import cv2, numpy as np
from collections import Counter
from concurrent.futures import ProcessPoolExecutor
import sys,io
sys.path.insert(0,str(WD/'.deps'))
import resvg_py
cv2.setNumThreads(1)
M={
1:[4.22,2.64,2.61,5.15,3.8,4.48,3.1,2.38],
2:[4.85,4.21,4.88,3.3,7.35,1.13],
3:[4.6,3.4,3.49,5.21,4.19,2.7,1.39],
4:[4.87,3.5,2.62,3.68,2.2,3.5,4.67],
5:[2.45,2.51,3.5,3.31,4.49],
6:[4.55,3.3,4.61,3.48,4.71],
7:[3.28,3.79,3.9,6.2,4.8,3.2],
8:[2.55,3.12,3,4.27,3.71,3.13],
9:[3.64,3.41,3.56,4.11,5.62,4.44],
10:[3.47,2.83,5.82,5.36,4.62,4.83],
11:[5.24,3.77,5.9,5.41,5.2],
12:[3.75,3.01,4.05,2.76,3.45,5.1],
13:[3.92,4.27,5.66,3.3,4.4,3.69],
14:[3.77,4.24,3.97,4.89,4.2,4.2,4.14],
15:[3.18,5,2.9,3.55,4.05],
16:[3.66,3.54,3.3,4.73,3.96,3.83,4.5],
17:[4.3,4.34,5.5,1.17,4.34,3.24,5.95,5.23,6.21],
18:[3.94,3.7,6.38,3.93,4.75],
19:[2.91,4.25,6.24,1.12,4.1,3.7,4.81,3.63,4.97,2.39,4.81,4.51,5.97,5.23]
}
def timing(sh):
 act=sh['act'];q=M[sh['ch']][int(sh['id'][-2:])-1];assert q<sh['dur']
 return int(q*12)
def keyfile(sh):return WD/'rushes'/(sh['id']+'-'+sh['act']+'.mp4')
def comp(a,w=384):
 return cv2.resize(a,(w,w*9//16),interpolation=cv2.INTER_AREA)
def proof(sh):
 ind=timing(sh);nm=sh['id'];t=(ind+.5)/12;f=OUT/'构图';ck=WD/'stills'
 src=frame(sh,t)
 (f/(nm+'.svg')).write_text(src,encoding='utf8')
 target=keyfile(sh)
 vid=cv2.VideoCapture(str(target),cv2.CAP_FFMPEG,[cv2.CAP_PROP_N_THREADS,2])
 assert vid.isOpened()
 n=int(vid.get(cv2.CAP_PROP_FRAME_COUNT))
 assert n==12*sh['dur']
 dup=0;prev=None;maxdup=0;dim=[];contrast=[];dist=[];frlist=[];md=0
 for i in range(n):
  ok,im=vid.read();assert ok
  if i==ind:
   rgb=comp(im,1280)
   Image.fromarray(rgb[:,:,::-1]).save(f/(nm+'.jpg'),quality=94,subsampling=0,optimize=True)
   actual=comp(im)
  if i in [2,ind,n-3]:frlist.append(comp(im,288))
  x=comp(im,160).astype('float32')
  dim.append(float(x.mean()));contrast.append(float(x.std()))
  if i:
   ma=float(np.mean(abs(prev-x)))
   dist.append(ma)
   dup=dup+1 if ma<.03 else 0;maxdup=max(maxdup,dup)
   md=max(md,ma)
  prev=x
 vid.release()
 assert len(frlist)==3
 cv2.imencode('.jpg',np.hstack(frlist),[1,94])[1].tofile(ck/(nm+'.jpg'))
 rgba=resvg_py.svg_to_bytes(svg_string=src,skip_system_fonts=True,width=768)
 expected=comp(cv2.imdecode(np.frombuffer(rgba,np.uint8),1))
 def err(a,b):return round(float(abs(a.astype('float32')-b).mean()),3)
 mae=err(expected,actual);rgbmae=err(expected,actual[:,:,::-1])
 if mae>3:cv2.imencode('.jpg',np.hstack([expected,actual,cv2.absdiff(expected,actual)*2]))[1].tofile(ck/(nm+'-delta.jpg'))
 return dict(id=nm,sec=round(t,5),ind=ind,frames=n,mae=mae,swapped=rgbmae,static=maxdup,low=round(min(dim),2),high=round(max(dim),2),contrast=round(min(contrast),2),med_motion=round(float(np.median(dist)),3),high_motion=round(md,3))
def photos(a):
 src=OUT/'参考图'/a;im=Image.open(src);w,h=im.size
 im=im.convert('RGB');im.thumbnail((864,600),Image.Resampling.LANCZOS);im.save(OUT/'预览'/(a.stem+'.jpg'),quality=90,subsampling=0,optimize=True)
 return [a.stem,w,h]
def contact(records):
 images=[Image.open(OUT/'构图'/(r['id']+'.jpg')) for r in records]
 for k in range(0,len(records),24):
  count=min(24,len(records)-k);w=326;h=183
  out=Image.new('RGB',(4*w,((count+3)//4)*(h+19)),'#0b1823');pen=ImageDraw.Draw(out)
  for i,(im,r,sh) in enumerate(zip(images[k:k+count],records[k:k+count],SHOTS[k:k+count])):
   x=i%4*w;y=i//4*(h+19)
   out.paste(im.resize((w,h),Image.Resampling.LANCZOS),(x,y));pen.text((x+6,y+h+2),r['id']+'  '+sh['act']+'  '+str(r['ind']),fill='#eed9ac')
  out.save(WD/'stills'/('all'+str(k//24)+'.jpg'),quality=92)
 for im in images:im.close()
if __name__=='__main__':
 for d in [WD/'stills',OUT/'构图',OUT/'预览'] :d.mkdir(exist_ok=True)
 chosen=[s for s in SHOTS if not sys.argv[1:] or s['id'] in sys.argv[1:] or s['act'] in sys.argv[1:]]
 with ProcessPoolExecutor(3) as pool:
  if not sys.argv[1:]:
   refs=list(pool.map(photos,sorted((OUT/'参考图').glob('*.png'))))
   print(len(refs),Counter((x[1],x[2]) for x in refs),flush=True)
   (WD/'stills'/'sizes.json').write_text(json.dumps(refs))
  p=WD/'stills'/'results.json'
  prev=json.loads(p.read_text()) if p.exists() else []
  rows={x['id']:x for x in prev}
  for i,r in enumerate(pool.map(proof,chosen)):
   rows[r['id']]=r
   if i%10==9:print(i+1,r,flush=True)
  results=[rows[k] for k in sorted(rows)]
  p.write_text(json.dumps(results,indent=1))
 if len(results)==len(SHOTS):
  contact(results)
  print('MAE',round(sum(r['mae'] for r in results)/len(results),2),'frozen, dark, colour or changed',[(r['id'],r['mae'],r['static'],r['low']) for r in results if r['static']>10 or r['mae']>3 or r['low']<12 or r['mae']>=r['swapped']])

