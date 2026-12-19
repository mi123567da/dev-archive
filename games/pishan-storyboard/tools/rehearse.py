"""Play and edit from extracted archives. Proofs and scratch edits stay under 制作/打包验收."""
from boxes import *
import json,csv
from PIL import Image
from pathlib import Path
import xml.etree.ElementTree as ET
from pypdf import PdfReader
import av,cv2,numpy as np,soundfile as sf
D=U/'复演';D.mkdir(exist_ok=True)
def test_references(home,first):
 from audiorev import sha
 from collections import Counter
 data=json.loads((WD/'数据.json').read_text(encoding='utf8'))
 shots=data['shots'];ids=[s['id']for s in shots]
 st=home/'剧本与提示词'
 fixed=st/'固定八秒版'
 table=list(csv.reader((fixed/'投片与剪接.csv').open('r',encoding='utf-8-sig',newline='')))[1:]
 assert len(table)==125
 for row in table:
  txtfile=fixed/row[-2];assert txtfile.stem.startswith(row[1]+'-')
  assert txtfile.read_text(encoding='utf-8-sig').strip()==row[-1].strip(),row[0]
 for folder,ext in [('单镜','mp4'),('构图','jpg'),('构图','svg')]:assert {f.stem for f in(home/folder).glob('*.'+ext)}==set(ids)
 checks=json.loads((WD/'screening/单镜/verified.json').read_text(encoding='utf8'))
 r={s['id']:s for s in checks}
 names=Counter()
 for s in shots:
  k=s['id'];im=home/'构图'/(k+'.jpg')
  assert r[k]['sha256']==sha(home/'单镜'/(k+'.mp4'))
  assert next((st/'逐镜提示词').glob(k+'-*.txt')).read_text(encoding='utf-8-sig').strip()==s['prompt'].strip()
  with Image.open(im)as x:assert x.size==(1280,720);x.verify()
  for key in s['refs']:
   assert (home/'参考图'/(key+'.png')).is_file()
   names[key]+=1
 bypack={}
 for file in (home/'参考图').glob('*.png'):
  with Image.open(file)as x:
   assert x.format=='PNG' and min(x.size)>500;size=x.size;x.verify()
  assert (st/'参考图原词'/(file.stem+'.txt')).read_text(encoding='utf-8-sig').strip()
  bypack[file.name]=list(size)
 assert len(bypack)==52
 fixed_zh={s[0]:s[-1].strip() for s in table}
 presets=['1904','0501','1706','1707']
 for k in presets:
  fd=next(f for f in first.iterdir()if k in f.name and f.is_dir())
  assert sha(fd/('有声预演-'+k+'.mp4'))==r[k]['sha256']
  assert sha(fd/'构图.jpg')==sha(home/'构图'/(k+'.jpg'))
  g=next(x for x in shots if x['id']==k)
  for ref in g['refs']:assert sha(fd/(ref+'.png'))==sha(home/'参考图'/(ref+'.png'))
  assert (fd/'固定8秒.txt').read_text(encoding='utf8').strip()==fixed_zh[k]
  assert sha(fd/'固定8秒·英文备选.txt')==sha(st/'先拍四镜·英文备选'/(k+'.txt'))
  assert (fd/'原时长.txt').read_text(encoding='utf8').strip()==g['prompt'].strip()
 assert sha(first/'两道门.mp4')==sha(home/'两道门.mp4')
 papers={}
 for file in home.rglob('*.pdf'):
  p=PdfReader(str(file))
  good=json.loads((WD/'tmp/pdfs'/(file.stem+'.json')).read_text(encoding='utf8'))
  assert len(p.pages)==good['pages']and not good['issues']
  papers[file.name]=len(p.pages)
  assert (p.pages[0].extract_text()or'').strip()and(p.pages[-1].extract_text()or'').strip()
 assert sum(papers.values())==170
 facts=dict(shots=len(checks),pages=papers,fixed=len(table),reference_files=bypack,spent_shots=['0205','1903'],future=presets)
 (D/'books.json').write_text(json.dumps(facts,ensure_ascii=False,indent=1),encoding='utf8')
 print('verified books and starter',len(names),sum(names.values()),papers,flush=True)
def web(home):
 import uiqa,extraqa,snapclip
 W=D/'web';W.mkdir(exist_ok=True)
 extraqa.U=W;extraqa.TEMP=uiqa.TEMP
 uiqa.DEMO=extraqa.DEMO=home;uiqa.uri=(home/'导演手册.html').as_uri()
 uiqa.WORK=W
 extraqa.TRIALS=home/'两道门'
 extraqa.pages=[home/'打开礼物.html',home/'开拍清单.html',home/'两道门/Flow试拍笔记.html']
 links=extraqa.clean_links()
 extraqa.log('links restored',links)
 s=json.loads((WD/'数据.json').read_text(encoding='utf8'))
 with uiqa.sync_playwright()as pw:
  b=uiqa.open_browser(pw)
  try:
   for n in [extraqa.theatre,extraqa.listtest,extraqa.touch,uiqa.desktop,uiqa.mobile]:
    if n.__module__=='uiqa':n(b,s)
    else:n(b)
    assert not (uiqa.errors or uiqa.network or uiqa.missing),(uiqa.errors[:4],uiqa.network[:2],uiqa.missing[:3])
    (D/'web.json').write_text(json.dumps(uiqa.report,ensure_ascii=False,indent=1),encoding='utf8')
  finally:b.close()
 snapclip.playclip(home,W/'独立镜头',True)
 print('browser from restored copy OK',flush=True)
