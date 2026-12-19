from ink import *
# Robe, shadow, high fold, fastening, lining, hair
COLORS={
'C':'365778 152c46 6395a1 b14e32 e5c59a 131827',
'F':'96745b 513b36 c5a37c 533737 ead3a9 27212a',
'M':'dfd7bb 849195 fff0c6 c29454 75a69b 24202a',
'Y':'294155 111e2c 5a7886 b68550 93a5ad 121823',
'W':'af6c32 593622 e6a750 872e1e f1ce8d 66412f',
'B':'814539 482725 ab6c48 d29456 84776b 5b5560',
'A':'54787a 293d4a 7b9991 9b5639 d9b47b 1b2531',
'Q':'48827c 1f5053 89b0a1 b57026 ebc277 1d242c',
'X':'803737 3d212a aa5241 b37f46 252431 171a27',
'L':'887477 483f48 c5ada1 ac6b43 f4d39c b4a89c',
'V':'485960 28323b 778d8b 915233 e2c09d 25212a',
'K':'af6636 663631 eda94a 982d22 e8c096 161c25'}
P={x:v.split() for x,v in COLORS.items()}
R={'C':'沉香','F':'父亲','M':'母亲','Y':'杨戬','W':'悟空','A':'阿梁','B':'公冶衡','Q':'青禾','X':'玄钧','L':'老妇','V':'村民','K':''}
def palette(r):return P.get(r,P['V'])
def point(X,Y,angle,len):
 t=radians(angle);return X+len*cos(t),Y+len*sin(t)
def axe(x,y,k=1,rot=0,light=0,flip=1):
 # Shaft vertical, pivot in hands, cutting edge faces local right
 s=rect(-5,-133,10,196,'@plank',r=3)+rect(-4,-129,2,177,'c4915a',.71)+rect(-6,51,12,11,'936538')+rect(-7,-99,14,9,'bf9157')
 s+=''.join(line((-5,j,5,j-4),'c2966c',1.1,.77) for j in range(-35,36,6))
 s+=p('M-23 -144 L9 -146 Q35 -146 53 -165 Q78 -130 53 -87 Q33 -108 8 -110 L-21 -112Z','@axe',1,'bcc2b3',1.2)
 s+=p('M52 -164 Q75 -131 53 -87 L44 -96 Q61 -128 46 -157Z','e5e7cd')
 s+=p('M-17 -138 L8 -141 Q34 -138 44 -151 Q52 -130 42 -102 Q29 -117 1 -116 L-18 -119Z','152a35')
 s+=rect(-8,-148,16,41,'@brass',r=3)+rect(-4,-144,8,33,'4d362c',r=3)
 s+=curve('M16 -119 L26 -137 L30 -126 L39 -141','c79a5d',1.5)+dot(1,-127,4,'e6b16e')
 if light:s+=dot(4,-129,89,'@halo',light)+curve('M53 -165 Q78 -130 53 -87','ffeb9f',3,light)
 return g(s,x,y,k*flip,rot,sy=k)
def spear(x,y,k=1,rot=0):
 s=rect(-4.5,-190,9,360,'10222d')+rect(-4,-190,2,360,'83919c')+rect(-6,159,12,14,'@brass')+rect(-7,-169,14,21,'@brass')
 s+=p('M0 -264 L12 -222 L7 -197 Q22 -200 24 -226 L29 -204 Q30 -191 10 -180 L7 -165 H-7 L-10 -180 Q-30 -191 -29 -204 L-24 -226 Q-22 -200 -7 -197 L-12 -222Z','@silver',1,'c0cbbf',1)
 s+=p('M0 -260 L5 -218 L0 -185 L-5 -218Z','344756')+dot(0,-180,6,'c89753')+line((0,-188,0,-155),'debf79',2)
 return g(s,x,y,k,rot)
def jian(x,y,k=1,rot=0,scabbard=False):
 s=rect(-3,-8,6,59,'593728')+dot(0,48,5,'be9156')+p('M-15 -10 Q0 -2 15 -10 L16 -3 L0 2 L-16 -3Z','bf9a5f')
 if scabbard:s+=rect(-7,-152,14,144,'392727',r=3)+rect(-7,-152,14,8,'bc905a')+rect(-7,-26,14,6,'bc905a')
 else:s+=p('M-6 -9 L-4 -137 L0 -155 L4 -137 L6 -9Z','ccdace')+line((0,-145,0,-9),'435865',1.7)
 return g(s,x,y,k,rot)
