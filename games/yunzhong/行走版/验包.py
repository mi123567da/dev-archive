from pathlib import Path,PurePosixPath
import hashlib,json,zipfile,os,base64,struct,sys
root=Path(__file__).resolve().parent
qa=root/'实测/行走版'
work=root/'行走版'
original=root/'临时/原轻行.html'
def sha(p):return hashlib.sha256(p.read_bytes()).hexdigest()
def load(name):return json.loads((qa/name).read_text('utf8'))
assert sha(original)=='061f0beeb56f7c80d4e76b520c3cbe821f9de640c818603db97fece5d208e631'
for k in ['普通页回归.json','测量汇总.json','画面对照.json','行走实测.html','分段统计.json','结论.txt']:assert (qa/k).is_file()
assert not load('普通页回归.json')['errors']
assert load('源码增量校验.json')['candidateHTML']==sha(work/'双击游玩.html')
assert len(load('首帧与愿灯核验.json')['comparison'])==14
assert len(load('画面对照.json'))==20 and all(d['identical'] for d in load('画面对照.json').values())
archive=root/'云钟行走14-候选工程.zip'
assert not archive.exists()
assert (work/'工程说明.md').is_file()
game=(work/'双击游玩.html').read_bytes()
assert all(n not in game for n in [b'/*LODS*/',b'/*BELL*/',b'/*GAME*/',b'/*STATUE*/',b'/*STONE_MAPS*/'])
for t in json.loads((work/'模型/岩石材质/来源与校验.json').read_text('utf8')):
 f=work/'模型/岩石材质'/t['file']
 assert t['size']==f.stat().st_size and sha(f)==t['sha256']
for glb in (work/'模型').glob('*.glb'):
 assert struct.unpack('<4sII',glb.read_bytes()[:12])==(b'glTF',2,glb.stat().st_size)
for kind in ['*.jpg','*.glb']:
 for file in (work/'模型').rglob(kind):assert base64.b64encode(file.read_bytes()) in game,file
files={p.relative_to(work).as_posix():p for p in sorted(work.rglob('*')) if p.is_file()}
for p in sorted(qa.iterdir()):
 if p.is_file() and p.name!='工程包校验.json':files['实测/'+p.name]=p
for n in ['测路.py','汇总.py','对照.py','分段.py','回归.py','路线.js','机位.json','成表.py','桥段.py','核对入口.py']:
 files['复验脚本/'+n]=root/n
assert all(not p.is_symlink() and not p.name.endswith(('.new','.tmp','.pyc')) for p in files.values())
checks={k:sha(p) for k,p in files.items()}
assert len([k for k in checks if k.lower().endswith('.jpg')])==6
assert len([k for k in checks if k.lower().endswith('.glb')])==2
assert checks['双击游玩.html']==load('普通页回归.json')['archive']
for tag in load('测量汇总.json')['tags']+['对照','冷诊断']:
 for v,dig in [('A',sha(original)),('B',checks['双击游玩.html'])]:
  q=load(f'{tag}-{v}.json')
  assert q['sha256']==dig and not q['errors'] and len(q['rows'])==738
stage=archive.with_suffix('.part')
with zipfile.ZipFile(stage,'x',compression=zipfile.ZIP_DEFLATED,compresslevel=4) as z:
 for k,p in files.items():z.write(p,'云钟行走14/'+k)
 z.writestr('云钟行走14/SHA256SUMS.txt',''.join(f'{v}  {k}\n' for k,v in checks.items()))
with zipfile.ZipFile(stage) as z:
 assert z.testzip() is None and len(z.namelist())==len(checks)+1
 for k,v in checks.items():assert hashlib.sha256(z.read('云钟行走14/'+k)).hexdigest()==v
os.rename(stage,archive)
record={'baseline':sha(original),'candidate':checks['双击游玩.html'],'zip':sha(archive),'files':len(checks)+1,'bytes':archive.stat().st_size,'crc':True,'embedded':8,'contents':checks}
(qa/'工程包校验.json').write_text(json.dumps(record,ensure_ascii=False,indent=2),'utf8')
(root/'SHA256SUMS.txt').write_text(''.join(f'{sha(p)}  {p.relative_to(root).as_posix()}\n' for p in [archive,root/'云钟行走14-源码增量.zip',qa/'首帧与愿灯核验.json',work/'双击游玩.html',work/'源码/scenery.js',qa/'工程包校验.json',work/'源码/index.html',qa/'行走实测.html',qa/'测量汇总.json',qa/'分段统计.json',qa/'画面对照.json',qa/'普通页回归.json']),'utf8')
print(str(record)[:360])
