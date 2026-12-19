"""Offline print editions. Dimensions in page points, origin upper left for illustrations."""
from ink import WD,OUT,SHOTS,STORY
from pathlib import Path
from reportlab.pdfgen import canvas
from reportlab.lib.colors import HexColor
from reportlab.pdfbase import pdfmetrics as typ
from reportlab.pdfbase.ttfonts import TTFont
from reportlab.lib.utils import ImageReader
from PIL import Image
import re,math,base64,html,json,sys,os,collections,io,unicodedata,functools
DOC=OUT/'剧本与提示词';TMP=WD/'tmp'/'pdfs';TMP.mkdir(exist_ok=True,parents=True)
DATA=json.loads((WD/'数据.json').read_text(encoding='utf8'))
S=DATA['shots'];ID={x['id']:x for x in S};C=DATA['chapters'];NAMES=DATA['refnames']
IM=OUT/'构图';R=OUT/'参考图';V=OUT/'预览'
INK='#172931';DEEP='#0F2029';DARK='#0B1720';CREAM='#FAF6EC';LIGHT='#FFF8E7';PAPER='#F7F2E7';LINE='#D4CEBE';SUB='#53656A';BRICK='#9E402C';GOLD='#E5B978';BLUE='#80B8C2';RUST='#EB9A6D';MIST='#B4C8CA';WHITE='#FFFDF9'
FN={'m':'msyh.ttc','b':'msyhbd.ttc','s':'simsun.ttc','k':'simkai.ttf'}
for k,f in FN.items():typ.registerFont(TTFont(k,'C:/Windows/Fonts/'+f))
def dur(t):
 k=int(t);return f'{k//60:02d}′{k%60:02d}″'
def img(k,hi=False):
 return IM/(k+'.jpg') if k.isnumeric() else (R/(k+'.png') if hi else V/(k+'.jpg'))
def width(t,f,z):return typ.stringWidth(str(t),f,z)
def lines(text,w,font,size):
 out=[];tail='。！），、》〉；？…“」】．”‘’％'
 for part in str(text).splitlines():
  if not part:out.append('');continue
  m='';prior=len(out)
  for seg in re.findall(r'[A-Za-z0-9_/.-]+|.',part):
   if len(m) and width(m+seg,font,size)>w:
    if seg in tail and m:
     temp=m[-1];m=m[:-1];out.append(m.rstrip());m=temp+seg
    elif m[-1] in '《“「（【':out.append(m[:-1].rstrip());m=m[-1]+seg
    else:out.append(m.rstrip());m=seg.lstrip()
   else:m+=seg
  if m and len(out)>prior and width(m,font,size)<min(10*size,w*.225):
   prev=out[-1]
   for idx in [i+1 for i,c in reversed(list(enumerate(prev))) if c in '，。！？」”）｜、' and i>=max(1,len(prev)*.48)]:
    nextline=prev[idx:]+m
    if min(10*size,w*.225)<=width(nextline,font,size)<w:
     m=nextline;out[-1]=prev[:idx];break
  if m:out.append(m.rstrip())
 return out
