"""Boundary and refusal checks for the offline editor. Fixtures are kept out of delivery."""
from postkit import *
import cv2 as cv
from tempfile import TemporaryDirectory
from types import SimpleNamespace
X=V/'boundaries';X.mkdir(exist_ok=True)
def cli(*opts,fail='',run=True):
 args=[sys.executable,'-I','-B','-X','utf8',str(ROOT/'接片.py'),*map(str,opts)]
 if not run:args+=['--check']
 a=sp.run(args,stdout=sp.PIPE,stderr=sp.STDOUT,stdin=sp.DEVNULL,encoding='utf8')
 if fail:
  assert a.returncode!=0 and fail in a.stdout,(a.returncode,a.stdout[-600:])
  print('rejected',fail,flush=True)
 else:
  if a.returncode:raise ValueError(a.stdout[-1000:])
  print('accepted',a.stdout[-214:],flush=True)
 return a.stdout
def install(s,k,v='0205',ext='.mp4'):
 src=ROOT/'试拍'/(v+'.mp4')
 cp(src,s/(k+ext))
def exercise():
 with TemporaryDirectory(dir=X)as loc:
  h=Path(loc)
  def t(k):
   s=h/k;s.mkdir();return s
  def no(k,cause):
   return cli('--source',h/k,fail=cause,run=False)
  cli('--chapter','0',fail='章节范围',run=False)
  cli('--chapter','20',fail='章节范围',run=False)
  cli('--source',t('none'),fail='没有找到')
  install(t('unknown'),'B03');no('unknown','文件名要用四位镜号')
  install(t('dup'),'1904');install(h/'dup','1904','1903','.mov');no('dup','两份素材')
  install(t('half'),'1502a');no('half','同时存在')
  install(t('all'),'1502');install(h/'all','1502a');install(h/'all','1502b');no('all','请只留一种')
  install(t('tooShort'),'1502');no('tooShort','短于镜长')
  i=t('pick')
  install(i,'1904');install(i,'0501');install(i,'1706');install(i,'1707')
  text=cli('--source',i,'--flow',run=False);assert '本次 6 条'in text
  cli('--flow','--chapter','17','--check')
  print('boundaries OK',flush=True)
def rect():
 s=X/'frames';s.mkdir(exist_ok=True)
 for k,v in [('1502a','0205'),('1502b','1903'),('1905','0205'),('1914','1903')]:install(s,k,v)
 return s
def extract(f):
 v=cv.VideoCapture(str(f),cv.CAP_FFMPEG,[cv.CAP_PROP_N_THREADS,2])
 assert v.isOpened()
 r=[]
 while True:
  ok,x=v.read()
  if not ok:break
  r.append(cv.resize(cv.cvtColor(x,cv.COLOR_BGR2GRAY),(320,180),interpolation=cv.INTER_AREA))
 v.release();return r
def delta(x,y):return float(cv.absdiff(x[:145],y[:145]).mean())
def actual(n):
 folder=X/str(n)
 f=next(folder.glob('*.mp4'),None)
 if not f or 'redo'in sys.argv:
  cli('--source',rect(),'--chapter',n,'--flow','--output',folder,*(['--clean'] if n==15 else[]))
  f=max(folder.glob('*.mp4'),key=lambda z:z.stat().st_mtime)
 src=STORY['chapters'][n-1];st=src['start'];le=src['dur'];data=good(f,le)
 assert len(data['chapters'])==1 and float(data['chapters'][0]['start_time'])==0
 raw=extract(f);assert len(raw)==le*24
 a,b=[extract(ROOT/'试拍'/(k+'.mp4'))for k in ('0205','1903')]
 def shot(k):
  row=next(r for r in SHOTS if r['id']==k);j=(row['start']-st)*24
  return raw[j:j+row['dur']*24]
 result={'ch':n,'sec':le,'frames':len(raw)}
 if n==15:
  xv=shot('1502')
  em=[delta(x,y) for x,y in zip(xv,a[:149]+b[:91])]
  result.update(split=[149,91],around=[round(k,4) for k in em[147:151]],maximum=max(em))
  assert len(em)==240 and max(em)<4
 else:
  f1=shot('1905');f2=shot('1914')
  er1=max(delta(a[i],f1[i]) for i in range(192))
  er2=max(delta(b[i],f2[i]) for i in range(192))
  stop1=max(delta(a[-1],k)for k in f1[192:])
  stop2=[float(y.mean()) for y in f2[192:]]
  result.update(first=er1,second=er2,hold=stop1,dark=[round(a,4)for a in stop2])
  assert len(f1)==216 and len(f2)==240 and max(er1,er2,stop1)<4 and stop2[-1]<1 and np.max(np.diff(stop2))<0.1
 aout=np.frombuffer(sp.check_output(['ffmpeg','-v','error','-xerror','-i',str(f),'-vn','-ac','1','-ar','48000','-f','f32le','-']),np.float32)
 with sf.SoundFile(Z/'全片.wav')as v:
  v.seek(st*48000)
  b=v.read(le*48000,dtype='float32').mean(axis=1)
 assert len(aout)>=len(b)
 result['corr']=round(float(np.corrcoef(aout[:len(b)],b)[0,1]),7)
 assert result['corr']>.99
 (folder/'verified.json').write_text(json.dumps(result,indent=1))
 print(result,flush=True)
if __name__=='__main__':
 cv.setNumThreads(1)
 if 'pre'in sys.argv:exercise()
 for j in [15,19]:
  if str(j)in sys.argv:actual(j)

