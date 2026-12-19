from prints import *
import cv2,numpy as np
PART=TMP/'tiles';PART.mkdir(exist_ok=True)
sets={'A02':[0,1.85,3.75,5.45,7.95],'B03':[0,1.85,3.75,5.45,7.95],'A01':[4.5],'B01':[2.2],'B02':[4.3],
'1706':[.28,2.72,4.25,4.5,7.7],
'1707':[5.1],'0501':[2.95],'0401':[2.79],'0205':[0,1.85,3.75,5.45,7.95],'1903':[0,1.85,3.75,5.45,7.95],
'1904':[2.97],'1914':[.55,4.15,5.35,7.45],'1908':[7.35],
'1708':[5.67],'1001':[4.88],'1003':[6.76],'1006':[6.2],'1704':[1.21],'1902':[1.7],'1901':[3.66],'1204':[2.52],'1203':[4.05],'0402':[1.52],'0206':[2.33]}
def tile(k,n=0):return PART/(k+'_'+str(n)+'.jpg')
def make():
 for k,ts in sets.items():
  if k.isdigit():f=next((WD/'rushes').glob(k+'-*.mp4'))
  else:f=next((OUT/'两道门'/'Flow原片').rglob(k+'.mp4'))
  stream=cv2.VideoCapture(str(f),cv2.CAP_FFMPEG,[cv2.CAP_PROP_N_THREADS,2])
  assert stream.isOpened()
  fps=stream.get(cv2.CAP_PROP_FPS)
  for n,t in enumerate(ts):
   frame=min(int(stream.get(cv2.CAP_PROP_FRAME_COUNT))-1,round(t*fps))
   stream.set(cv2.CAP_PROP_POS_FRAMES,frame)
   ok,x=stream.read();assert ok
   if x.shape[1]>1080:x=cv2.resize(x,(1024,576),interpolation=cv2.INTER_AREA)
   cv2.imencode('.jpg',x,[cv2.IMWRITE_JPEG_QUALITY,94])[1].tofile(tile(k,n))
  stream.release()
 print('frames',len(list(PART.glob('*.jpg'))))
if __name__=='__main__':make()

