import os
from PIL import Image,ImageDraw,ImageFont
import numpy as np,subprocess as sp,json,sys,itertools,functools
from math import *
cache=functools.lru_cache(None)
A='#60ead7';B='#ffbf67';W='#eff6ff';M='#a4bfd7';P='#98a7ff';D='#25455e'
Y,X=np.mgrid[:720,:1280];v=np.exp(-((X-840)**2+(Y-335)**2)/190000)
bg=Image.fromarray(np.uint8(np.stack([8+7*v,19+22*v,37+30*v],2)))
d=ImageDraw.Draw(bg)
for x in range(30,1280,32):
 for y in range(95,610,32):d.point((x,y),'#35516b')
d.line((60,78,1220,78),D,2);d.rectangle((0,620,1280,720),'#061020')
@cache
def label(s,n,c,b):
 f=ImageFont.truetype(os.environ['SystemRoot'] + '/Fonts/msyh'+('bd' if b else '')+'.ttc',n)
 if any(q in s for q in '⁺⁻⁹'):f=ImageFont.truetype(os.environ['SystemRoot'] + '/Fonts/segoeui.ttf',n)
 x,y,r,h=f.getbbox(s);a=Image.new('RGBA',(r-x+4,h-y+4));ImageDraw.Draw(a).text((2-x,2-y),s,font=f,fill=c);return a
def tx(x,y,s,n=29,c=W,b=False,center=False):
 a=label(s,n,c,b);im.paste(a,(round(x-a.width/2 if center else x),round(y-a.height/2)),a)
def mid(x,y,*args):tx(x,y,*args,center=True)
def line(points,c=D,w=2):d.line(points,fill=c,width=w,joint='curve')
def dot(x,y,r,c):d.ellipse((x-r,y-r,x+r,y+r),fill=c)
def arr(x,y,u,v,c=A,w=3):
 line([(x,y),(u,v)],c,w);a=atan2(v-y,u-x)
 d.polygon([(u,v)]+[(u-14*cos(a+i),v-14*sin(a+i)) for i in (-.43,.43)],c)
@cache
def ball(r,c):
 y,x=np.mgrid[-r:r+1,-r:r+1]/r;z=np.sqrt(np.maximum(0,1-x*x-y*y));l=np.maximum(0,.78*z-.4*x-.48*y)
 base=np.array(bytes_to_rgb(c))
 rgb=base*(.38+.62*l[:,:,None])+120*l[:,:,None]**23
 return Image.fromarray(np.clip(np.dstack((rgb,255*np.clip((1-np.hypot(x,y))*r,0,1))),0,255).astype('uint8'))
def bytes_to_rgb(c):return list(bytes.fromhex(c[1:]))
def orb(x,y,r,c):
 r=round(r);a=ball(r,c);im.paste(a,(round(x-r),round(y-r)),a)
def crystal(cx,cy,h,k=1,near=False):
 a=.44+t*.24;b=.36+.1*sin(t*.7);pts={}
 for x,y,z in itertools.product(range(-k,k+1),repeat=3):
  if near and abs(x)+abs(y)+abs(z)>1:continue
  u=x*cos(a)-z*sin(a);v=x*sin(a)+z*cos(a)
  pts[x,y,z]=(cx+h*u,cy+h*(y*cos(b)-v*sin(b)),v*cos(b)+y*sin(b))
 for p,(x,y,z) in pts.items():
  for i in range(3):
   q=list(p);q[i]+=1
   if tuple(q) in pts:line([(x,y),pts[tuple(q)][:2]],'#497897',3)
 for p,(x,y,z) in sorted(pts.items(),key=lambda v:v[1][2]):
  f=sum(p)%2;orb(x,y,h*(.29 if f else .205)*(1+.05*z),A if f else P)
def spots(x,y,h,rot=0):
 d.rounded_rectangle((x-h,y-h,x+h,y+h),14,'#061120',D,2)
 for i,j in itertools.product(range(-5,6),repeat=2):
  r=hypot(i,j)
  if not 0<r<5.3:continue
  l=h*.158*(1+.005*r*r);a=x+l*(i*cos(rot)-j*sin(rot));b=y+l*(j*cos(rot)+i*sin(rot))
  z=(.5+.5*cos(i*i*2+j*j*3+rot*9))*(1-r*.08)
  if 73.125<=t<93.5 and z<.16:continue
  dot(a,b,3+9*z,'#103547');dot(a,b,1+6*z,A if z<.5 else W)
 d.ellipse((x-9,y-9,x+9,y+9),outline=M,width=2)
