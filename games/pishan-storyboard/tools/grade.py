import cv2,sys
from PIL import Image,ImageDraw
from pathlib import Path
def sheet(clip,stem,frames=[0,18,36,54,72,90,108,126,144,162,180,191],w=418,cols=3):
 v=cv2.VideoCapture(str(clip))
 assert v.isOpened(),str(clip)
 h=round(w*9/16);fps=v.get(cv2.CAP_PROP_FPS)
 im=Image.new('RGB',(cols*w,(h+18)*((len(frames)+cols-1)//cols)),(10,18,25))
 d=ImageDraw.Draw(im)
 for i in range(max(frames)+1):
  ok,arr=v.read()
  if not ok:break
  if i not in frames:continue
  k=frames.index(i)
  m=Image.fromarray(cv2.cvtColor(cv2.resize(arr,(w,h),interpolation=cv2.INTER_AREA),cv2.COLOR_BGR2RGB))
  x=w*(k%cols);y=(k//cols)*(h+18)
  im.paste(m,(x,y));d.text((x+9,y+h),f'{stem}  {i/fps:06.2f} s   /   f{i:03d}',fill='#efd09c')
 v.release()
 im.save(str(stem)+'.jpg',quality=90)
if __name__=='__main__':
 for x in sys.argv[1:]:
  f=next(Path('flow').glob(x+'*.mp4'))
  sheet(f,x)

