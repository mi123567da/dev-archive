from PIL import Image,ImageDraw
box=(1250,385,1460,515);im=Image.open(r'assets/map/painted-reference/huashan_reference.png').crop(box).resize((1050,650));d=ImageDraw.Draw(im)
for x in range(1250,1460,10):
 xx=(x-1250)*5;d.line((xx,0,xx,650),fill=(30,170,190));d.text((xx+2,2),str(x),fill='yellow')
for y in range(390,515,10):
 yy=(y-385)*5;d.line((0,yy,1050,yy),fill=(30,170,190));d.text((2,yy+2),str(y),fill='yellow')
im.save(r'generatedpreviews/painted-trace/east-middle-stairs-grid.png')