def legend(x,y):
 orb(x,y,15,P);tx(x+24,y,'Na⁺',26);orb(x+131,y,19,A);tx(x+160,y,'Cl⁻',26)
def wave(x,y,L,amp,waveLength,c,phase=0):
 line([(x+i,y-amp*sin(2*pi*i/waveLength-4*t+phase)) for i in range(0,L,2)],c,4)
def note(x,y,s,val,col=A):
 tx(x,y,s,25,M);tx(x,y+59,val,38,col,True)
def bragg():
 for y in (315,465):
  line([(76,y),(760,y)],'#527896',2)
  for x in range(120,760,75):orb(x,y,13,P)
 for y,c in [(315,A),(465,B)]:
  for sign in [-1,1]:
   X=420+sign*335;Y=y-335/sqrt(3)
   line([(420,y),(X,Y)],c,3)
   for k in range(4):
    r=335*((k/4+sign*t*.35)%1);dot(420+sign*r,y-r/sqrt(3),5,W)
  arr(420+255,y-255/sqrt(3),420+288,y-288/sqrt(3),c)
 d.arc((342,237,498,393),180,210,W,3);mid(323,287,'θ',25)
 for s in [-1,1]:
  x=420+s*150*sqrt(3)/4;y=427.5
  line([(420,315),(x,y)],M,2)
  if j>0:line([(x,y),(420,465)],'#ffdf58',9);dot(x,y,5,W)
 arr(730,390,730,315,M);arr(730,390,730,465,M);tx(746,390,'d',26)
 mid(420,550,'相邻晶面上的两束散射波',26,M)