def face(r='C',back=False,hat=True,smile=0,close=False,wind=0):
 c,b,h,a,v,hair=palette(r);t=D.T;senior=r in 'FBLWX';she=r in 'MQL'
 s='';u=sin(t*2.3)+wind*3
 # Hair at nape and chignon
 if r in 'CMQA':
  s+=p(f'M-18 -20 Q-38 -10 -36 18 Q-30 40 {-44-wind*8} {75+u} Q-21 62 -18 33 L-4 9Z',hair)
 if r in 'MQL':
  s+=e(-27,7,16,19,hair)+e(-31,13,8,10,'101b26')+p('M-37 11 Q-47 45 -28 71 Q-38 31 -16 6Z',hair)
  if r=='M':s+=line((-50,-1,-7,4),'e3ca8b',2.6)+p('M-37 -1 Q-51 -15 -59 -2 Q-48 6 -37 -1','f1db99')+dot(-46,4,2,'f6d19d')
 if r not in 'WMAQLK':
  s+=e(-9,-36,14,14,hair)+e(-10,-45,11,6,hair)+p('M-20 -44 Q-15 -51 -6 -48 L-11 -46Z','e5c38a',.45)
  s+=line((-28,-35,9,-39),a,3.3)
  if r=='Y':s+=p('M-25 -35 L-29 -49 L-16 -42 L-10 -56 L-2 -42 L9 -51 L5 -34Z','263846',1,'c19a61',1.3)+dot(-10,-42,4,'ccaa68')
  if r=='X':s+=rect(-25,-42,31,9,'@brass',r=2)
  if r=='C':
   s+=p(f'M-19 -37 Q-32 -22 {-32-12*wind} -1 Q{-38-22*wind} 31 {-50-24*wind} {30+3*u} Q{-40-15*wind} 4 -27 -36Z','426e85')
   s+=curve(f'M-15 -38 Q-38 -26 {-47-16*wind} {-8+u} T{-60-23*wind} {8+2*u}','7da4ad',2.5)
 if r=='K':s+=dot(-19,-26,11,hair)+dot(8,-28,10,hair)
 # clean tapered profile, small uninked upper cheek, single lash
 s+=p('M-24 -10 Q-25 -29 -3 -32 Q22 -34 23 -15 L23 -6 L29 4 Q29 6 24 6 L24 14 Q25 24 18 25 L6 25 L-8 19 L-24 4Z','@skin' if r not in 'FXWBA' else '@coolskin')
 s+=p('M-20 -12 Q-9 -25 17 -27 Q7 -14 5 -2 L-8 10 L3 23 L-18 13Z','613838',.39)
 s+=p('M-24 23 Q-35 2 -32 -12 Q-29 -37 -7 -37 Q17 -38 26 -21 Q14 -23 8 -16 Q-1 -6 -5 2 L-11 21Z',hair)
 s+=curve('M-30 -5 Q-29 -33 -2 -36 Q17 -35 25 -21','ecc898',1.15,.66)
 s+=curve('M-24 -13 Q-18 -30 2 -31','748492',1.25,.29)
 s+=curve('M-14 -17 Q-3 -26 19 -24','eac798',.8,.25)
 s+=p('M-18 -2 Q-5 -23 14 -23 Q6 -16 4 -7 L-6 10 L-8 -2Z',hair)
 if back:
  s+=p('M-21 11 Q-31 0 -27 -20 Q-18 -40 10 -33 Q29 -28 31 -8 Q32 7 20 17 L8 29 L-17 23Z',hair)+curve('M-24 -4 Q-6 11 24 -15 M-20 -13 Q-9 -5 21 -22','97a1aa',1,.27)
 else:
  s+=p('M-5 4 Q-13 -9 -14 0 Q-14 10 -6 10Z','b16a48')+curve('M-12 2 Q-10 -1 -8 4','f1b273',1.3)
  bl=clamp(abs((t+ord(r)*.33)%4.6-2.3)*13-.42)
  if close:bl=0
  s+=curve('M6 -10 Q12 -14 20 -10' if r not in 'YX' else 'M4 -14 L20 -9',hair,2.5 if r in 'YXW' else 1.6,.9)
  if bl>.08:s+=e(15.8,-3.2,2.2,2.3*bl,'281e23')+dot(16.4,-3.9,.58,'ffecb8',bl)
  s+=curve('M9 -4 Q15 -6 20 -4' if bl>.2 else 'M10 -4 Q15 0 20 -4','45272a',1.25)
  s+=line((25,7,23,7),'713537',1)
  s+=curve(f'M15 {13-3*smile} Q20 {14+smile} 24 12','87393a',1.25)
  lip=D.speak(R[r])
  if lip:s+=e(21,13,3.3,1.62*lip,'69262c')
  if senior:
   s+=p('M23 9 Q15 9 10 15 Q17 12 23 12Z',hair)+p('M5 20 Q12 26 24 20 Q22 27 16 31 L14 29 L9 34Z',hair)
   s+=curve('M-20 -3 Q-12 -16 -1 -16 M-23 1 Q-12 -12 -5 -11','c2ae95',1.2,.7)+curve('M8 0 L12 2 M15 6 L10 11','6a4035',.8,.7)
  if r=='M':s+=curve('M9 -4 Q13 -8 20 -5 L22 -6','2c1b22',.95)+curve('M17 13 Q21 14 24 12','ab4a3b',1.2)+line((-10,9,-10,15),'dfbb75',.88)+dot(-10,16,1.7,'ffe2a2')
  if r=='Y':s+=p('M19 -20 Q16 -16 19 -13 Q21 -16 19 -20Z','ffe290')
  if r in 'MC':s+=curve('M11 -23 Q-4 -9 0 7 T-5 17',hair,1.25)
  if r=='C':s+=dot(14,2,.6,'9a4c36')+dot(11,3,.5,'9a4c36')
 if r in 'AQ':
  fabric='ca8b37' if r=='Q' else '31847d'
  s+=p('M-32 4 Q-44 -30 -16 -35 Q15 -42 25 -22 Q1 -17 -25 -1Z',fabric)+p('M-30 -5 L-54 10 L-48 0 L-55 -9 L-34 -12Z',fabric)+curve('M-31 -3 Q-6 -21 24 -22','f4c882',1.5)
 if r=='B':s+=p('M-18 2 L-11 11 L3 20 L15 22 L24 18 L26 27 L20 38 L13 34 L4 39 L-13 30Z','645860')+curve('M-9 17 Q2 28 22 26 M-12 20 Q-3 33 17 32','d1b7a1',1.22,.56)
 if r=='W':
  s+=p('M-27 -13 L-11 -14 L-7 10 L8 22 L24 18 L16 35 L-13 33 L-11 27 L-28 30 L-23 22 L-33 14Z','99704a')+curve('M-22 7 Q-13 24 5 27','ebc387',1.7)
  if hat:
   s+=p('M-68 -17 L-10 -55 L61 -24 Q-2 -15 -68 -17Z','987039',1,'d5a65a',1.4)+p('M-68 -17 L-11 -55 L-30 -21Z','553d27',.78)
   s+=line((-69,-17,61,-24),'ecbc70',2)+''.join(line((-10,-51,i,-21),'ffe5a9',.64,.46) for i in range(-54,58,9))
 return s
