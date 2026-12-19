"""Audit every measured frame and write reusable S07 evidence to a batch folder."""
import csv, json, math, sys
from pathlib import Path
from collections import Counter
ROOT=Path(__file__).resolve().parent
out=(ROOT/sys.argv[1]).resolve()
assert out.is_relative_to(ROOT)
read=lambda name:json.loads((out/name).read_text(encoding='utf-8-sig'))
unit=read('缓存测试.json')
old=read('旧版.json')['rows']
assert unit['defaultMatchesFrames']==672 and unit['randomViews']==720 and unit['edgeAndRelease']
assert read('补丁校验.json')['applyAndReverse']
assert all(l.startswith('PASS') for l in (out/'整合回归.txt').read_text(encoding='utf-8-sig').splitlines() if l.strip())
assert (out/'整合回归.txt').read_text(encoding='utf-8-sig').count('PASS')>=6
def dump(name,rows):
    with (out/name).open('w',encoding='utf-8-sig',newline='') as f:
        writer=csv.DictWriter(f,list(rows[0]))
        writer.writeheader()
        writer.writerows(rows)
def percentile(nums,q):
    return sorted(nums)[math.ceil(len(nums)*q/100)-1]
def audit(d,r,variant,quality):
    info,F=d['info'],d['frames']
    w,h=r['w'],r['h']
    view=info['viewport']
    assert (view['w'],view['h'],view['dpr'],info['zoom'],info['quality'],info['policy'])==(w,h,1,r['z'],quality,variant)
    assert info['assets']==7 and not info['pageErrors'] and not info['postfx']
    assert len(F)==168 and info['world']=={'width':4800,'height':3200}
    previous=set()
    for i,f in enumerate(F):
        assert f['i']==i and 0<=len(f['added'])<=2 and f['tiles']==len(f['keys'])<=24
        assert 0<=f['bytes']<=24*512*512*4
        assert set(f['keys'])-previous==set(f['added']) and previous-set(f['keys'])==set(f['evicted'])
        assert all(f[k]>=0 for k in ['terrainMs','workMs','intervalMs'])
        assert f['workMs']+.0001>=f['terrainMs']
        previous=set(f['keys'])
    assert d['afterClear']['tiles']==0 and d['afterClear']['bytes']==0
    if variant=='center':assert d['afterClear']['builds']==0
    miss=lambda a,k:sum(len(f[k]) for f in a)
    row={'宽':w,'高':h,'缩放':r['z'],'画质':quality,'策略':variant,'采样帧':len(F),
         '可见峰值':max(f['visible'] for f in F),'正中缺帧':sum(f['focusMiss'] for f in F),
         '中心缺块次':miss(F,'centerMiss'),'中心有缺口帧':sum(bool(f['centerMiss']) for f in F),
         '预热后中心缺块次':miss(F[14:],'centerMiss'),'边缘缺块次':miss(F,'edgeMiss'),
         '全视口缺块次':miss(F,'missing'),'可见复用块次':sum(f['reused'] for f in F),
         '重建总块次':miss(F,'added'),'单帧新增峰值':max(len(f['added']) for f in F),
         '常驻峰值':max(f['tiles'] for f in F),'像素字节峰值':max(f['bytes'] for f in F),
         '清空后常驻':d['afterClear']['tiles'],'清空后像素字节':d['afterClear']['bytes'],
         '清空后累计构建':d['afterClear']['builds']}
    assert row['重建总块次']==d['beforeClear']['builds']
    for metric,label in [('terrainMs','地形'),('workMs','帧工作'),('intervalMs','帧间隔')]:
        for q in (50,95,99):
            row[label+'P'+str(q)+'ms']=percentile([f[metric] for f in F],q)
    keys=['old','warmOld','oldEdge','oldBuilds'] if variant=='original' else ['center','warmCenter','newEdge','newBuilds']
    assert [r[k] for k in keys]==[row[k] for k in ['中心缺块次','预热后中心缺块次','边缘缺块次','重建总块次']]
    assert row['正中缺帧']==0
    if w==3840 and variant=='center':assert row['预热后中心缺块次']==0
    return row
