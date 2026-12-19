"""python -B shoot.py <四季同行目录、制作目录或其ZIP> [--check-only]"""

from pathlib import Path,PurePosixPath

import sys,subprocess as sp,os,shutil,tempfile,zipfile,time

root=Path(__file__).resolve().parent

if len(sys.argv)<2:raise SystemExit(__doc__)

src=Path(sys.argv[1]).resolve(strict=True)

paths=('clone.py','serve.mjs','replay.mjs','blade.mjs','winter.mjs','driver.js','capture.py','encode.py','verify.py','portraits.py')

import hashlib,json

reference=json.loads((root/'141原件.json').read_text('utf8'))
if hashlib.sha256(Path(shutil.which('node')).read_bytes()).hexdigest()!=reference['node']:
    print('注意，本机 Node 与原录制版本有差异。后续核对模拟轨迹。',flush=True)

if src.suffix.lower()=='.zip' and hashlib.sha256(src.read_bytes()).hexdigest()!=reference['archive']:

 raise ValueError('仅适用于四季同行 14.1 正式 ZIP')

work=Path(tempfile.mkdtemp(prefix='take-'+time.strftime('%Y%m%d-%H%M%S')+'-',dir=root))

tmp=work/'tmp';tmp.mkdir()

for name in paths:shutil.copyfile(root/name,work/name)

for key in ['TMP','TEMP','TMPDIR','XDG_CACHE_HOME']:os.environ[key]=str(tmp)

for key in ['DEBUG','PWDEBUG','NODE_OPTIONS','NODE_PATH','NODE_COMPILE_CACHE','NODE_V8_COVERAGE','NODE_USE_ENV_PROXY','HTTP_PROXY','HTTPS_PROXY','ALL_PROXY']:os.environ.pop(key,None)

def run(*args):

    print('>',args[0],args[1] if args[0]=='node' else args[2],flush=True)

    sp.run(args,cwd=work,check=True,creationflags=getattr(sp,'CREATE_NO_WINDOW',0)|getattr(sp,'BELOW_NORMAL_PRIORITY_CLASS',0))

if src.suffix.lower()=='.zip' and src.is_file():

    with zipfile.ZipFile(src) as archive:

        names={e.filename.replace('\\','/'):e for e in archive.infolist() if not e.is_dir()}

        choices=[n[:-len('game.js')] for n in names if n.endswith('/app/game.js') and n[:-len('game.js')]+'public/app.js' in names and n[:-len('game.js')]+'public/winter-trail.js' in names]

        if len(choices)!=1:raise SystemExit('ZIP 里未能唯一定位四季同行应用。请改用解包后的四季同行目录。')

        key=choices[0]

        src=work/'unpacked'/'app'

        for name,entry in names.items():

            if not name.startswith(key):continue

            rel=PurePosixPath(name[len(key):])

            if not rel.parts or rel.is_absolute() or '..' in rel.parts or ':' in str(rel):raise ValueError('unsafe filename')

            if any(p.lower().startswith(('.local','local-','profiles.','savegame','runtime.','.demo-','.check-')) or p.lower() in ['data','saved','saves','tmp','__pycache__','last-port.txt','.git'] for p in rel.parts):continue

            out=src.joinpath(*rel.parts)

            if not out.resolve().is_relative_to(src.resolve()):raise ValueError('unsafe output')

            out.parent.mkdir(parents=True,exist_ok=True)

            with archive.open(entry) as stream,out.open('xb') as target:shutil.copyfileobj(stream,target)

run(sys.executable,'-B','clone.py',str(src))

assert json.loads((work/'hashes.json').read_text('utf8'))==reference['files'],'与四季同行 14.1 应用文件不符'

run('node','replay.mjs')

print(work,flush=True)

if '--check-only' in sys.argv:sys.exit(0)

if '--from-preview' in sys.argv:
    existing=Path(sys.argv[sys.argv.index('--from-preview')+1]).resolve(strict=True)
    for fp in (work/'replay').glob('*.json'):
        assert fp.read_bytes()==(existing/'replay'/fp.name).read_bytes(),fp.name
    for part in ('driver.js','capture.py','blade.mjs','replay.mjs','winter.mjs'):
        assert (existing/part).read_bytes()==(work/part).read_bytes(),part
    shutil.copytree(existing/'preview-1',work/'preview-1')
else:
    run(sys.executable,'-B','capture.py','--preflight')
if '--preflight-only' in sys.argv:sys.exit(0)
for script in ['capture.py','encode.py','verify.py','portraits.py']:run(sys.executable,'-B',script)

run(sys.executable,'-B',str(root/'witness.py'),str(work))
run(sys.executable,'-B',str(root/'readings.py'),str(work))
run(sys.executable,'-B',str(root/'combat.py'),str(work))
print(work/'四季同行-四季实战.mp4')