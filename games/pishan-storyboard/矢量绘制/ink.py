"""Paper cut camera, shared vector primitives. Coordinates are 1600 x 900."""
from math import sin,cos,pi,sqrt,atan2,degrees,radians,exp
from random import Random
from pathlib import Path as File
from functools import lru_cache
import json
WD=File(__file__).resolve().parent
OUT=WD.parent/'交付'
STORY=json.loads((WD/'story.json').read_text(encoding='utf8'))
SHOTS=STORY['shots']
class Clock:
 T=0;t=0;u=0;a='';shot={'lines':[]}
 def set(self,sh,t):
  self.t=t;self.u=t/sh['dur'];self.shot=sh;self.a=sh['act'];self.env=sh['env'];self.T=sh['start']+t
 def s(self,l=0,h=1):return smooth(self.u,l,h)
 def z(self,l,h):return smooth(self.t,l,h)
 def speak(self,who):
  for q in self.shot['lines']:
   if q['role']!=who:continue
   w=self.t-q['at']
   if .03<w<max(.5,len(q['text'])*.25):return .5+.46*cos(28*w+sin(9*w))
  return 0
D=Clock()
def clamp(x,a=0,b=1):return max(a,min(x,b))
def smooth(x,l=0,h=1):
 u=clamp((x-l)/(h-l));return u*u*(3-2*u)
def mix(a,b,u):return a+(b-a)*u
def key(u,*pts):
 if u<=pts[0][0]:return pts[0][1]
 for (a,x),(b,y) in zip(pts,pts[1:]):
  if u<=b:return mix(x,y,smooth(u,a,b))
 return pts[-1][1]
def n(x):return str(round(x,2)) if isinstance(x,float) else str(x)
def pt(*a):return ' '.join(map(n,a))
def col(c):return 'url(#'+c[1:]+')' if c.startswith('@') else ('#'+c if c!='none' and c[0]!='#' else c)
def op(a):return f' opacity="{n(clamp(a))}"' if a<.999 else ''
def sty(c,a=1,o='',w=1):return f' fill="{col(c)}"'+op(a)+(f' stroke="{col(o)}" stroke-width="{n(w)}"' if o else '')
def g(s,x=0,y=0,k=1,rot=0,a=1,sy=None):
 if a<=.001 or not k:return ''
 ts=''
 if x or y:ts+='translate('+pt(x,y)+')'
 if rot:ts+=' rotate('+n(rot)+')'
 if k!=1 or sy!=None:ts+=' scale('+pt(k,k if sy==None else sy)+')'
 return '<g'+(' transform="'+ts+'"' if ts else '')+op(a)+'>'+s+'</g>'
def pivot(s,x,y,rot):return '<g transform="rotate('+pt(rot,x,y)+')">'+s+'</g>'
def clip(s,id):return f'<g clip-path="url(#{id})">'+s+'</g>'
def define(id,s):return f'<defs><clipPath id="{id}">'+s+'</clipPath></defs>'
def rect(x,y,w,h,c,a=1,r=0):return f'<rect x="{n(x)}" y="{n(y)}" width="{n(w)}" height="{n(h)}"'+(f' rx="{n(r)}"' if r else '')+sty(c,a)+'/>'
def full(c,a=1):return rect(-300,-300,2200,1500,c,a)
def e(x,y,rx,ry,c,a=1,o='',w=1):return f'<ellipse cx="{n(x)}" cy="{n(y)}" rx="{n(rx)}" ry="{n(ry)}"'+sty(c,a,o,w)+'/>'
def dot(x,y,r,c,a=1):return e(x,y,r,r,c,a)
def ring(x,y,r,c,w,a=1):return e(x,y,r,r,'none',a,c,w)
def p(d,c,a=1,o='',w=1):return '<path d="'+d+'"'+sty(c,a,o,w)+'/>'
def poly(coords,c,a=1,o='',w=1):return p('M'+pt(*coords)+'Z',c,a,o,w)
def line(coords,c,w=2,a=1):return p('M'+pt(*coords),'none',a,c,w)
def curve(d,c,w=2,a=1):return p(d,'none',a,c,w)
def grad(id,colors,d='v'):
 tag='radialGradient' if d=='r' else 'linearGradient'
 at={'r':'','v':' x2="0%" y2="100%"','h':'','d':' x2="100%" y2="100%"'}[d]
 st=f'<{tag} id="{id}"{at}>'
 for i,co in enumerate(colors.split()):
  c,_,a=co.partition('/')
  st+=f'<stop offset="{round(i/(len(colors.split())-1),3)}" stop-color="#{c}" stop-opacity="{a or 1}"/>'
 return st+f'</{tag}>'