ts=json.load(open('time.json'));N=ts[-1][-1]
titles=['从一粒盐开始','波长与粒子间距','散射与干涉','布拉格定律','单晶衍射实验','课堂推算','从强度到结构','回到食盐晶体']
def frame(i):
 global im,d,t,j
 im=bg.copy();d=ImageDraw.Draw(im);t=i/24
 g,j,s,a,b=next(r for r in ts if r[3]<=i<r[4]);u=(i-a)/(b-a)
 tx(60,41,'高中化学    /    物质结构与性质',22,A,True);tx(955,41,'%02d   /   08     %s'%(g+1,titles[g]),21,M)
 line([(0,620),(1280*i/N,620)],A,4);mid(640,670,s,32 if len(s)<34 else 29,W,True)
 if g==0:
  tx(74,193,'晶体结构  ·  实验探究',25,B)
  tx(70,282,'X 射线衍射法',65,W,True);tx(70,370,'测定晶体结构的原理',52,A,True)
  tx(75,492,'怎样看清食盐中的离子排列？' if not j else '一个亮点，代表一个原子吗？',30)
  if not j:crystal(942,320,100);legend(841,549)
  else:spots(940,324,198,.04*sin(t));mid(940,560,'单晶衍射图（示意）',23,M)
 elif g==1:
  crystal(312,315,60,2);legend(208,565)
  tx(632,145,'为什么选用 X 射线？',42,W,True)
  note(634,233,'相邻粒子间距','约零点几纳米')
  if j>=2:tx(634,382,'可见光    数百 nm',28,B);wave(635,438,510,26,490,B)
  if j>=3:tx(634,504,'X 射线    约 0.1 nm',28,A);wave(635,560,510,20,56,A)
  if j>=2:tx(989,382,'波形未按比例绘制',19,M)
  if j<2:tx(634,405,'1 nm = 10⁻⁹ m',30,M)
 elif g==2:
  if j==0:
   tx(70,142,'电子散射 X 射线',40,W,True);wave(80,363,373,31,81,A);arr(85,416,436,416,A);tx(118,470,'入射波',26,A)
   for x,y in [(565,363),(780,255),(840,459)]:
    for k in range(4):
     r=(t*65+45*k)%180;d.ellipse((x-r,y-r,x+r,y+r),outline='#48849a',width=2)
    orb(x,y,18,B)
   tx(1010,334,'散射波',26,B)
  else:
   for q,x in enumerate([80,695]):
    c=[A,B][q];mid(x+245,148,['同相叠加','反相叠加'][q],36,c,True)
    for k,y in enumerate([240,349,502]):
     line([(x,y),(x+485,y)],D)
     wave(x,y,486,[31,31,62 if not q else 0][k],153,[P,A,c][k],pi*q*(k==1))
    mid(x+242,295,'+',25,M);mid(x+242,407,'=',25,M)
    mid(x+242,588,['振幅增大','等振幅时完全抵消'][q],24,c)
    if j==q+2:line([(x+100,183),(x+385,183)],c,4)
 elif g==3:
  bragg();tx(830,163,'布拉格定律',40,W,True)
  tx(830,258,'2d sin θ = nλ',43,A,True)
  for k,z in enumerate(['d     晶面间距','θ     入射线与晶面的夹角','λ     X 射线波长','n     正整数  1、2、3 …']):tx(834,346+k*57,z,25,B if k==1 and j==3 else M)
  if j>=1:mid(408,594,'黄色两段之和  =  2d sin θ',23,B)
 elif g==4:
  tx(70,143,'转动单晶，记录衍射斑点',39,W,True)
  d.rounded_rectangle((83,304,213,392),18,D);mid(148,348,'射线源',26)
  arr(215,348,446,348,A,5)
  for k in range(5):dot(220+210*((t*.6+k/5)%1),348,5,W)
  for k in range(-2,3):
   if k:arr(515,348,804,348+75*k+21*sin(t+k),B,2)
  crystal(483,348,52);mid(485,509,'单晶',26,A)
  spots(1012,344,184,.32*sin(.7*t));mid(1010,570,'探测器正视图（示意）',23,M)
 elif g==5:
  spots(303,338,202,.12);mid(303,578,'斑点位置  →  衍射方向（示意）',26,A)
  tx(612,157,'晶面间距有多大？',40,W,True);tx(614,245,'2d sin θ = nλ',42,A,True)
  if j>=1:tx(614,329,'λ = 0.10 nm       θ = 30°',31)
  if j>=2:tx(614,406,'n = 1',31)
  if j==2:tx(614,508,'d = ？',49,B,True)
  if j==3:tx(614,477,'2 × d × 0.5 = 0.10 nm',31,M);tx(614,554,'d = 0.10 nm',41,B,True)
 elif g==6:
  spots(294,331,192,.02*sin(t));mid(294,564,'衍射强度（示意）',26,A)
  if j==0:note(600,265,'观察亮点','为什么有的亮，有的暗？')
  elif j<3:
   crystal(883,323,103);mid(880,558,'NaCl 晶胞模型',27,A)
  else:
   arr(531,332,731,332,B);mid(634,279,'结合相位',25,B)
   for l,m in itertools.product(range(3),repeat=2):
    x=824+l*139;y=184+m*139
    for k in range(5):
     r=(54-10*k)*(1 if (l+m)%2 else .68)+1.8*sin(t*3)
     d.ellipse((x-r,y-r,x+r,y+r),outline=['#24516a','#29778d','#42afbb',A,W][k],width=3)
   mid(961,564,'电子密度截面（示意）',26,A)
 else:
  crystal(931,318,151 if j==2 else 95,1,j==2);legend(825,567)
  tx(71,157,'氯化钠晶体',40,W,True)
  if j<2:note(75,257,'电子密度分布','推断离子位置');note(75,429,'检验结构模型','比较计算与实测强度',B)
  elif j==2:note(75,258,'每个钠离子最近邻的氯离子','共 6 个');tx(75,460,'上、下、左、右、前、后',30,M)
  else:
   tx(72,251,'一个亮点 ≠ 一个原子',39,B,True)
   for k,z in enumerate(['位置   →   晶面间距','强度   →   晶胞内的排列信息','综合分析   →   三维结构模型']):tx(75,354+72*k,z,31,A if k==2 else W)
 return im
if 'preview' in sys.argv:
 sheet=Image.new('RGB',(1440,1080))
 for k,r in enumerate([0,2,6,7,10,14,17,22,26,28,29,31]):
  a,b=ts[r][-2:];sheet.paste(frame((a+b)//2).resize((480,270)),(480*(k%3),270*(k//3)))
 sheet.save('preview.png')
else:
 proc=sp.Popen(['ffmpeg','-loglevel','error','-y','-f','rawvideo','-pixel_format','rgb24','-video_size','1280x720','-framerate','24','-i','-','-i','voice.wav','-c:v','libx264','-preset','veryfast','-threads','6','-crf','16','-pix_fmt','yuv420p','-af','volume=1','-c:a','aac','-b:a','128k','-movflags','+faststart','../X射线衍射法测定晶体结构的原理.mp4'],stdin=sp.PIPE)
 for i in range(N):proc.stdin.write(frame(i).tobytes())
 proc.stdin.close();sys.exit(proc.wait())
