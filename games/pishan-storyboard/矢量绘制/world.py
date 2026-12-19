from actors import *
def lotus(x,y,k=1,lit=1,rot=0):
 T=D.T;u=sin(8*T)+.6*cos(13*T)
 f=f'M0 -31 Q-12 -39 {-2-u} -48 Q5 -52 {2+u*1.7} {-62-3*u} Q18 -38 0 -31'
 s=''
 if lit>0:s+=e(0,-42,137+3*u,122+5*u,'@ember',lit)+dot(0,-42,58,'@halo',lit)+p(f,'fff2ad',lit)+e(1,-40,3.8,8,'ffffff',lit)
 s+=p('M-22 0 Q-19 -7 -6 -7 L-4 -19 L4 -19 L6 -7 Q20 -7 22 0Z','@brass')+line((-22,0,22,0),'ecb55e',1.5)
 s+=p('M-26 -34 Q-21 -15 1 -15 Q23 -16 26 -34 Q2 -30 -26 -34Z','@brass',1,'f5bb68',1.1)
 for i in (-2,2,-1,1,0):
  s+=g(p('M0 2 Q-13 -4 0 -17 Q13 -4 0 2Z','9d632f' if abs(i)<2 else '784528',1,'f5c172',1.1),7*i,-19,1,i*21)
 s+=line((-8,-14,8,-14),'d5a059',2.4)
 return g(s,x,y,k,rot)
def lantern(x,y,k=1):
 s=dot(0,1,90,'@halo',.85)+curve('M-14 -16 Q0 -51 14 -16','221a1a',3)+rect(-16,-17,32,36,'e29c55',r=5)+rect(-12,-14,24,29,'ffc66f',r=4)+dot(0,1,11,'@halo')
 s+=rect(-19,-18,38,4,'56382d')+rect(-18,17,36,5,'3f2924')+line((-12,-16,-12,16),'724423',2.8)+line((12,-16,12,18),'724423',2.8)
 return g(s,x,y,k,2*sin(D.T*2))
def tag(x,y,k=1,rot=0):
 s=line((0,-18,0,24),'c39768',2.2)+rect(-13,21,26,38,'ae7850',r=3)+rect(-12,22,24,36,'c29661',r=2)+dot(0,25,2.3,'513131')
 for i in range(3):s+=line((-7+6*i,38,-4+6*i,46),'58332a',2.2)
 return g(s,x,y,k,rot)
def persimmon(x,y,k=1):
 return g(p('M-9 -4 Q-15 6 -4 13 Q5 16 11 6 Q14 -7 1 -8 Q-6 -11 -9 -4','c85629')+p('M-3 -8 L-9 -9 L1 -12 L9 -8 L4 -8 L0 -4','433328')+e(-5,-1,2.3,3.9,'f39244'),x,y,k)
def branch(x=0,y=0,k=1,d=1,berries=True,c='101b24',a=1):
 s=p('M-63 -3 Q15 79 130 93 L223 93 L300 122 L362 170 L439 163 L514 189 L449 158 L370 155 L294 104 L224 82 L144 75 L54 35 L-19 -33Z',c)
 s+=p('M121 90 Q186 133 229 222 L245 282 L240 207 L192 151 L244 160 L177 131 L146 86Z',c)
 s+=curve('M268 105 L314 74 L357 71 L430 19 M359 71 L405 73 L446 50 M362 158 L421 224 L473 240 L492 267 M426 220 L446 208 L516 218 M440 162 L478 145 L560 153 L586 145',c,4)
 s+=curve('M235 226 L178 253 L175 286 M237 231 L266 275 L298 316 M478 144 L495 108 L533 88 M317 72 L331 51 L333 24 M446 207 L458 186 M516 219 L550 201 M404 226 L380 255 L383 273 M299 119 L293 172 L319 203 M568 155 L580 172 M187 155 L171 179 L151 192 M133 80 L119 150 L127 182',c,2.6)
 if berries:
  for i,(bx,by) in enumerate([(236,287),(382,280),(175,295),(492,272),(315,210),(586,178)]):
   s+=persimmon(bx+1.6*sin(D.T*1.9+i),by,1+i*.076)
 return g(s,x,y,k*d,a=a,sy=k)
def pine(x,y,k=1,d=1,c='0b1d25'):
 s=p('M-4 0 L-18 -45 L-3 -83 L-11 -125 L8 -164 L-5 -216 L14 -165 L-4 -124 L5 -79 L-9 -39 L6 -2Z',c)
 for i,(yy,side) in enumerate([(-50,1),(-82,-1),(-117,1),(-144,-1),(-186,1),(-210,-1)]):
  z=1-i*.13
  s+=g(p('M-12 2 L15 -19 L41 -20 L75 -36 L44 -18 L19 -15 L2 2Z',c)+p('M9 -18 L18 -30 L39 -30 L46 -42 L64 -44 L68 -52 L96 -50 L91 -45 L115 -35 L80 -33 L65 -36 L57 -29 L78 -21 L52 -21 L37 -25 L27 -20Z',c),0,yy,z*side,sy=z)
 return g(s,x,y,k*d,sy=k)