def command(args,folder=None):
 x=sp.run(list(map(str,args)),cwd=folder,stdout=sp.PIPE,stderr=sp.STDOUT,encoding='utf8',errors='replace',stdin=sp.DEVNULL)
 print(x.returncode,' '.join(x.stdout.split())[-330:],flush=True)
 if x.returncode:raise ValueError(x.stdout[-800:])
 return x.stdout
def edit(p):
 from edges import extract,delta
 import shutil
 from xml.etree import ElementTree
 phone=str(sys.executable)
 short=command([phone,'-I','-B','-X','utf8','接片.py','--flow','--check'],p)
 assert '2 条' in short
 a=D/'真实接片';a.mkdir(exist_ok=True)
 out=a/'仅第十九章'
 files=D/'本地来片';files.mkdir(exist_ok=True)
 cp(restored('home')/'单镜/1904.mp4',files/'1904.mp4')
 log=command([phone,'-I','-B','-X','utf8','接片.py','--flow','--chapter','19','--source',files,'--output',out],p)
 assert '2 条'in log and '2568' in log
 result=max(out.glob('*.mp4'),key=lambda f:f.stat().st_mtime)
 info=good(result,107)
 assert len(info['chapters'])==1
 got=extract(result);base=extract(p/'试拍/1903.mp4');tail=extract(files/'1904.mp4')
 assert len(got)==2568 and len(base)==192 and len(tail)==72
 diffs=[delta(got[13*24+i],x) for i,x in enumerate(base)]
 added=[delta(got[21*24+i],tail[i//2])for i in range(144)]
 assert max(diffs)<5 and max(added)<5
 g=sp.check_output(['ffmpeg','-nostdin','-v','error','-xerror','-i',str(result),'-vn','-ac','1','-ar','48000','-f','f32le','-'])
 y=np.frombuffer(g,dtype='float32')
 with sf.SoundFile(p/'声音/全片.wav')as snd:
  snd.seek(817*48000);z=snd.read(107*48000,dtype='float32').mean(axis=1)
 corr=float(np.corrcoef(y[:len(z)],z)[0,1]);assert corr>.99
 print('delivery rehearsal',round(max(diffs),5),round(max(added),5),round(corr,7),flush=True)
 reedit=D/'绘画';reedit.mkdir(exist_ok=True);src=p/'矢量绘制'
 outputs={}
 for key,j in [('0205',88),('1706',38),('1903',74)]:
  sub=reedit/key
  if not sub.exists():command([phone,'-B','-X','utf8','导出画格.py',key,'--output',sub],src)
  assert len(list(sub.glob('*.svg')))==96
  for f in sub.glob('*.svg'):ElementTree.parse(f)
  ref=restored('home')/'构图'/(key+'.svg')
  assert checksum(ref)==checksum(sub/(f'{j:04d}.svg')),key
  outputs[key]=checksum(ref)
 # Render from the extracted code working in a disposable copy. The lockfile must suffice offline.
 panel=D/'运行绘制'
 if not panel.exists():shutil.copytree(src,panel)
 if not (panel/'.runtime/node_modules').is_dir():
  command([shutil.which('npm.cmd'),'ci','--prefix','.runtime','--ignore-scripts','--offline','--no-fund','--no-audit'],panel)
 command([phone,'-B','-X','utf8','render.py','1706','--cpu'],panel)
 pp=next((panel/'rushes').glob('1706-*.mp4'));v=good(pp,8,12,False)
 e=extract(pp);ref=extract(restored('home')/'单镜/1706.mp4')
 vals=[delta(u,v)for u,v in zip(e,ref)];assert len(vals)==96 and max(vals)<3.5
 # Regenerate the director page in a disposable location and verify exact content.
 qq=D/'再生成的手册.html'
 command([phone,'-I','-B','-X','utf8','导演手册生成器.py','数据.json',qq],p/'制作')
 assert checksum(qq)==checksum(restored('home')/'导演手册.html')
 (D/'edit.json').write_text(json.dumps(dict(secs=107,frames=2568,flow=max(diffs),vector=max(added),audio=corr,svg=outputs,raster=max(vals),director=True),ensure_ascii=False,indent=1),encoding='utf8')
 print('editor verified',len(vals),max(vals),flush=True)
def main():
 cv2.setNumThreads(1)
 if 'books'in sys.argv:test_references(restored('home'),restored('4'))
 if 'web'in sys.argv:web(restored('home'))
 if 'edit'in sys.argv:edit(restored('edit'))
if __name__=='__main__':main()

