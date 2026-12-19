from pathlib import Path,PurePosixPath
import zipfile,hashlib,json,os,sys
game=Path(__file__).resolve().parent
root=game.parent
def sha(p):
 with p.open('rb') as f:return hashlib.file_digest(f,'sha256').hexdigest()
def original():
 for p,s in [(root.parent/'云钟山境/双击游玩.html','252c386ac68c8939d297e341c4bf6adb91956bc8fa8ee0f4e8ac2bf1d1c69d15'),(root/'云钟山境-高模/双击游玩.html','9053ce85119121ae8f64de5a283dfc849fdd0707931c8c9a680c7ae25c3064cd')]:
  assert sha(p)==s,p
original()
if len(sys.argv)>1 and sys.argv[1]=='核对':
 print('Both original HTML hashes match')
 for p in ['云钟山境-流畅即玩版.zip','云钟山境-轻行源码.zip']:
  q=root/p
  expected=json.loads((game/'复验'/(q.stem+'校验.json')).read_text('utf8'))
  assert sha(q)==expected['sha256']
  with zipfile.ZipFile(q) as z:assert z.testzip() is None
 print('Both archives match')
 sys.exit()
source=len(sys.argv)>1 and sys.argv[1]=='源码'
out=root/('云钟山境-轻行源码.zip' if source else '云钟山境-流畅即玩版.zip')
assert not out.exists(),out
folder='轻量优化' if source else '云钟山境-轻行版'
allow=['先读我.txt','素材来源.md','源码/three-LICENSE.txt','构建工具/meshoptimizer/LICENSE.md']
if source:
 allow+=['工程说明.md','同路帧测.py','机位复查.py','离线通关.py','对比录制.py','封包.py','效能汇总.py','回读与换档.py','交错帧测.py']
 for sub in ['源码','构建工具/meshoptimizer']:
  for p in (game/sub).glob('*'):
   if p.is_file() and p.suffix in ['.js','.mjs','.cjs','.json','.html','.md','.py','.ts'] and p.name not in ['benchmark.js','wasi_trace.js','meshopt_decoder_reference.js']:allow.append(p.relative_to(game).as_posix())
 for p in (game/'复验').glob('*-low-?.json'):allow.append(p.relative_to(game).as_posix())
else:allow+=['双击游玩.html']
entries={k:game/k for k in sorted(set(allow))}
if source:
 model=root/'云钟山境-高模'/'模型'
 for k in ['古钟母体.glb','山中坐像.glb']:entries['模型/'+k]=model/k
 for p in (model/'岩石材质').glob('*'):
  if p.suffix in ['.jpg','.json']:entries['模型/岩石材质/'+p.name]=p
 assert sum(p.suffix=='.jpg' for p in entries.values())==6
for p in entries.values():assert p.is_file() and not p.is_symlink(),p
files={k:sha(v) for k,v in entries.items()}
tmp=out.with_suffix('.part')
with zipfile.ZipFile(tmp,'x',compression=zipfile.ZIP_DEFLATED,compresslevel=4) as z:
 for k,p in entries.items():z.write(p,folder+'/'+k)
 z.writestr(folder+'/SHA256SUMS.txt',''.join(v+'  '+k+'\n' for k,v in files.items()))
test=game/'复验'/('解压源码' if source else '解压试玩')
test.mkdir(exist_ok=False)
assert not test.is_symlink() and test.resolve().parent==(game/'复验').resolve()
with zipfile.ZipFile(tmp) as z:
 assert len(z.infolist())==len(files)+1 and not z.testzip()
 for k in z.namelist():
  a=PurePosixPath(k)
  assert not a.is_absolute() and '..' not in a.parts and a.parts[0]==folder
  assert (test/k).resolve().is_relative_to(test) and not (test/k).exists()
  fn=Path(z.extract(k,test))
  if fn.name!='SHA256SUMS.txt':assert sha(fn)==files[a.relative_to(folder).as_posix()],k
os.rename(tmp,out)
summary=dict(archive=out.name,bytes=out.stat().st_size,sha256=sha(out),files=len(files)+1,checked_sha256=len(files),crc='OK',html_hash=sha(game/'双击游玩.html'))
(game/'复验'/(out.stem+'校验.json')).write_text(json.dumps(summary,indent=2,ensure_ascii=False),'utf8')
print(summary,flush=True)
