"""只读核对项目内证据。--sources 追加原件哈希比对，限定指定的 08 工程与画稿。"""
from pathlib import Path
import csv,hashlib,json,os,subprocess,sys,re
R=Path(__file__).resolve().parents[1];O=R/'运行记录/1218'
os.chdir(R)
for k in ['TMP','TEMP','TMPDIR']:os.environ[k]=str(R/'缓存')
assert __debug__, '须启用断言'
def rows(p):
 with Path(p).open(encoding='utf-8-sig',newline='') as f:return list(csv.DictReader(f))
def sha(p):return hashlib.sha256(Path(p).read_bytes()).hexdigest().upper()
def obj(p):return json.loads(Path(p).read_text('utf8'))
def cmd(*args):return subprocess.check_output(args,creationflags=0x08000000)
def inside(p):
 p=Path(p).resolve()
 assert p.is_relative_to(R) and p.is_file() and p.stat().st_size,p
 return p
old=Path(r'inputs/game')
art=Path(r'inputs/snapshot')
manifest=rows(R/'源样校验.csv')
assert len(manifest)==176 and len(set(r['文件'] for r in manifest))==176
for r in manifest:
 assert r['文件']!='P02.png'
 assert sha(inside(R/'源样'/r['文件']))==r['SHA256'].upper(),r
 if '--sources' in sys.argv:
  p=Path(r['来自']).resolve()
  assert p.is_relative_to(old) or (p.parent==art and p.name in ('P01.png','P01b.png','P02a.png','P02L.png'))
  assert sha(p)==r['SHA256'].upper(),r
for v in rows(R/'备份-修改前/SHA256.csv'):
 name=Path(v['Path']).name
 assert sha(inside(R/'备份-修改前'/name))==sha(inside(R/name))==v['Hash']
d=json.loads((O/'数据.js').read_text('utf8').removeprefix('window.TAKE=').strip().removesuffix(';'))
sc=d['scenes']
assert len(sc)==33 and len(obj(O/'实测摘要.json')['checks'])==76 and obj(O/'验台.json')['count']==166
assert 'TRACE END' in (O/'Godot.log').read_text('utf8')
assert not re.search(r'ERROR|WARNING', (O/'Godot.log').read_text('utf8'))
assert len(rows(O/'P03/事件对照.csv'))==24
assert len(rows(O/'P03/实际出镜.csv'))==369
assert len(rows(O/'P18/挂壁手点.csv'))==65
for direction in ('左','右'):
 for x in rows(O/('P02/持斧'+direction+'跑帧表.csv')):
  assert sha(inside(O/'P02'/('跑步'+direction)/x['PNG']))==x['SHA256'].upper()
for f in [f for group in d['frames'].values() for f in group]:
 inside(R/f['path'])
res=rows(R/'结果.csv')
assert [r['编号'] for r in res]==['P02','P03','P18']
print('源样',len(manifest),'原件比对', '--sources' in sys.argv,'动作台',len(sc),'段','测点与帧表 76 项，页面 166 项已有记录')
total=0
for row,N,steps in zip(res,[2282,3856,3684],[797,964,1228]):
 job=row['编号'];folder=O/job
 for f in row['证据'].split('|'):assert Path(f).is_absolute() and inside(f)
 for link in re.findall(r'\]\(([^)]+)\)',(folder/'验收.md').read_text('utf8')):
  p=(folder/link.split('#')[0]).resolve()
  assert p.is_relative_to(R) and p.exists(),p
 ids={k for k,s in sc.items() if s['job']==job}
 detail=rows(folder/'逐步测点.csv');table=rows(folder/'时间表.csv')
 assert len(detail)==steps
 for key in ids:
  t=[r for r in detail if r['场景']==key];s=sc[key]['rows']
  assert len(t)==len(s) and all(int(v['第几步0起'])==n and v['片段']==s[n]['k'] and int(v['帧0起'])==s[n]['i'] for n,v in enumerate(t))
  pos=0
  for v in (v for v in table if v['场景']==key):
   start=int(v['起步0起']);stop=int(v['止步含'])+1
   assert start==pos and all(q['k']==v['片段'] and q['i']==int(v['帧0起']) for q in s[start:stop])
   pos=stop
  assert pos==len(t)
 movie=inside(folder/'试演.mp4')
 v=json.loads(cmd('ffprobe','-v','error','-show_entries','stream=codec_name,width,height,r_frame_rate,nb_frames,pix_fmt,duration','-of','json',str(movie)))['streams'][0]
 assert v['codec_name']=='h264' and (v['width'],v['height'],v['r_frame_rate'],v['pix_fmt'])==(1280,720,'60/1','yuv420p')
 idx=rows(folder/'录像索引.csv');pos=0
 for t in idx:
  assert int(t['首帧0起'])==pos
  assert int(t['物理步数'])==len(sc[t['场次']]['rows'])
  pos+=round(int(t['物理步数'])/float(t['倍速']))
  assert pos==int(t['末帧含'])+1 and abs(pos/60-float(t['止秒不含']))<.0001
 assert {t['场次'] for t in idx}==ids and N==pos==int(v['nb_frames'])
 decode=cmd('ffmpeg','-v','error','-xerror','-nostdin','-threads','2','-i',str(movie),'-progress','pipe:1','-f','null','-').decode('utf8')
 assert 'progress=end' in decode and int(re.findall(r'^frame=(\d+)',decode,re.M)[-1])==N
 print(job,len(ids),'段',steps,'步',N,'帧',v['duration'],'秒',sha(movie))
 total+=N
print('完整解码通过',total,'帧，全部索引、时间段、原画路径、验收链接和证据存在')

