from prints import *
import importlib,pypdf
from PIL import ImageDraw,ImageStat
fp=importlib.import_module('pypdf'+'ium2')
def squash(s):
 return ''.join(s.strip().split())
def test(p,tag,keep,x,rows,sc=.29,allpng=False):
 base=TMP/tag;base.mkdir(exist_ok=True)
 f=fp.PdfDocument(p);read=pypdf.PdfReader(p);rec=[];sn=[];texts=[]
 for i,pg in enumerate(f):
  nn=i+1;w,h=pg.get_size()
  hi=(nn in keep or allpng)
  raw=pg.render(scale=2 if allpng else 1.5 if hi else sc).to_pil().convert('RGB')
  if hi:raw.save(base/(str(nn)+'.jpg'),quality=92,optimize=True,subsampling=0)
  if allpng:
   k=next((OUT/'结构图').glob(f'{nn:02d}*.svg'))
   raw.save(k.with_suffix('.png'),compress_level=6)
  w,h=round(sc*w),round(sc*h)
  raw=raw.resize((w,h),Image.Resampling.LANCZOS)
  if i%(rows*x)==0:sheet=Image.new('RGB',(x*(w+5)+5,min(math.ceil((len(f)-i)/x),rows)*(h+5)+5),(122,136,147))
  k=i%(rows*x);sheet.paste(raw,((k%x)*(w+5)+5,(k//x)*(h+5)+5))
  if k+1==rows*x or i+1==len(f):sheet.save(TMP/(tag+'-'+str(i//(x*rows))+'.jpg'),quality=89,subsampling=0)
  st=ImageStat.Stat(raw.convert('L'))
  assert st.stddev[0]>13,(i,st.stddev[0])
  text=read.pages[i].extract_text();norm=squash(text);texts.append(norm)
  if any(x in text for x in ['□','�','{{'+'SECRET','{{'+'PERSON','\0']):sn.append((i,'unicode'))
  if tag=='boards' and i>1:
   s=S[i-2]
   for v in ['prompt','id','name','lens','sound','refnote','why']:
    if squash(s[v]) not in norm:sn.append((i,v,s[v][:30]))
   for v in s['beats']:
    if squash(v) not in norm:sn.append((i,'beats',v))
  rec.append(dict(page=nn,chars=len(norm),std=round(st.stddev[0],1)))
  pg.close()
 if tag=='script':
  full=''.join(texts[2:])
  for l in (DOC/'劈山·电影剧本.md').read_text(encoding='utf8').split('---',1)[-1].splitlines():
   l=squash(l.replace('*','').replace('#',''))
   if l and l!='---' and l not in full:sn.append(('script',l))
 if tag=='cat':
  for nm in NAMES:
   if nm not in ''.join(texts):sn.append(('cat',nm))
 print(tag,len(rec),'pages',sum(t['chars']for t in rec),'chars',len(sn),'issues',sn[:6],flush=True)
 (TMP/(tag+'-check.json')).write_text(json.dumps({'stats':rec,'issues':sn},ensure_ascii=False,indent=1),encoding='utf8')
 return sn
def main():
 sn=[]
 if len(sys.argv)==1 or 'books' in sys.argv:
  sn+=test(DOC/'劈山·电影剧本.pdf','script',[1,2,3,4,5,19,21,22],6,4,.316)
  sn+=test(DOC/'参考图联系表.pdf','cat',[1,2,6,10],5,2,.385)
  keep=[1,2,3]+[j+3 for j,x in enumerate(S) if x['id']in['0205','0204','1003','1706','1903','1914']]
  sn+=test(DOC/'全片分镜册.pdf','boards',keep,8,4,.208)
 if 'plan' in sys.argv:sn+=test(OUT/'结构图.pdf','plan',[],2,4,.475,True)
 assert not sn,len(sn)
if __name__=='__main__':main()

