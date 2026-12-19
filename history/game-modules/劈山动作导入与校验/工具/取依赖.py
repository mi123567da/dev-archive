import sys,hashlib,csv,shutil
from pathlib import Path
root=Path(__file__).resolve().parent.parent
origin=Path(sys.argv[1]); local=root/'隔离工程'
out=root/'运行记录/1218-08/P22'
files=['player.gd','bullet.gd','bullet.tscn','character/visual_v2/hero_motion_feedback.gd','character/visual_v2/demo_player.gd']
files+=['tests/'+s+'.gd' for s in ['hero_locomotion_timing_test','hero_actions_v2_physics_test','hero_actions_v2_player_fixture','hero_walk_integration_test']]
for d in ['sword','bow','animation/weapon_bow','assets/weapon_bow','assets/sword','assets/weapon_materials','assets/hero/sword_body','assets/hero/bow_body','combat/weapons_v2']:
    files.extend(p.relative_to(origin).as_posix() for p in sorted((origin/d).rglob('*')) if p.suffix in ('.gd','.gdshader','.png','.json','.import'))
with (out/'依赖清单.csv').open('w',encoding='utf-8-sig',newline='') as f:
    w=csv.writer(f)
    w.writerow(['相对路径','SHA256'])
    for rel in files:
        p=origin/rel; dest=local/rel
        dest.parent.mkdir(exist_ok=True,parents=True)
        shutil.copyfile(p,dest)
        digest=hashlib.sha256(p.read_bytes()).hexdigest()
        assert digest==hashlib.sha256(dest.read_bytes()).hexdigest()
        w.writerow([rel,digest])
print(len(files))
