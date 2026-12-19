from PIL import Image,ImageDraw
im=Image.open(r'assets/map/painted-reference/huashan_reference.png').crop((840,435,1000,525)).resize((1280,720));d=ImageDraw.Draw(im)
for x in range(840,1000,10):
 xx=(x-840)*8;d.line((xx,0,xx,720),fill=(30,170,190),width=1);d.text((xx+2,3),str(x),fill='yellow')
for y in range(440,525,10):
 yy=(y-435)*8;d.line((0,yy,1280,yy),fill=(30,170,190),width=1);d.text((2,yy+3),str(y),fill='yellow')
im.save(r'generatedpreviews/painted-trace/stair-junction-grid.png')