def clean(s):return html.escape(str(s),quote=True)
def cm(c):return HexColor(c)
FACES={'s':'SimSun, Noto Serif SC, serif','k':'KaiTi, STKaiti, Noto Serif SC, serif','m':'微软雅黑, PingFang SC, Noto Sans SC, sans-serif','b':'微软雅黑, PingFang SC, Noto Sans SC, sans-serif'}
def att(n):return str(round(float(n),3))
def pts(ls):return ' '.join(att(x)+','+att(y) for x,y in ls)
class Press:
 def __init__(self,name,w,h,title,vector=None):
  self.path=Path(name);self.w=w;self.h=h;self.n=0;self.title=title
  self.vec=vector;self.bad=[];self.attr=collections.Counter();self.fx=''
  self.pdf=canvas.Canvas(str(name),pagesize=(w,h),pageCompression=1)
  self.pdf.setTitle('劈山　·　'+title);self.pdf.setAuthor('《劈山》创作组');self.pdf.setSubject('沉香劈山救母　·　'+title)
  self.pdf.setCreator('劈山 / 场记与美术')
  self.pdf.setViewerPreference('DisplayDocTitle','true')
  if vector:Path(vector).mkdir(exist_ok=True)
 def page(self,title='',bg=PAPER,outline=True):
  if self.n:self.end()
  self.n+=1;self.current=title;self.buf=[]
  self.rect(0,0,self.w,self.h,bg)
  if title and outline:
   key='p'+str(self.n);self.pdf.bookmarkPage(key);self.pdf.addOutlineEntry(title,key,0,closed=False)
 def end(self):
  self.pdf.showPage()
  if self.vec:
   svg=f'<svg xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink" width="{self.w*2}" height="{self.h*2}" viewBox="0 0 {self.w} {self.h}"><title>{clean(self.current)}</title>'+''.join(self.buf)+'</svg>'
   (Path(self.vec)/(f'{self.n:02d}　{self.current}.svg')).write_text(svg,encoding='utf8')
  self.buf=[]
 def done(self):
  self.end();self.pdf.save()
  print(self.path.name,self.n,'pages',self.path.stat().st_size,'bytes | check',len(self.bad),self.bad[:6],flush=True)
  (TMP/(self.path.stem+'.json')).write_text(json.dumps(dict(pages=self.n,issues=self.bad),ensure_ascii=False),encoding='utf8')
 def emit(self,s):
  if self.vec:self.buf.append(s)
 def rect(self,x,y,w,h,c):
  self.pdf.setFillColor(cm(c));self.pdf.rect(x,self.h-y-h,w,h,fill=1,stroke=0)
  self.emit(f'<rect x="{x}" y="{y}" width="{w}" height="{h}" fill="{c}"/>')
 def ln(self,x,y,xx,yy,c=LINE,w=1,dash=()):
  p=self.pdf;p.setStrokeColor(cm(c));p.setLineWidth(w);p.setDash(list(dash));p.line(x,self.h-y,xx,self.h-yy);p.setDash([])
  dash_str=' stroke-dasharray="'+' '.join(map(str,dash))+'"' if dash else ''
  self.emit(f'<path d="M{x} {y}L{xx} {yy}" stroke="{c}" stroke-width="{w}"{dash_str} fill="none"/>')
 def dot(self,x,y,r,c,stroke='',lw=1):
  p=self.pdf
  if c:p.setFillColor(cm(c))
  if stroke:p.setStrokeColor(cm(stroke));p.setLineWidth(lw)
  p.circle(x,self.h-y,r,fill=int(bool(c)),stroke=int(bool(stroke)))
  self.emit(f'<circle cx="{x}" cy="{y}" r="{r}" fill="{c or "none"}" stroke="{stroke or "none"}" stroke-width="{lw}"/>')
 def poly(self,ls,c):
  p=self.pdf;path=p.beginPath()
  for i,(x,y) in enumerate(ls):(path.lineTo if i else path.moveTo)(x,self.h-y)
  path.close();p.setFillColor(cm(c));p.drawPath(path,fill=1,stroke=0)
  self.emit(f'<polygon points="{pts(ls)}" fill="{c}"/>')
 def arrow(self,x,y,xx,yy,c,w=2.8,s=9,dash=()):
  phi=math.atan2(yy-y,xx-x);dx=math.cos(phi)*s;dy=math.sin(phi)*s
  self.ln(x,y,xx-.75*dx,yy-.75*dy,c,w,dash)
  self.poly([(xx,yy),(xx-dx-dy*.6,yy-dy+dx*.6),(xx-dx+dy*.6,yy-dy-dx*.6)],c)
 def text(self,x,y,s,z=12,c=INK,f='m',align='l',maxw=0):
  s=str(s);w=width(s,f,z)
  if maxw and w>maxw:
   z1=z*maxw/w
   if z1<z*.8:self.bad.append((self.n,s[:16],round(z,1),round(z1,1),'shrink'))
   z=z1;w=width(s,f,z)
  if align=='c':x-=w*.5
  if align=='r':x-=w
  if x<-.2 or x+w>self.w+.2 or y-z<-1 or y>self.h+.5:self.bad.append((self.n,s[:18],x,y,w))
  p=self.pdf;p.setFillColor(cm(c));p.setFont(f,z);p.drawString(x,self.h-y,s)
  self.emit(f'<text x="{att(x)}" y="{att(y)}" fill="{c}" font-family="{FACES[f]}" font-size="{att(z)}" font-weight="{700 if f=="b" else 400}">{clean(s)}</text>')
  return w
 def para(self,x,y,w,s,z=12,lead=19,c=INK,f='m',limit=0):
  rows=lines(s,w,f,z)
  if limit and len(rows)>limit:self.bad.append((self.n,'wrap',len(rows),limit,s[:27]))
  for j,t in enumerate(rows):self.text(x,y+j*lead,t,z,c,f,maxw=w+1)
  return y+len(rows)*lead
 def pic(self,file,x,y,w,h=None):
  file=Path(file);h=h if h is not None else w*9/16;p=self.pdf
  # Uniform fit for all photographs. Transparent title files are the only non-rectangular images.
  with Image.open(file) as im:iw,ih=im.size
  k=min(w/iw,h/ih);dx=(w-iw*k)*.5;dy=(h-ih*k)*.5
  p.drawImage(str(file),x+dx,self.h-y-h+dy,width=iw*k,height=ih*k,mask='auto')
  if self.vec:
   mime='png' if file.suffix=='.png' else 'jpeg';b=base64.b64encode(file.read_bytes()).decode('ascii')
   self.emit(f'<image x="{x}" y="{y}" width="{w}" height="{h}" preserveAspectRatio="xMidYMid meet" xlink:href="data:image/{mime};base64,{b}"/>')
 def top(self,small,title,sub='',dark=False):
  c1=LIGHT if dark else INK;c2=GOLD if dark else BRICK;c3=MIST if dark else SUB
  w=self.w
  self.text(39,33,'劈  山     /     '+self.title,10,c2,'b')
  self.text(w-39,33,small,10,c3,'m','r')
  self.ln(39,46,w-39,46,'#42545B' if dark else LINE,.65)
  self.text(38,83,title,26,c1,'b',maxw=w-78)
  if sub:self.text(40,107,sub,12,c3,maxw=w-80)
 def foot(self,label,dark=False):
  col=MIST if dark else SUB;h=self.h
  self.ln(39,h-43,self.w-39,h-43,'#42545B' if dark else LINE,.65)
  self.text(39,h-21,label,9.1,col,'m',maxw=self.w-150)
  self.text(self.w-39,h-20,f'{self.n:02d}',11,GOLD if dark else BRICK,'b','r')
