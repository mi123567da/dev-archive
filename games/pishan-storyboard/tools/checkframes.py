from ink import *
import cv2,sys
from PIL import Image,ImageDraw
def frames(p,times,w=480):
 im=[]
 cap=cv2.VideoCapture(str(p),cv2.CAP_FFMPEG,[cv2.CAP_PROP_N_THREADS,2]);assert cap.isOpened(),str(p)
 for t in times:
  cap.set(cv2.CAP_PROP_POS_FRAMES,round(t*cap.get(cv2.CAP_PROP_FPS)))
  ok,a=cap.read();assert ok,t
  im.append((p.name+'  '+str(t),Image.fromarray(cv2.resize(a,(w,round(w*9/16)),interpolation=cv2.INTER_AREA)[:,:,::-1])))
 cap.release()
 return im
def show(inputs,save='cuts',w=480,cols=2,ids=False):
 h=round(w*9/16);lst=[]
 for f,t in inputs:
  lst+=frames(f,t,w)
 total=Image.new('RGB',(w*cols,(h+int(ids)*21)*((len(lst)+cols-1)//cols)),'#11212a');dr=ImageDraw.Draw(total)
 for j,(nm,im) in enumerate(lst):
  x=j%cols*w;y=j//cols*(h+int(ids)*21);total.paste(im,(x,y))
  if ids:dr.text((x+10,y+h+3),nm,fill='#e6bb77')
 total.save(WD/(save+'.jpg'),quality=95,subsampling=0)
if __name__=='__main__':
 lst=[]
 for a in sys.argv[1:]:
  if not a.startswith('@'):
   f,*times=a.split(':')
   if len(f)==2:p=OUT/'分章'/(f+'.mp4')
   elif len(f)==4 and f.isnumeric():p=next((WD/'rushes').glob(f+'-*.mp4'))
   elif f=='film':p=OUT/'劈山.mp4'
   elif (WD/'flow'/(f+'.mp4')).is_file():p=WD/'flow'/(f+'.mp4')
   else:p=OUT/(f+'.mp4')
   lst.append((p,list(map(float,times))))
 s=(sys.argv[-1][1:].split(',') if sys.argv[-1].startswith('@') else ['560','2','cuts'])
 show(lst,s[2],int(s[0]),int(s[1]))

