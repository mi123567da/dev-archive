from pathlib import Path
s=Path('../制作/render.py').read_text(encoding='utf-8-sig')
def between(a,b,new):
 global s
 i=s.index(a); k=s.index(b,i)
 s=s[:i]+new+s[k:]
between('Y,X=', '@cache\ndef label', '''S=1.5
def scale(v):return int(round(S*v))
def box(x):return tuple(scale(v) for v in x)
class Draw:
 def __init__(self,p): self.p=ImageDraw.Draw(p)
 def line(self,pts,fill,width=1,joint=None):
  self.p.line([box(v) for v in pts],fill,width=scale(width),joint=joint)
 def arc(self,b,u,v,c,w):self.p.arc(box(b),u,v,c,scale(w))
 def polygon(self,pts,c):self.p.polygon([box(v) for v in pts],c)
 def rounded_rectangle(self,b,r,c,o=None,w=1):self.p.rounded_rectangle(box(b),scale(r),c,o,scale(w))
 def ellipse(self,b,fill=None,outline=None,width=1):self.p.ellipse(box(b),fill,outline,scale(width))
Y,X=np.ogrid[:1080,:1920];v=np.exp(-((X/S-840)**2+(Y/S-335)**2)/190000)
bg=Image.fromarray(np.uint8(np.stack([8+7*v,19+22*v,37+30*v],2)))
d=ImageDraw.Draw(bg)
for x in range(30,1280,32):
 for y in range(95,610,32):d.point(box((x,y)),'#35516b')
d.line(box((60,78,1220,78)),D,2);d.rectangle(box((0,620,1280,720)),'#061020')
''')
s=s.replace(' f=ImageFont.truetype',' n=scale(n)\n f=ImageFont.truetype',1)
s=s.replace('round(x-a.width/2 if center else x),round(y-a.height/2)','round(S*x-a.width/2 if center else S*x),round(S*y-a.height/2)')
s=s.replace('r=round(r);a=ball(r,c);im.paste(a,(round(x-r),round(y-r)),a)','r=scale(r);a=ball(r,c);im.paste(a,(scale(x)-r,scale(y)-r),a)')
s=s.replace('a=.44+t*.24;b=.36+.1*sin(t*.7);pts={}', '''a=.65+.40*sin(t*.57);b=.39+.12*sin(t*.65)
 if near:a=.68+.17*sin((t-190)*.98);b=.48+.06*cos((t-190)*1.1)
 if g==4:a=.50+motion*.7;b=.4
 pts={}''')
s=s.replace('  f=sum(p)%2;orb',"""  f=sum(p)%2
  if near:
   count=[(0,-1,0),(0,1,0),(-1,0,0),(1,0,0),(0,0,-1),(0,0,1)]
   if f:
    idx=count.index(p);hot=0<=(i_frame-first[7,2,1])/24-.61*idx<.55
    if hot:d.ellipse((x-52,y-52,x+52,y+52),outline=B,width=3)
   elif y<620:d.ellipse((x-38,y-38,x+38,y+38),outline=P,width=2)
  orb""")
s=s.replace("if 73.125<=t<93.5 and z<.16:continue","if g==4 and (z<.16 or stage==0):continue")
s=s.replace('  if j>0:line','  if j>1 or (j==1 and beat>=1):line')
s=s.replace("d.arc((342,237,498,393),180,210,W,3);mid(323,287,'θ',25)","""angle=B if j==3 and beat>=2 else W
 d.arc((342,237,498,393),180,210,angle,4);mid(318,287,'θ',27,angle,True)
 if angle==B:
  line([(270,315),(420,315),(270,315-150/sqrt(3))],B,4)
  dot(420,315,6,B)""")
s=s.replace("ts=json.load(open('time.json'));N=ts[-1][-1]", """ts=json.load(open('timeline.json',encoding='utf8'));N=ts[-1][-1]
first={(g,j,k):a for g,j,k,_,a,b in ts}""")
s=s.replace('global im,d,t,j','global im,d,t,j,g,beat,stage,motion,i_frame').replace('d=ImageDraw.Draw(im);t=i/24','d=Draw(im);t=i/24;i_frame=i')
s=s.replace('g,j,s,a,b=next(r for r in ts if r[3]<=i<r[4]);u=(i-a)/(b-a)',"""g,j,beat,s,a,b=next(r for r in ts if r[4]<=i<r[5]);u=(i-a)/(b-a)
 stage=j;motion=max(0,(i-first[4,2,0])/24)""")
s=s.replace('32 if len(s)<34 else 29','34')
s=s.replace("if not j else '一个亮点，代表一个原子吗？'", "if j==0 else '观察衍射斑点的位置和明暗' if j==1 or not beat else '一个亮点，代表一个原子吗？'")
s=s.replace("else:spots(940,324,198,.04*sin(t));mid(940,560,'单晶衍射图（示意）',23,M)", """else:
   spots(940,324,198,0);mid(940,560,'单晶衍射图（示意）',23,M)
   if j==2:
    rr=15+2.5*sin(t*4)
    for x,y in ([(1004,292)] if beat else [(1004,292),(908,292)]):
     d.ellipse((x-rr,y-rr,x+rr,y+rr),outline=B,width=2)""")
s=s.replace("note(634,233,'相邻粒子间距','约零点几纳米')","""if not j:
   tx(634,305,'先比较两个长度',34,A,True)
   tx(634,388,'粒子间距    和    入射波波长',28,M)
  else:note(634,233,'相邻粒子间距','零点几纳米')""").replace('if j<2:tx','if j==1:tx')