@lru_cache(None)
def defs():
 return '<defs>'+''.join(grad(*x) for x in [
 ('dawn','2e5166 91a6a3 f9cc86 f9ae6e d98b5b'),('eve','1c3244 805765 c2855a f3bc75 cc6f48'),('blue','122239 254964 537992 a1babc'),('night','091420 142d42 285469 416677'),('rain','253748 567080 94a8a8 576b74'),('cold','224555 759899 ccd4bd c4bd97'),('air','1b3244 395e74 b7b8a7 ffeaaf edaf6c'),
 ('far1','416175 8ba4ac c6cdc1'),('far2','253e53 41677a 93acae'),('far3','142632 244356 64838b'),('mist','d7e8df/0 d7e8df/.6 d7e8df/0'),('inkmist','09212d/0 0a202a/.5 172428/0'),('noir','071018/0 060e16/.28 040b12/.89'),('hall','06151e 16303c 264955 0e202a'),('wood','150f12 39231c 160e12','h'),('soil','ae7350 57332c 281c20'),('plank','68402c 402221 24171b','h'),('frame','4d3329 241d1e 110f16','h'),('warm','482522 985436 d57d46'),('stone','536576 354859 142532'),('rock','192f3c 0b1926 08131f'),('cliff','748d96 355462 1b2c37'),('water','78949a 426772 1a3546 0b2130'),('deep','377080 144252 0a1c29'),('metal','ad8260 4d3631 896041 352629','h'),('brass','e9ad63 85603c 432d2b'),('paper','e9c58a c89664 b87a52','d'),('skin','a9533c e1a266 ffcd88','h'),('coolskin','744139 b27958 e9b479','h'),('silk','fff2bd d6c49b 928b79','d'),('silver','d0d8c2 83a2ac 6b8093 304953','d'),('axe','a5b9bc 506575 152834','h'),('vign','07101b/0 040911/0 020711/.05 010412/.46','r'),('haze','dbebe8/.46 abc9ca/.23 c8e1df/0','r'),('sun','fff4c3/.85 fdd592/.32 fed27e/.1 fac382/0','r'),('halo','fff2bf ffb449/.56 ff9c37/.14 ff7d2c/.04 ff8823/0','r'),('ember','ffe398/.63 ffb045/.27 f17833/.10 e44924/0','r'),('void','100d15/.8 0b0b13/0','r'),('beam','fff6d8/.46 edf4df/.16 dcf8fd/0'),('ray','ffc478/0 ffdba2/.57 fbe8bb/.98 ffc683/.4 ffc780/0','h'),('darkroom','0d0b10 24161b 110e12'),('fadeleft','080c14/.85 0c1620/0','h'),('faderight','0c1620/0 070c14/.92','h'),('shade','0a141a/0 06101d/.83'),('sleeve','161d29 142c39 091b25','d'),('light','fbedc5/0 f6d28a/.21 ffe3aa/0','h')
 ])+'</defs>'
def svg(body):
 return '<svg xmlns="http://www.w3.org/2000/svg" width="1600" height="900" viewBox="0 0 1600 900" stroke-linejoin="round" stroke-linecap="round">'+defs()+rect(0,0,1600,900,'0c1922')+body+rect(0,0,1600,900,'@vign',.72)+'</svg>'