@lru_cache(360)
def ridge(seed,level,amp,c,style=0):
 r=Random(seed);points=[(-330,level)]
 for x in range(-270,1900,175):
  w=r.uniform(65,190);h=amp*r.uniform(.23,1.08)
  for i,j in [(-.5,.22),(-.21,.79),(-.17,.94),(-.07,1),(.11,.99),(.22,.81),(.31,.46),(.57,.15)]:
   points.append((x+w*i,level-h*j+r.uniform(-7,7)))
 pts=[]
 for (x1,y1),(x2,y2) in zip(points,points[1:]):
  pts.extend([(x1,y1),((x1+x2)/2+r.uniform(-5,5),(y1+y2)/2+r.uniform(-9,9))])
 s=poly([v for pair in pts for v in pair]+[2010,level,2010,1150,-330,1150],c)
 if style:
  for i,(x,y) in enumerate(points[1:]):
   if (i%8) in [3,2,4]:
    s+=poly([x,y,x-4,y+36,x+r.uniform(-45,15),level-26,x-18,y+56,x-18,y+32],'dfdcc2',.045+.038*style)
 return s
def crag(x,y,w,h,c='@stone',d=1,seed=1,a=1,bright='e3d1ac',tree=True,base=False):
 # x,y are the lower centre of this mass
 r=Random(seed)
 pts=[(-.64,.02),(-.47,.32),(-.42,.36),(-.35,.68),(-.29,.72),(-.22,.9),(-.18,.91),(-.14,.97),(-.09,1),(.05,1.018),(.08,.996),(.16,.987),(.18,.92),(.29,.83),(.35,.54),(.41,.45),(.46,.23),(.65,0)]
 xy=[(i*w,-j*h) for i,j in pts];q=[]
 for (xx,yy),(x2,y2) in zip(xy[:-1],xy[1:]):
  q+=[xx,yy,(xx+x2)*.5+r.uniform(-.018,.018)*w,(yy+y2)*.5+r.uniform(-.013,.013)*h]
 s=poly(q+[.66*w,0,.66*w,900,-.7*w,900],c)
 for i in range(4,15):
  X,Y=xy[i];k=max(.47,-Y/h)
  L=w*r.uniform(.06,.19);f=(-1 if i<9 else 1);zz=bright if f<0 else '091220'
  s+=poly((X,Y,X+.025*w*f,Y+42,X+.11*w*f,Y+120,X+f*L*k*1.45,min(0,Y+h*.69),X+.045*w*f,Y+154,X-.018*w*f,Y+76),zz,r.uniform(.08,.25))
  s+=line((X,Y+5,X+.02*w*f,Y+h*.076,X+.014*w*f,Y+h*.1,X+.118*w*f,Y+h*.264),zz,max(1,w*.007),.19)
 for i in (6,9,11,14):
  if tree:s+=pine(*xy[i],w/1900*r.uniform(.2,.66),-1 if i<9 else 1,'172a30')
 return g(s,x,y,d,a=a,sy=1)
def birds(x,y,k=1,count=6,d=1):
 s=''
 for i in range(count):
  by=sin(i*6.8+D.T*5)*6
  s+=g(curve('M-12 '+n(by)+' Q-4 -2 0 3 Q5 -3 13 '+n(by*.91),'162732',1.6),i*-46,-14*i+22*sin(i*4.8+D.T*.7),1-.045*i)
 return g(s,x+d*(D.u-.5)*258,y-D.u*43,k*d,sy=k)
def land(theme='cold',sunx=1115,suny=254,r=91,bird=False,low=0,quiet=False):
 s=full('@'+theme);night=theme in ['night','blue'];warm=theme in ['dawn','eve','air']
 if r>0:
  s+=sun(sunx,suny,r) if not night else dot(sunx,suny,r*4,'@haze',.64)+dot(sunx,suny,r,'e6e8d9')
 if night:s+=mote(35,'d6e9c9',.67,21,0,0,1600,360)
 if not quiet:
  s+=g(ridge(43,531+low,289,'@far2' if night else '@far1',1),-17*D.u,0,a=.52 if not night else .57)
  s+=mist(435+low,.95,.48)
  s+=g(ridge(89,620+low,276,'@far3' if night else '@far2',1),-28*D.u,0,a=.84)
  s+=mist(595+low,1.34,.94 if not night else .47)
  s+=ridge(33,803+low,241,'@far3',1)
  if night:s+=full('071629',.36)
 if bird:s+=birds(753,196,1.23,5)
 return s