def front(a,cover,sub,tag,photograph=True):
 a.page('劈山　'+a.title,DARK)
 w=a.w;h=a.h;g=w*.07
 a.text(g,.075*h,'沉 香 劈 山 救 母',w*.016,GOLD,'b')
 a.text(w-g,.075*h,tag,w*.015,MIST,'m','r')
 a.ln(g,.094*h,w-g,.094*h,'#42565F',.8)
 a.pic(WD/'edit/title.png',g-21,h*.102,w*.45,h*.18)
 a.text(w-g,h*.235,a.title,w*.037,LIGHT,'b','r')
 a.text(w-g,h*.267,sub,w*.016,MIST,'m','r',maxw=w*.48)
 a.pic(img(cover,True),0,h*.323,w)
 a.text(g,h*.809,'“'+('那她一个人，怕不怕？' if cover=='GRIP' else '听不见，我就等。' if cover in ('STRIKE','1706') else '有什么话，就在这儿说吧。')+'”',w*.038,LIGHT,'k')
 a.ln(g,h*.88,w-g,h*.88,'#42565F',.8)
 a.text(g,h*.918,'华 山 南 麓    /    电 影 分 镜 版',w*.015,GOLD,'m')
 a.text(w-g,h*.918,'十五分二十四秒',w*.015,MIST,'m','r')
def timeplace(start,duration):
 return dur(start)+'  —  '+dur(start+duration)