def sleeve(r,base,end,bend=0,far=False,hand=True):
 c,b,h,a,v,_=palette(r);bx,by=base;ex,ey=end
 if r=='Q':c,b,h='b47838','744529','e4b163'
 elbow=(mix(bx,ex,.48)-11+bend,mix(by,ey,.51)+max(5,25-.11*abs(ex-bx)))
 x,y=elbow;w=28 if r in 'MFX' else 20
 s=strip(bx,by,x,y,18,c,tip=w/18)+dot(x,y,w,c)+dot(bx,by,18,c)
 ang=degrees(atan2(ey-y,ex-x))
 length=max(8,sqrt((ex-x)**2+(ey-y)**2))
 if hand:
  s+=g(p('M-10 -5 Q-1 -9 9 -6 L20 -3 Q26 1 17 3 L3 7 L-10 4Z','df9b69')+line((-2,-3,9,-10,12,-9),'dda16e',4),ex,ey,1,ang)
 ww=w*(1.2 if r in 'FMX' else .68)
 s+=g(p(f'M0 {-w+2} L{length-9} {-ww} L{length-7} {ww} Q17 {w+9} 0 {w}Z',c)+line((0,-w+3,length-8,-ww+2),h,2.4,.6)+line((length-13,-ww+3,length-12,ww-2),a if r!='M' else 'b18e55',4)+line((length-8,-ww+1,length-7,ww-1),v,3.2)+poly((0,w,9,5,length-16,ww-5,11,w+3),b,.56),x,y,1,ang)
 s+=curve('M'+pt(bx-12,by+3)+' Q'+pt(x-17,y-5,x-7,y+9),b,2.7,.6)
 if r=='Y':
  s+=g(p('M-25 -5 Q-10 -31 23 -15 L34 4 L5 12 L-20 8Z','27394a',1,'98a8a7',2)+line((-13,7,22,1),'b58751',3),bx,by,1,ang-35)
 return s

