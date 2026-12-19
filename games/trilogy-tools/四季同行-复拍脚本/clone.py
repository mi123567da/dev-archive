from pathlib import Path
import os,sys,shutil,hashlib,json
root=Path(__file__).resolve().parent
src=Path(sys.argv[1]).resolve() if len(sys.argv)>1 else root.parents[1]/'制作'/'四季'
if src.name=='app' and (src/'game.js').is_file():app=src
else:
    candidates=[src/p for p in ['source/app','game/source/app','app','resources/app','源码/app']]
    app=next((p for p in candidates if (p/'game.js').is_file()),None)
    if app is None:
        app=next(p.parent for p in src.glob('*/game/source/app/game.js') if (p.parent/'public'/'app.js').is_file())
dst=root/'copy'/'app'
if dst.exists():raise RuntimeError('已有副本。重拍时将脚本放入本分项新的空目录。')
def ignore(folder,files):
    return [n for n in files if n.lower().startswith(('.local','local-','profiles.','savegame','runtime.','.demo-','.check-')) or n.lower() in ['data','saved','saves','tmp','__pycache__','last-port.txt','.git'] or (Path(folder)/n).is_symlink() or (hasattr(Path,'is_junction') and (Path(folder)/n).is_junction())]
shutil.copytree(app,dst,ignore=ignore)
def sha(f):return hashlib.sha256(f.read_bytes()).hexdigest()
hashes={}
for f in dst.rglob('*'):
    if not f.is_file():continue
    rel=f.relative_to(dst)
    hashes[rel.as_posix()]=sha(f)
    assert hashes[rel.as_posix()]==sha(app/rel)
(root/'hashes.json').write_text(json.dumps(hashes,ensure_ascii=False,indent=1),encoding='utf8')
(root/'tmp').mkdir(exist_ok=True)
print('source verified',len(hashes),'files')