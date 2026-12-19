from pathlib import Path
import csv, json, hashlib, sys, datetime, re
root=Path(__file__).resolve().parent.parent
local=root/'隔离工程'
out=root/'运行记录/1218-08/P22'
source=Path(r'inputs/game')
def sha(p):return hashlib.sha256(p.read_bytes()).hexdigest().lower()
def doc(name):return (out/name).read_text(encoding='utf-8-sig')
def rows(name):return list(csv.DictReader(doc(name).splitlines()))
count=0
for name in ['源件清单.csv','依赖清单.csv','配角清单.csv']:
    for r in rows(name):
        rel=r['相对路径']
        assert (local/rel).resolve().is_relative_to(local.resolve())
        assert sha(local/rel)==r['SHA256'],rel
        if source.is_dir():assert sha(source/rel)==r['SHA256'],rel
        count+=1
assert count==343,count
print('Verified',count,'files. 08 available:',source.is_dir())
if '--before' in sys.argv:sys.exit(0)
results={}
for name in ['hero_actions_v2_test','hero_actions_v2_physics_test','hero_locomotion_timing_test','hero_walk_integration_test','trace','physics30','physics','physics120','support','pack']:
    report=doc(name+'.stdout.txt')
    assert not re.search(r'(?m)^(?:SCRIPT ERROR|ERROR|FAIL):',report),name
    assert 'failures=0' in report,name
    counts=re.findall(r'checks=(\d+) failures=0',report)
    results[name]=int(counts[-1]) if counts else 'failures=0'
total=sum(x for x in results.values() if isinstance(x,int))
assert total>=2500
assert len(rows('逐帧盘点.csv'))==100 and len(rows('锚点实测.csv'))==112
assert len(rows('逐动作播放矩阵.csv'))==13 and len(rows('帧序实测.csv'))==42
assert len(rows('拒收测试.csv'))==19 and all(r['结果']=='已拒绝' for r in rows('拒收测试.csv')[1:])
view=json.loads(doc('回放复验.json'))
assert len(view['tested'])==13 and len(view['captures'])==6 and not view['errors']
assert all((out/(name+'.png')).stat().st_size>5000 for name,_ in view['captures'])
source_gaps=[(r['动作'],r['Hz']) for r in rows('帧序实测.csv') if r['漏显示']!='无']
assert sorted(source_gaps)==sorted([('crawl','30'),('bow6','30'),('crawl_08','30'),('crawl_08','60')]),source_gaps
table=rows('锚点实测.csv')
max_sole=max(abs(float(r['扣除腾空后脚底差'])) for r in table if r['扣除腾空后脚底差']!='空中')
assert max_sole<0.36
for r in table:
    for index in ('主','辅'):
        if r['左'+index+'X']!='':
            assert abs(float(r['左'+index+'X'])+float(r['右'+index+'X']))<1e-4
            assert abs(float(r['左'+index+'Y'])-float(r['右'+index+'Y']))<1e-4
result={'时间':datetime.datetime.now().astimezone().isoformat(timespec='seconds'),'08原件可用并核对':source.is_dir(),'源件与依赖':count,
        'Godot':results,'显式计数合计':total,'画面验证边界':'无头逻辑、解码与本地浏览器重放，不含 GPU 帧缓冲。',
        '原版脚本跳过项目':[s for s in doc('hero_actions_v2_test.stdout.txt').splitlines() if 'SKIP:' in s],
        '逐帧挂点':len(table),'最大基线误差_世界单位':max_sole,'帧序测试':42,'非完整采样':source_gaps,
        '预检拒收样本':18,'回放轨道':len(view['tested']),'回放截图':len(view['captures']),'新帧艺术签收':False}
(out/'复验汇总.json').write_text(json.dumps(result,ensure_ascii=False,indent=2),encoding='utf8')
print('Godot counted checks',total,'+ locomotion suite. 42 timing rows, 13 replay tracks, max sole',max_sole)
