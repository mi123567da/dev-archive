from PIL import Image,ImageDraw
im0=Image.open(r'assets/map/painted-reference/huashan_reference.png')
for name,box in [('central-stairs-grid',(900,315,1100,470)),('under-main-stairs-grid',(1050,680,1340,840)),('under-east-stairs-grid',(1500,650,1672,785))]:
 im=im0.crop(box).resize(((box[2]-box[0])*5,(box[3]-box[1])*5));d=ImageDraw.Draw(im)
 for x in range(((box[0]+9)//10)*10,box[2],10):
  xx=(x-box[0])*5;d.line((xx,0,xx,im.height),fill=(30,170,190));d.text((xx+2,2),str(x),fill='yellow')
 for y in range(((box[1]+9)//10)*10,box[3],10):
  yy=(y-box[1])*5;d.line((0,yy,im.width,yy),fill=(30,170,190));d.text((2,yy+2),str(y),fill='yellow')
 im.save(r'generatedpreviews/painted-trace/'+name+'.png')