def person(r,x,y,k=1,d=1,lean=0,head=0,h1=None,h2=None,walk=0,step=0,stance=1,back=False,hat=True,smile=0,close=False,wind=0,carry='',a=1,extra='',wide=1,shadow=False):
 # Model-space hands and tools share a pivot at the hip, hero faces right before mirroring
 c,b,h,j,v,hair=palette(r);T=D.T;fi=step*2*pi;t=sin(fi)*walk
 sx=sin(T*2.1+ord(r));bob=1.25*sx+abs(t)*4
 s=e(0,-.5,63,8.2,'071118',.39) if shadow else ''
 for i in [1,-1]:
  px=i*(20*stance+t*30);py=-max(0,i*cos(fi))*13*walk;ey=-62+bob+py*.4
  qx=i*16+9+19*t*i+max(0,i*cos(fi))*13*walk
  s+=strip(i*13,-125+bob,qx,ey,15,b)+dot(qx,ey,11,b)+strip(qx,ey,px,py-8,11,b,tip=.71)
  s+=strip(qx,ey+5,px,py-12,9,'25313c' if r!='M' else '938674',tip=.76)
  for ax in [.32,.52,.72]:
   tx=mix(qx,px,ax);ty=mix(ey,py-10,ax)
   s+=line((tx-6,ty-2,tx+6,ty+2),h,1.7,.72)
  s+=g(p('M-10 -15 L4 -17 Q10 -9 23 -9 Q29 -9 28 -3 Q20 2 -11 -1Z','131824')+line((-9,-1,22,-1),'b99673',1.75,.85),px,py,1,-py*.7)
 u=sin(T*2+ord(r))*1.8+wind*9
 hem=-58 if r in 'CBAKWV' else -24
 s+=g(p(f'M-24 -142 C-34 -114 -39 -77 {-51-u} {hem} Q-5 {hem+15} 54 {hem-4} L36 -92 L24 -145Z',b)+p(f'M-18 -128 L24 -132 L50 {hem-10} Q16 {hem+6} {-25-u} {hem} L-13 -101 L-38 -68Z',c)+poly((4,-126,15,-108,9,hem,28,hem-12),h,.39)+poly((-21,-127,1,-91,-11,hem-2,-29,hem-4),b,.45)+curve(f'M{-46-u} {hem-6} Q-10 {hem+4} 50 {hem-11}',j,2.7),0,bob*.42)
 if r in 'YXW':
  color={'Y':'782a35','X':'3d202d','W':'804122'}[r]
  s+=p(f'M6 -212 Q-48 -233 -58 -166 C-65 -83 {-79-28*wind} -77 {-104-51*wind-u} {-38+4*sx} Q{-70-39*wind} -50 -23 -23 L28 -195Z',color)+curve(f'M-36 -205 Q-49 -72 {-97-47*wind-u} -42','c57851',2,.56)
 if carry=='sheathed':s+=jian(-15,-131,.92,-110,True)
 if carry=='backaxe':s+=axe(-22,-138,1.08,-24)
 if h1==None:h1=(23+21*t,-113+8*t)
 if h2==None:h2=(35-25*t,-122)
 bdy=sleeve(r,(19,-194),h2,16,True) if not back else ''
 bdy+=p('M-14 -249 L11 -243 L14 -217 L32 -201 L-6 -168 L-30 -206 L-11 -222Z','c48258')
 bdy+=p('M-32 -213 L-14 -222 L13 -217 Q38 -214 39 -188 L28 -130 L-28 -127 L-42 -183 Q-47 -201 -32 -213Z',c)
 bdy+=p('M-34 -209 L-12 -218 L-8 -167 L20 -135 L-30 -128 L-42 -184Z',b,.67)
 bdy+=p('M-22 -219 L-15 -225 L6 -193 L17 -219 L23 -213 L12 -183 L-19 -143 L-25 -151 L4 -189Z',v)
 if back:
  bdy+=p('M-30 -211 Q-7 -204 27 -210 L10 -180 L-21 -145 L-27 -166Z',c)+curve('M-25 -215 Q-5 -202 25 -215',v,3)+curve('M-17 -192 L2 -172 L15 -166',b,1.4,.54)
 if not back:
  bdy+=p('M-15 -219 L8 -195 L12 -217 L17 -215 L8 -182Z','ecddbe')+line((-17,-147,22,-209),j,2)
 if r=='C':bdy+=strip(-21,-213,24,-144,4.6,'815137')+line((-23,-211,22,-143),'d4a86c',1.35)
 if r=='Y':
  for i in range(4):
   yy=-195+i*14
   bdy+=p(f'M-37 {yy} L3 {yy+5} L36 {yy-3} L32 {yy+12} L6 {yy+19} L-32 {yy+11}Z','1b3040',1,'748485',1.3)
   bdy+=''.join(line((m,yy+4,m+1,yy+12),'77868b',1.25,.67) for m in range(-25,32,9))
  bdy+=dot(4,-177,11,'b3844b')+dot(4,-177,8,'263447')+poly((4,-182,9,-177,4,-172,-1,-177),'dcb478')
 if r in 'AB':bdy+=p('M-24 -208 L-14 -206 L-12 -182 L17 -182 L20 -210 L28 -209 L30 -127 L-17 -128Z','743d2e')+line((-11,-177,15,-177),'d59c61',1.9)
 if r=='A':bdy+=line((-8,-215,11,-164,19,-215),'e8c08e',1.6)+rect(5,-166,13,18,'c7985d',r=2)+dot(11,-164,1.5,'1d1521')
 bdy+=p('M-33 -150 Q1 -145 31 -151 L31 -138 L-34 -137Z',j)+line((-32,-138,29,-141),v,1,.77)
 if not back:bdy+=rect(5,-150,17,13,'ba8756',r=2)+rect(8,-147,11,7,'492a23',r=1)
 else:bdy+=sleeve(r,(21,-194),h2,14)
 bdy+=g(face(r,back,hat,smile,close,wind),0,-248+sx*.6,1,head+sx*.6)
 bdy+=sleeve(r,(-24,-195),h1,-3 if h1[0]>25 else -10)
 if carry=='spear':bdy+=spear(*h1,.76,0)
 if carry=='stick':bdy+=g(rect(-4,-192,8,360,'35242b')+rect(-5,-193,10,37,'be9153')+rect(-5,106,10,26,'b08b56'),*h1,.83,6)
 if carry=='axe':bdy+=axe(*h1,.95,115)
 if carry=='sword':bdy+=jian(*h1,.95,48)
 if carry=='wood':bdy+=g(rect(-4,-140,8,169,'c08a55')+rect(-13,-9,26,6,'80533e'),*h1,1,63)
 bdy+=extra
 s+=g(pivot(bdy,0,-133,lean),0,bob)
 return g(s,x,y,k*d*wide,a=a,sy=k)
