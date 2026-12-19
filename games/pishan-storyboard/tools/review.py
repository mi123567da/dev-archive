import sys,os
from pathlib import Path
from PIL import Image,ImageDraw
import io
from ink import *
sys.path.insert(0,str(WD/'.deps'))
import resvg_py
def snap(body,w=720):
 src=svg(body);pic=resvg_py.svg_to_bytes(svg_string=src,skip_system_fonts=True,width=w)
 return Image.open(io.BytesIO(pic)).convert('RGB')
def sheet(items,fn,cols=3,w=448):
 h=round(w*.5625)
 m=Image.new("RGB",(cols*w,((len(items)+cols-1)//cols)*(h+22)),'#08131c')
 draw=ImageDraw.Draw(m)
 for i,(lab,image) in enumerate(items):
  x=i%cols*w;y=i//cols*(h+22)
  if isinstance(image,str):image=snap(image,w)
  if image.width!=w:image=image.resize((w,h))
  m.paste(image,(x,y));draw.text((x+10,y+h+3),lab,fill='#efce98')
 m.save(fn,quality=94)
def select(act,u):
 s=next(x for x in SHOTS if x['act']==act)
 D.set(s,s['dur']*u)
if __name__=='__main__':
 from doors import *
 items=[]
 for a in ['retreat','block']:
  for f in (.02,.32,.53,.93):
   select(a,f);items.append((a+' '+str(f),set_door()))
 sheet(items,'doors.jpg',2,635)
 select('tremble',.3);sheet([('hand',door_hand())]+[(r,land('dawn')+bust(r,640,402,6.1)) for r in 'CFMYWXQAB'], 'heads.jpg',3,390)

