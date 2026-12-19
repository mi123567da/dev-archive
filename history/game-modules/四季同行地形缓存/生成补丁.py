"""Build or verify the small UTF-8 patch without touching the original or a Git checkout."""
import argparse, difflib, hashlib, json, os, shutil, subprocess, tempfile
from pathlib import Path
root=Path(__file__).resolve().parent
os.chdir(root)
tmp=root/'运行临时'
tmp.mkdir(exist_ok=True)
for k in ('TEMP','TMP','TMPDIR'): os.environ[k]=str(tmp)
old=root/'备份-修改前'/'副本'
new=root/'副本'
patch=root/'S07.patch'
paths=['source/app/public/render-cache.js','source/app/public/app.js']
ap=argparse.ArgumentParser()
ap.add_argument('--build',action='store_true')
args=ap.parse_args()
sha=lambda p:hashlib.sha256(p.read_bytes()).hexdigest()
parts=[]
for file in paths:
    a,b=(old/file).read_bytes(),(new/file).read_bytes()
    assert a!=b
    parts.extend(difflib.diff_bytes(difflib.unified_diff,a.splitlines(True),b.splitlines(True),
                 ('a/'+file).encode(),('b/'+file).encode(),n=3))
if args.build:patch.write_bytes(b''.join(parts))
assert patch.read_bytes()==b''.join(parts),'stale patch'
with tempfile.TemporaryDirectory(dir=tmp,prefix='patch-') as temp:
    dest=Path(temp)
    for file in paths:
        (dest/file).parent.mkdir(exist_ok=True,parents=True)
        shutil.copyfile(old/file,dest/file)
    def apply(*args):
        subprocess.run(['git','-c','core.autocrlf=false','apply','--whitespace=nowarn',*args,str(patch)],
                       cwd=dest,check=True,stdin=subprocess.DEVNULL,creationflags=getattr(subprocess,'CREATE_NO_WINDOW',0))
    apply('--check')
    apply()
    assert all(sha(dest/f)==sha(new/f) for f in paths)
    apply('--reverse','--check')
    apply('--reverse')
    assert all(sha(dest/f)==sha(old/f) for f in paths)
print(json.dumps({'patch':sha(patch),'applyAndReverse':True,
  'files':{f:{'old':sha(old/f),'candidate':sha(new/f)} for f in paths}},indent=2))
