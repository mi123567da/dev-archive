from pathlib import Path
from tempfile import TemporaryDirectory
import hashlib,zipfile,subprocess,shutil,json,os
root=Path(__file__).resolve().parent
work=root/'行走版'
qa=root/'实测/行走版'
base=Path(r'inputs/snapshot')/'云钟山境-轻行源码.zip'
delta=root/'云钟行走14-源码增量.zip'
def sha(f):return hashlib.sha256(f.read_bytes()).hexdigest()
assert not delta.exists()
assert sha(base)=='b7d41ecacd84169fe1793140bc80d99967c6409ab7d642481ecdf903bfdf6aac'
names=['源码/scenery.js','源码/index.html']
with TemporaryDirectory(prefix='差异试合-',dir=root/'临时') as loc:
 d=Path(loc).resolve()
 assert d.parent==(root/'临时').resolve() and d.name.startswith('差异试合-')
 (d/'源码').mkdir()
 with zipfile.ZipFile(base) as z:
  for k in names:(d/k).write_bytes(z.read('轻量优化/'+k))
 flags=subprocess.CREATE_NO_WINDOW|subprocess.BELOW_NORMAL_PRIORITY_CLASS
 cmd=[shutil.which('git'),'-c','core.autocrlf=false','apply','--no-index','--whitespace=nowarn']
 subprocess.run(cmd+['--check',str(work/'改动.diff')],cwd=d,creationflags=flags,check=True)
 subprocess.run(cmd+[str(work/'改动.diff')],cwd=d,creationflags=flags,check=True)
 for k in names:assert sha(d/k)==sha(work/k),k
record={'originalSource':sha(base),'originalHTML':sha(root/'临时/原轻行.html'),'candidateHTML':sha(work/'双击游玩.html'),'appliedToTemporaryCopies':True,'replacements':{k:sha(work/k) for k in names}}
(qa/'源码增量校验.json').write_text(json.dumps(record,ensure_ascii=False,indent=2),'utf8')
payload={k:(work/k).read_bytes() for k in names+['改动.diff','工程说明.md']}
payload['源码增量校验.json']=(qa/'源码增量校验.json').read_bytes()
payload['使用说明.txt']=('适用轻行 14 源码包，原包和目标页的 SHA-256 见源码增量校验.json。\n\n在独立副本中操作，保留原发行件。将源码目录里的两个文件放到轻行源码副本中相同位置，保留其余源码、模型、缓存与构建工具。在副本的源码目录中按工程说明运行 node build.cjs。\n\n也可以在全新的副本根目录中执行 git -c core.autocrlf=false apply 改动.diff，两种方式任选一种。补丁已在临时副本试合，结果与包内的两份源码逐字节一致。游戏存档键和记录格式未改动。浏览器的本地文件存储受文件路径与浏览器资料影响，保留原页面以便回退。\n\n完整图片、数据和复验脚本在候选工程包内。本增量不含完整游戏或模型。\n').encode('utf8')
payload['SHA256SUMS.txt']=''.join(f'{hashlib.sha256(raw).hexdigest()}  {k}\n' for k,raw in payload.items()).encode('utf8')
stage=delta.with_suffix('.part')
with zipfile.ZipFile(stage,'x',compression=zipfile.ZIP_DEFLATED) as z:
 for k,raw in payload.items():z.writestr('云钟行走14-源码增量/'+k,raw)
with zipfile.ZipFile(stage) as z:
 assert z.testzip() is None
 for k,raw in payload.items():assert z.read('云钟行走14-源码增量/'+k)==raw
os.rename(stage,delta)
print('delta',sha(delta),delta.stat().st_size)