def stream(y=637,h=380,fast=0,c='@water',seed=503,opacity=1,glow=0,width=2200,x0=-260):
 r=Random(seed);s=rect(x0,y,width,h,c);T=D.T
 for i in range(52 if fast else 33):
  zz=r.random();yy=y+h*(zz**1.5);spd=(95+420*fast)*(.2+zz)
  x=x0+(r.random()*width+T*spd)%width
  xw=r.uniform(11,149)*(.42+zz);wy=r.uniform(.5,4.6)*(1.6 if fast else 1)
  co='d7ebdd' if i%3 else '628fa0'
  if glow and abs(x-glow)<260:co='f2bf76'
  s+=poly([x-xw*.5,yy,x+xw*.2,yy-wy,x+xw*.58,yy+1,x+4,yy+wy],co,.14+.2*sin(i*42+T*1.2)**2)
 return g(s,a=opacity)
def torrent(x,y,k=1,phase=0,flip=1):
 r=Random(682);t=D.T+phase
 s=p('M-330 6 Q-260 -80 -211 -59 Q-103 -143 38 -91 Q104 -98 175 -36 Q232 -53 300 9 L350 96 L-324 124Z','@deep')
 for i in range(29):
  xx=(r.uniform(-320,320)+t*r.uniform(78,179))%654-327
  yy=46-107*cos(.0042*xx)+r.uniform(-29,87)+sin(t*6+i)*10
  s+=p('M'+pt(xx,yy)+' q20 -27 51 -17 t46 -1 l-20 10 q-36 -6 -77 8Z',('b2cfd0','7da8b6','e1eee0')[i%3],.53)
 for i in range(20):
  z=(t*r.uniform(.9,1.8)+i*.41)%1
  xx=r.uniform(-182,207)+133*z;yy=-75-255*z*(1-z)+.0011*xx*xx
  s+=dot(xx,yy,r.uniform(1,5),'d6e6d9',.66*(1-z))
 return g(s,x,y,k*flip,sy=k)
def house(x,y,k=1,lit=True,c='3d4348',seed=0):
 s=rect(-89,-115,178,118,c)+rect(-78,-99,157,97,'181f26')+rect(-21,-83,42,84,'402b27')
 for i in (-52,52):
  if lit:s+=e(i,-52,62,45,'@ember',.7)
  s+=rect(i-18,-78,36,42,'f4b767' if lit else '475969')
  s+=''.join(line([i+j,-78,i+j,-35],'4b3531',3) for j in (-9,0,9))+line((i-18,-57,i+18,-57),'4b3531',3)
 s+=p('M-125 -83 Q-99 -86 -64 -143 L60 -143 Q96 -87 124 -91 Q124 -80 102 -80 L-117 -80Z','152530')+curve('M-126 -90 Q-104 -78 -80 -87 L88 -87 Q111 -81 127 -98','779093',2.5)
 s+=line((-75,-145,70,-145),'9e9e86',4)
 for i in (-82,82,-24,24):s+=rect(i-3,-88,6,89,'614234')
 return g(s,x,y,k)
def village(y=753,k=1,lights=True):
 s=''
 for i in range(12):
  s+=house(-90+i*165,y-80+12*sin(i*7.8),k*(.6+.08*sin(i*1.7)),lights)
 s+=rect(-260,y-89,2100,214,'162534')
 for i in range(9):
  s+=house(i*227-96,y+53-12*cos(i*13),k*(1+.23*sin(i)),lights)
 return s
def wallstone(y=523,k=1):
 s=rect(-410,y,2480,632,'@rock')
 r=Random(846)
 for i in range(4):
  tx=-320+r.uniform(-152,0)
  while tx<=1800:
   w=r.uniform(82,216)*k;ty=y+i*46*k
   s+=poly((tx+4,ty+2,tx+w-4,ty+1,tx+w,ty+39*k,tx+3,ty+42*k),['4f6571','324856','445d68','3c515f'][r.randrange(4)])
   s+=line((tx+5,ty+3,tx+w-6,ty+2),'a2b8b8',1.6,.56);tx+=w
 return s
def scratches(x,y,w,h,nl=18,seed=32,c='a49985',a=.21,dir=0):
 r=Random(seed);s=''
 for i in range(nl):
  q=x+r.random()*w;z=y+r.random()*h;length=r.uniform(.027,.3)
  if dir:s+=line((q,z,q+w*length,z+r.uniform(-2,2)),c,r.uniform(.7,2.6),a)
  else:s+=line((q,z,q+r.uniform(-3,4),z+h*length),c,r.uniform(.7,2.75),a)
 return s