allRows=[];pairs=[];segments=[];visual={}
for i,r in enumerate(unit['results']):
    w,h=r['w'],r['h']
    assert old[i]['center']==r['old'] and old[i]['hot']==r['warmOld']
    for quality in ['full','performance']:
        label=f'{w}x{h}-{quality}'
        fr=[];pair=[]
        for variant in ['original','center']:
            d=read(label+'-'+variant+'.json')
            row=audit(d,r,variant,quality)
            allRows.append(row);pair.append(row)
            F=d['frames'];fr.append(F)
            for name,count in Counter(f['segment'] for f in F).items():
                subset=[f for f in F if f['segment']==name]
                segments.append({'场景':label,'策略':variant,'段落':name,'帧数':count,
                    '中心缺块次':sum(len(f['centerMiss']) for f in subset),'边缘缺块次':sum(len(f['edgeMiss']) for f in subset),
                    '复用块次':sum(f['reused'] for f in subset),'新增块次':sum(len(f['added']) for f in subset),
                    '帧工作P95ms':percentile([f['workMs'] for f in subset],95)})
        for a,b in zip(*fr):
            assert all(a[k]==b[k] for k in ['i','x','y','segment','edge','center','visible'])
            if w<3840:assert a['keys']==b['keys'] and a['added']==b['added']
        visual[label]={'zoom':d['info']['zoom'],'viewport':d['info']['viewport'],'rows':pair,
            'frames':[[{k:f[k] for k in ('segment','x','y','workMs','terrainMs','centerMiss','added','keys','visible','edgeMiss','reused')} for f in series] for series in fr]}
        pairs.append(pair)
assert len(allRows)==16
for mode,q in [('legacy','full'),('center','full'),('center','performance')]:
    d=read('烟测-'+mode+'-'+q+'.json')
    assert d['info']['pauseResume'] and d['info']['policy']==mode and not d['info']['pageErrors']
    assert d['afterClear']==dict(tiles=0,bytes=0,builds=0)
    assert len(d['frames'])==17
    assert all(len(f['added'])<=2 and f['tiles']<=24 for f in d['frames'])
assert all((out/('冬区-'+k+'.jpg')).stat().st_size>50000 for k in ('original','center'))
dump('帧耗与覆盖.csv',allRows);dump('分段.csv',segments)
def diff(pair,key):
    return ' → '.join(str(x[key]) for x in pair)
def triple(pair,label):
    return ' → '.join('/'.join(str(x[label+'P'+str(q)+'ms']) for q in (50,95,99)) for x in pair)
lines=['# S07　旧图缓存实测','',
'**保留原策略为默认。** 3840×2160、缩放 0.82 的宽视野中，中心九宫格累计缺 57 → 16 块次，首 14 帧后从 40 降到 0。每趟多建 2 块。三档常用尺寸的入选块逐帧一致，现有计时不足以证明普遍提速。','',
'本批固定使用 4800×3200 旧世界，未接入 S14 碰撞灰盒、S15 新地表与 S16 地貌。下表从左到右均为整合原版和中心优先候选。','',
'[逐帧对照](缓存对照.html) · [帧耗与覆盖](帧耗与覆盖.csv) · [分段结果](分段.csv) · [补丁校验](补丁校验.json) · [回归记录](整合回归.txt)','',
'## 镜头覆盖','',
'| 画面 | 可见峰值 | 中心缺块次 | 预热后 | 边缘缺块次 | 全视口缺块次 | 可见复用块次 | 新增块次 |',
'|---|---:|---:|---:|---:|---:|---:|---:|']
def name(p):
    r=p[0];return str(r['宽'])+'×'+str(r['高'])+(' 精细' if r['画质']=='full' else ' 流畅')
