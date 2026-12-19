from PIL import Image,ImageDraw
from pathlib import Path
im=Image.open(r'inputs/map-reference.png')
out=Path(r'generatedpreviews/painted-trace');out.mkdir(parents=True,exist_ok=True)
for name,box in [('upper-west',(0,90,600,540)),('upper-center',(580,80,1170,580)),('upper-east',(1090,120,1672,590)),('under-west',(0,580,850,941)),('under-east',(800,570,1672,941))]:
 c=im.crop(box).resize(((box[2]-box[0])*2,(box[3]-box[1])*2))
 d=ImageDraw.Draw(c)
 for x in range(((box[0]+49)//50)*50,box[2],50):
  xx=(x-box[0])*2;d.line((xx,0,xx,c.height),fill=(40,130,150),width=1);d.text((xx+2,2),str(x),fill=(255,255,80))
 for y in range(((box[1]+49)//50)*50,box[3],50):
  yy=(y-box[1])*2;d.line((0,yy,c.width,yy),fill=(40,130,150),width=1);d.text((2,yy+2),str(y),fill=(255,255,80))
 c.save(out/(name+'.png'))