s=s.replace("if j==q+2:line([(x+100,183),(x+385,183)],c,4)", """if j==q+2:
     line([(x+100,183),(x+385,183)],c,4)
     dx=153*((4*t/(2*pi)+.25)%1)+153
     for y,sy in [(240,-31),(349,31 if q else -31),(502,0 if q else -62)]:
      dot(x+dx,y+sy,6,W)
     for y in range(216,423,13):line([(x+dx,y),(x+dx,y+5)],M,1)""")
between("  bragg();tx", " elif g==4:", """  bragg()
  if j==0:
   note(824,202,'相邻的两个晶面','彼此平行')
   note(824,375,'两层晶面之间的距离','晶面间距 d',B)
  elif j==1:
   note(824,204,'比较两束波走过的路程','路程差')
   if beat>=1:
    tx(825,369,'黄色的两段加起来',27,B)
    tx(825,439,'就是多走的路程',27,W)
  elif j==2:
   tx(821,180,'波峰重新对齐',37,A,True)
   tx(824,255,'路程差 = 波长的整数倍',26,W)
   wave(824,357,362,24,98,A);wave(824,419,362,24,98,B)
   mid(1002,530,'λ' if beat<=1 else 'λ、2λ、3λ …',34,B,True)
  else:
   tx(830,163,'布拉格定律',40,W,True)
   tx(830,258,'2d sin θ = nλ',43,A,True)
   for k,z in enumerate(['d     晶面间距','θ     入射线与晶面的夹角','λ     X 射线波长','n     正整数  1、2、3 …']):tx(834,346+k*57,z,25,B if k==1 and beat>=2 else M)
   mid(408,594,'黄色两段之和  =  2d sin θ',23,B)
""")
s=s.replace('if k:arr(515,348,804,348+75*k+21*sin(t+k),B,2)','if k and j>0:arr(515,348,804,348+75*k+21*sin(motion+k),B,2)').replace('spots(1012,344,184,.32*sin(.7*t))','spots(1012,344,184,.33*sin(.84*motion))')
s=s.replace("if j>=1:tx(614,329,'λ = 0.10 nm       θ = 30°',31)", """if j>1 or j==1 and beat>0:tx(614,329,'λ = 0.10 nm',31)
  if j>1 or j==1 and beat>=2:tx(905,329,'θ = 30°',31)""")
s=s.replace("if j==2:tx(614,508,'d = ？',49,B,True)", """if j==2:
   tx(614,508,'d = ？',49,B,True)
   remaining=(b-i)/24
   if beat==1 and remaining<=2.5:
    line([(850,515),(1140,515)],D,5)
    line([(850,515),(850+290*remaining/2.5,515)],B,5)""")
s=s.replace("if j==3:tx(614,477,'2 × d × 0.5 = 0.10 nm',31,M);tx(614,554,'d = 0.10 nm',41,B,True)", """if j==3:
   tx(614,477,'sin 30° = 0.5' if beat==0 else '2 × d × 0.5 = 0.10 nm',31,M)
   if beat==2:tx(614,554,'d = 0.10 nm',41,B,True)""")
s=s.replace("crystal(883,323,103);mid(880,558,'NaCl 晶胞模型',27,A)","""if j==1 and beat==1:crystal(883,323,56,2)
   else:crystal(883,323,103)
   mid(880,558,'重复排列' if j==1 and beat==1 else 'NaCl 晶胞模型',27,A)""")
s=s.replace("crystal(931,318,151 if j==2 else 95,1,j==2);legend(825,567)", """if j==3:
   spots(936,324,196);mid(936,560,'衍射图（示意）',24,M)
  else:
   near=j==2 and beat>0
   crystal(931,318,151 if near else 95,1,near);legend(825,567)""")
s=s.replace("elif j==2:note(75,258,'每个钠离子最近邻的氯离子','共 6 个');tx(75,460,'上、下、左、右、前、后',30,M)", """elif j==2:
   note(75,258,'每个钠离子最近邻的氯离子','有几个？' if beat<2 else '共 6 个')
   if beat>0:tx(75,460,'上、下、左、右、前、后',30,M)
  elif j==3:
   tx(73,293,'一个亮点，代表一个原子吗？' if beat<2 else '一个亮点 ≠ 一个原子',36,B,True)
   if beat==2:tx(76,406,'许多散射波共同叠加',31,A)""")
s=s.replace(" return im\nif 'preview'", """ if i>N-15:
  im=Image.blend(im,Image.new('RGB',im.size,'#050f1b'),(i-N+15)/14)
 return im
if 'preview'""")
s=s.replace('(1440,1080)','(1440,1350)').replace('[0,2,6,7,10,14,17,22,26,28,29,31]','[0,4,11,17,27,32,38,47,50,54,60,68,69,71,73]')
s=s.replace("'1280x720'","'1920x1080'").replace("'voice.wav'","'课堂讲解.wav'").replace("'volume=1'","'aresample=48000,volume=2dB,alimiter=limit=0.82:level=false:latency=true'").replace("'../X射线衍射法测定晶体结构的原理.mp4'","'课堂版.mp4'").replace("for i in range(N):proc.stdin.write(frame(i).tobytes())","""for i in range(N):
  if i%600==0:print(i,N,flush=True)
  proc.stdin.write(frame(i).tobytes())""")
s=s.replace("'veryfast','-threads','6'","'veryfast','-threads','8'")
Path('film.py').write_text(s,encoding='utf8')