for p in pairs:
    lines.append('| '+' | '.join([name(p),str(p[0]['可见峰值'])]+[diff(p,k) for k in ['中心缺块次','预热后中心缺块次','边缘缺块次','全视口缺块次','可见复用块次','重建总块次']])+' |')
lines+=['','正中心单块各组均缺 0 帧。九宫格按镜头所在格及其相邻八格与视口的有效交集统计。边缘指相交网格的最外圈，小窗口下可与九宫格重叠。每缺一块一帧记 1 块次，仍有底图兜底。全视口缺块总数不变时，改善来自重新分配细节。','',
'第 116 帧的冬区对照见[原版](冬区-original.jpg)和[候选](冬区-center.jpg)。原版未补上格 (2,5) 与 (3,5)，对应两块 512×512 的附加地形细节。单独回放截图，不计入下表。','',
'## 帧耗分布','',
'每格依次是 P50 / P95 / P99，单位毫秒。按升序第 ceil(p×168) 个样本取值。','',
'| 画面 | 地形绘制 | 游戏帧工作 | 浏览器帧间隔 |',
'|---|---:|---:|---:|']
for p in pairs:
    lines.append('| '+' | '.join([name(p)]+[triple(p,k) for k in ['地形','帧工作','帧间隔']])+' |')
lines+=['','### 实测条件','',
'在本机独立 Chromium 无头会话中运行真实客户端与回环演示服务，DPR 为 1。每种策略依次测四档画面、精细和流畅两档画质，共 16 组、2688 帧。1024 与 1280 宽使用缩放 1，1600 与 3840 宽使用 0.82。4K 为超容量压力场景。每组使用同一条 168 帧轨迹，前 14 帧在营地建缓存，然后向夏区、冬区平移，最后返回营地。','',
'固定开局营地的游戏快照，按地图边界夹紧镜头。只在浏览器内存中注入镜头、计时及读取探针。原版直接载入备份中的原始 app.js、render-cache.js，再应用相同探针。浏览器使用真实地表、四季树、石块和营地图像。','',
'两组画质的计时统一用游戏内置 nopostfx 路径。地形绘制为 drawCachedWorld 同步耗时，游戏帧工作为 frame 调用耗时，帧间隔来自连续 requestAnimationFrame 时间戳，包含调度与观测开销。计时受软件渲染、机器负载和浏览器计时精度影响，不代表独显实机帧率或联网战斗表现。','',
'### 边界和回归','',
'全部实测帧每帧最多新增 2 块，最多常驻 24 块。清空后所有画布尺寸、常驻块和估算像素字节均为 0。原版 builds 是累计值，补丁的两种模式清空时一并归零。逐帧 JSON 含相机、入选键、淘汰键、缺块及时间，明细格式见帧耗与覆盖表。','',
'默认策略与原版在 672 帧中逐帧核对绘制顺序、常驻顺序和构建开销，另跑 720 个确定性随机视口，检查边界、空视口、跨格复用、释放与重建。1280×720 独立走出营地后执行手动暂停和恢复，默认精细、候选精细、候选流畅三组均完成。各组实际后处理开关见烟测 JSON。','',
'复验入口为项目根目录的 复验.ps1。切换方式和新图接入约定见根目录 缓存.md。']
(out/'验收.md').write_text('\n'.join(lines)+'\n',encoding='utf8')
template=(ROOT/'对照模板.html').read_text(encoding='utf-8-sig')
(out/'缓存对照.html').write_text(template.replace('/*__DATA__*/',json.dumps(visual,ensure_ascii=False,separators=(',',':'))),encoding='utf8')
print('PASS 16 paired runs / 2688 frames / 3 pause and resume checks / node selection and release checks')
print('4K center misses',diff(pairs[-2],'中心缺块次'),'4K work P95',diff(pairs[-2],'帧工作P95ms'))
