from PIL import Image,ImageDraw,ImageFont
from pathlib import Path
R=Path('res');S=1080
bg=Image.new('RGB',(S,S));d=ImageDraw.Draw(bg)
for y in range(S):
 t=y/S;d.line((0,y,S,y),fill=(int(93-43*t),int(112-62*t),int(253-65*t)))
fg=Image.new('RGBA',bg.size);d=ImageDraw.Draw(fg);font=ImageFont.truetype('C:/Windows/Fonts/segoeuib.ttf',195)
for i in range(4):
 x=282+(i%2)*271;y=282+(i//2)*271
 d.rounded_rectangle((x,y+10,x+245,y+255),54,fill='#25267683');d.rounded_rectangle((x,y,x+245,y+245),54,fill='#68F4C0' if i==3 else '#F8FAFF')
 if i<3:
  s=str(i+1);l,t,r,b=d.textbbox((0,0),s,font=font);d.text((x+123-(l+r)/2,y+122-(t+b)/2),s,font=font,fill='#3539A9')
 else:
  pts=[(x+56,y+123),(x+102,y+169),(x+189,y+77)];d.line(pts,fill='#103C51',width=37,joint='curve')
  for a,b in pts:d.ellipse((a-18,b-18,a+18,b+18),fill='#103C51')
def save(im,path,size):
 p=R/path;p.parent.mkdir(exist_ok=True,parents=True);im.resize((size,size),Image.Resampling.LANCZOS).save(p)
save(bg,'drawable-nodpi/duel_bg.png',432);save(fg,'drawable-nodpi/duel_fg.png',432)
legacy=bg.convert('RGBA');legacy.alpha_composite(fg);legacy=legacy.crop((120,120,960,960));mask=Image.new('L',legacy.size);ImageDraw.Draw(mask).rounded_rectangle((0,0,839,839),184,255);legacy.putalpha(mask)
for dpi,size in [('mdpi',48),('hdpi',72),('xhdpi',96),('xxhdpi',144),('xxxhdpi',192)]:save(legacy,f'mipmap-{dpi}/duel.png',size)
p=R/'mipmap-anydpi-v26/duel.xml';p.parent.mkdir(exist_ok=True);p.write_text('<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android"><background android:drawable="@drawable/duel_bg"/><foreground android:drawable="@drawable/duel_fg"/></adaptive-icon>')