def camera(body,zoom=1,x=800,y=450,dx=0,dy=0):return g(body,800+dx-zoom*x,450+dy-zoom*y,zoom)
def sun(x,y,r=82,a=1):
 return g(dot(0,0,5*r,'@sun',.9)+dot(0,0,r,'fff0bd')+dot(0,0,r*.93,'fff3cc',.6),x,y,a=a)
def mote(count=36,tone='f4e0bb',a=.55,seed=101,x0=0,y0=0,w=1600,h=880):
 rng=Random(seed);T=D.T;s=''
 for i in range(count):
  x=(rng.uniform(0,w)+T*rng.uniform(-14,14))%w
  y=(rng.uniform(0,h)-T*rng.uniform(7,29)+11*cos(T*.7+i))%h
  s+=dot(x+x0,y+y0,rng.uniform(.6,2.5),tone,a*(.58+.37*cos(T*1.7+i*13)))
 return s
def rain(num=100,intensity=.55,speed=1):
 r=Random(601);s=''
 for i in range(num):
  k=r.uniform(.5,1.6);v=k*1020*speed;x=(r.random()*1880-D.T*v*.29)%1880-90;y=(r.random()*1160+D.T*v)%1160-140
  s+=line((x,y,x-14*k,y+49*k),'bedee2',k*1.1,intensity*.28)
 return s
def spray(x,y,f=0,num=30,spread=220,v=300,c='f6d89a',seed=3):
 r=Random(seed);s=''
 for i in range(num):
  u=(f-r.random()*.12)
  if u<=0 or u>=1:continue
  vx=r.uniform(-spread,spread);vy=r.uniform(.3*v,1.15*v)
  xx=x+u*vx;yy=y-u*vy+u*u*v*1.4
  s+=line([xx,yy,xx-vx*.03,yy+.03*(vy-2.8*v*u)],c,r.uniform(1.4,5),1-u)
 return s
def crack(x,y,dx,dy,amt=1,w=8,c='0b101e',seed=134):
 r=Random(seed);s='';X=x;Y=y
 for i in range(1,16):
  f=clamp(amt*15-i+1);j=r.uniform(-1,1)*.038
  a=x+dx*i/15+dy*j;b=y+dy*i/15-dx*j
  if f<=0:break
  s+=line([X,Y,mix(X,a,f),mix(Y,b,f)],c,w*(1-i/18))
  if i%4==1:s+=line([X,Y,X+dx*.05+dy*.078*f,Y+dy*.05-dx*.078*f,X+dx*.14+dy*.093*f,Y+dy*.14-dx*.093*f],c,w*.26,f)
  X=a;Y=b
 return s
def strip(x0,y0,x,y,w,c,a=1,tip=.8):
 b=atan2(y-y0,x-x0);u=sin(b)*w;v=-cos(b)*w
 return poly((x0+u,y0+v,x+u*tip,y+v*tip,x-u*tip,y-v*tip,x0-u,y0-v),c,a)
def ripple(x,y,rx,ry,k=1):
 return ''.join(e(x,y,(.25+((D.T*.46+i/3)%1))*rx,(.25+((D.T*.46+i/3)%1))*ry,'none',(.9-.86*((D.T*.46+i/3)%1))*k,'c7dfcc',1.8) for i in range(3))
def mist(y,k=1,a=.6):
 s=''
 for i in range(3):
  x=((-D.T*(8+3*i)+690*i+330)%2120)-240
  s+=e(x,y+i*24+9*sin(i+D.T*.18),810*k,95*k,'@haze',a)
 return s
def blade_glint(x,y,a=1,k=1):
 return g(dot(0,0,65,'@sun')+poly((-68,0,-3,-2,0,-21,3,-2,73,0,2,2,0,16,-2,2),'fffada'),x,y,k,a=a)