def bust(r,x=520,y=344,k=4.6,d=1,**kw):
 return person(r,x,y+k*248,k,d,**kw)
def eye(r,x,y,k=1,d=1,head=0,**kw):
 return g(face(r,**kw),x,y,k*d,head,sy=k)
def single_hand(x,y,k=1,rot=0,d=1,clench=0,cuff='M',long=130):
 # Extended palm and individual fingers in side view; cuff continues off edge
 c,b,h,j,v,_=palette(cuff)
 s=p(f'M{-long} -45 L-18 -24 L-13 26 L{-long} 69Z',c)+p(f'M{-long} 27 L-20 6 L-13 26 L{-long} 70Z',b,.56)+line((-27,-24,-23,28),j,4)+line((-36,-24,-32,27),v,1.7)
 s+=p('M-17 -15 Q1 -18 12 -15 Q24 -15 28 -3 Q32 19 6 17 L-17 14Z','d6986a')
 for i,L in [(3,29),(2,36),(1,41),(0,38)]:
  y0=-11+i*7.5;x0=17-i*1.4;y1=y0+(.7*i+1)
  s+=curve('M'+pt(x0,y0)+' q'+pt(L*.46,-1,L*(1-clench*.69),clench*9+i*.63),['edb37d','e2a675','d3996a','b97859'][i],8-i*.45)
 s+=curve('M1 -9 Q8 -20 16 -21 T34 -18','edb481',9)
 return g(s,x,y,k*d,rot,sy=k)

