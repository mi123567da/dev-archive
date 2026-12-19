import sys,re,hashlib,csv,shutil
from pathlib import Path
root=Path(__file__).resolve().parent.parent
origin=Path(sys.argv[1]); local=root/'隔离工程'
out=root/'运行记录/1218-08/P22'
deps=set()
def include(rel):
    if rel in deps or rel=='character/visual_v2/hero_actor_v2.gd': return
    p=origin/rel
    assert p.is_file() and p.resolve().is_relative_to(origin.resolve())
    deps.add(rel)
    if p.suffix=='.gd':
        for name in re.findall(r'preload\("res://([^"]+)"\)',p.read_text(encoding='utf8')): include(name)
    if p.suffix in ('.wav','.png'): include(rel+'.import')
for rel in ('combat/encounters_v2/enemy.gd','combat/trial_guardian.gd','combat/kui_duel.gd','story/chapter_v2/rescue/worker_evacuation.gd'):include(rel)
with (out/'配角清单.csv').open('w',encoding='utf-8-sig',newline='') as f:
    w=csv.writer(f)
    w.writerow(['相对路径','SHA256'])
    for rel in sorted(deps):
        p=origin/rel; dest=local/rel
        dest.parent.mkdir(exist_ok=True,parents=True)
        shutil.copyfile(p,dest)
        digest=hashlib.sha256(p.read_bytes()).hexdigest()
        assert digest==hashlib.sha256(dest.read_bytes()).hexdigest()
        w.writerow([rel,digest])
print(len(deps))
