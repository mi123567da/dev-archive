from 分段 import *
import re
def f(v):return f'{v:.2f}'.rstrip('0').rstrip('.')
pics=loadjson('画面对照.json')
reg=loadjson('普通页回归.json')
assert not reg['errors'] and reg['archive']==b['sha256']
assert all(reg.get(t) for t in ('clock','resume2','resume4','puzzle','quality','zoom','narrowClock'))
assert reg['path']==['渡云钟','松涛钟','日照钟','金莲']
assert len(pics)==20 and sum(p['identical'] for p in pics.values())==20
assert a['sha256']=='061f0beeb56f7c80d4e76b520c3cbe821f9de640c818603db97fece5d208e631'
def table(cols,rows):
 return '<div class="roll"><table><thead><tr>'+''.join('<th>'+escape(h)+'</th>' for h in cols)+'</tr></thead><tbody>'+''.join('<tr>'+''.join('<td>'+escape(str(c))+'</td>' for c in row)+'</tr>' for row in rows)+'</tbody></table></div>'
def show(items):return ' → '.join(f(q) for q in items)
def fmt(pair,key):return show([entry[key] for entry in pair])
def rnd(i):
 p=[summ[v]['runs'][i] for v in 'AB']
 d=data['areas']['全程']['runs'][i]
 return [f"{i+1} · {summ['order'][i]}",fmt(p,'fps'),fmt(d,'low1'),fmt(p,'p95'),fmt(p,'p99'),fmt(p,'over50'),fmt(p,'max'),show([r['turn']['p95'] for r in p]),show([r['br']['peak'] for r in p]),show([r['lamp'][0] for r in p]),show([r['lamp'][1] for r in p]),fmt(p,'loadms')]
tmain=table(['轮次','FPS','1% 低帧','P95','P99','>50 ms','最慢帧','转镜 P95','桥段峰值','点灯帧','点灯提交','加载 ms'],[rnd(i) for i in range(len(pairs))])
tareas=table(['位置','每版帧数','FPS','1% 低帧','P95','P99','>50 ms','>80 ms','最慢帧','平均提交'], [[key,p[0]['n']]+[fmt(p,q) for q in ['fps','low1','p95','p99','over50','over80','max','cpu']] for key,area in data['areas'].items() for p in [area['both']]])
def chart(i):
 lines=[]
 for v,col in [(0,'#dfa575'),(1,'#75d7c5')]:
  pts=' '.join(f'{32+k*1.25:.2f},{145-min(r[1],220)*.56:.2f}' for k,r in enumerate(pairs[i][v]['rows']))
  lines.append(f'<polyline fill="none" stroke="{col}" points="{pts}" opacity=".85" stroke-width="1.35"/>')
 rules=''.join(f'<path stroke="#53635f" d="M32 {145-h*.56}h922"/><text x="2" y="{149-h*.56}">{h}</text>' for h in [0,50,100,150,200])
 cols=''.join(f'<path d="M{32+1.25*k} 20v125" stroke="#b3c4b7" stroke-dasharray="2,5"/><text x="{29+1.25*k}" y="14">{caption}</text>' for k,caption in [(24,'渡云'),(80,'归舟'),(157,'悬云桥'),(239,'松涛'),(344,'听雨'),(495,'日照'),(595,'长明'),(720,'金莲')])
 return f'<div class="graph"><b>第 {i+1} 轮 · {summ["order"][i]}</b><svg viewBox="0 0 970 160" role="img" aria-label="第{i+1}轮原版和候选版逐帧耗时，毫秒">{rules}{cols}{"".join(lines)}</svg></div>'
graphs=''.join(chart(i) for i in range(len(pairs)))
def picture(k,p):
 links=''
 for v,cap in [('A','原轻行'),('B',data['label']+'版')]:
  pic='对照-'+v+'-'+str(k)+'.png'
  assert (out/pic).is_file()
  links+=f'<a href="{pic}"><img width="827" height="501" loading="lazy" alt="{cap} {p["label"]}第 {k} 帧" src="{pic}"><small>{cap} · {p["tri"]:,} 三角形</small></a>'
 return f'<figure id="f{k}"><figcaption>第 {k} 帧　{p["label"]} <small>RGB 最大差 {p["maxPixelDifference"]}</small></figcaption><div class="duo">{links}</div></figure>'
gallery=''.join(picture(k,p) for k,p in pics.items())
A,B=summ['A']['transfer'],summ['B']['transfer']
flagged=sum(len(q) for q in touched.values())
if not extra:context='每对帧块开始前检查其他渲染进程，检测到时暂停。本轮未记录帧块结束时的进程。'
else:
 context=f'各帧块前后检查常见渲染程序，忽略明确使用 --headless 的 Godot。等待中的时间不计入帧时。共 {flagged} 对帧块结束时检测到其他渲染进程。'
 if flagged:
  clean=data['areas']['全程']['excludingFlaggedBlocks']
  context+=f'上表保留全部样本。两版同时排除这些帧块后，剩余每版 {clean[0]["n"]} 帧，P95 为 {fmt(clean,"p95")} ms，1% 低帧为 {fmt(clean,"low1")} FPS。'
cold=loadjson('首帧与愿灯核验.json')
assert cold['sha256']=={'A':a['sha256'],'B':b['sha256']} and not cold['errors']
assert len(cold['comparison'])==14 and all(x['same'] for x in cold['comparison'].values())
assert len(cold['isolatedCompatibility'])==2
def firstPair(k,item):
 links=''
 for v,cap in [('A','原轻行 14'),('B','行走版候选')]:
  pic='启动-'+v+'-'+k+'.png'
  links+=f'<a href="{pic}"><img loading="lazy" alt="{cap} {k}" width="{item["size"][0]}" height="{item["size"][1]}" src="{pic}"><small>{cap}</small></a>'
 return f'<figure><figcaption>{k}<small>{item["size"][0]} × {item["size"][1]}　RGB 最大差 {item["max"]}</small></figcaption><div class="duo">{links}</div></figure>'
coldGallery=''.join(firstPair(k,q) for k,q in cold['comparison'].items())
sb=loadjson('分段统计.json')
note=(out/'结论.txt').read_text('utf8').strip()
assert len(note)>40
transfer=show([v['changedBytes']/1048576 for v in [A,B]])
pct=100*(1-B['changedBytes']/A['changedBytes'])
page=f"""<!doctype html>
<html lang="zh-CN"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>云钟行走 14 · 实测与同机位对照</title>
<style>
:root{{color-scheme:dark;--fg:#e8efe6;--muted:#b2c6bf;--a:#dfa575;--b:#75d7c5;--line:#344843}}
*{{box-sizing:border-box}}body{{margin:0;background:#0b1919;color:var(--fg);font:16px/1.72 "Microsoft YaHei UI",sans-serif;font-variant-numeric:tabular-nums}}
main,header{{margin:auto;width:min(1440px,94%)}}header{{padding:42px 0 20px}}a{{color:var(--b);text-underline-offset:.25em}}
h1,h2,figcaption{{font-family:"STSong","Songti SC","SimSun",serif;letter-spacing:.03em}}h1{{font-size:clamp(28px,5vw,50px);margin:.25em 0}}h2{{margin:2em 0 .45em;font-size:26px}}
p{{max-width:78em;margin:.6em 0 1.2em}}.pre{{white-space:pre-line;border-left:3px solid var(--a);background:#152626;padding:16px 22px;max-width:72em}}
summary{{cursor:pointer;color:var(--b);padding:.55em 0}}small,.muted{{color:var(--muted);font-size:14px}}strong,.a{{color:var(--a)}}.b{{color:var(--b)}}nav{{display:flex;gap:20px;flex-wrap:wrap}}
.roll{{overflow:auto}}table{{border-collapse:collapse;white-space:nowrap;width:100%;font-size:14px}}th,td{{border-bottom:1px solid var(--line);padding:12px;text-align:right}}th{{color:var(--muted);font-weight:500;background:#122423}}td:first-child,th:first-child{{text-align:left;padding-left:10px}}
.graph{{padding:12px 16px;margin:14px 0;background:#122423;border:1px solid var(--line);overflow:auto}}svg{{display:block;min-width:710px;width:100%;margin-top:12px;fill:var(--muted);font-size:11px}}
.duo,.tri{{display:grid;gap:14px;grid-template-columns:repeat(2,minmax(0,1fr))}}.tri{{grid-template-columns:repeat(3,minmax(0,1fr))}}img{{width:100%;height:auto;display:block}}figure{{margin:2em 0;border-top:1px solid var(--line);padding-top:1em}}figcaption{{font-size:20px;font-weight:bold;margin-bottom:10px}}figcaption small{{float:right;font-family:sans-serif;font-weight:400}}.duo a,.tri a{{text-decoration:none}}.duo a:hover img,.tri a:hover img{{outline:2px solid var(--b)}}code{{overflow-wrap:anywhere}}footer{{padding:24px 0 60px;border-top:1px solid var(--line)}}@media(max-width:720px){{.duo,.tri{{grid-template-columns:1fr}}figcaption small{{float:none;display:block}}}}
</style>
<header id="top"><strong>云钟山境　／　行走 14　·　{data['label']}候选</strong>
<h1>从渡云台到三愿灯</h1>
<nav><a href="#timing">逐轮数据</a><a href="#graph">逐帧曲线</a><a href="#play">实机回归</a><a href="#first">首帧与愿灯</a><a href="#gallery">20 组路线画面</a><a href="#hash">校验与原始数据</a></nav>
</header><main>
<p class="pre">{escape(note)}</p>
<p>每组按 <b class="a">A　14 版轻行</b> → <b class="b">B　{data['label']}候选</b> 排列。帧时单位为毫秒，越低越好。FPS 与 1% 低帧越高越好。每版共 {summ['A']['all']['n']:,} 帧。</p>
<h2 id="timing">全程与重点位置</h2>{tareas}
<p class="muted">大幅转镜取相邻渲染帧朝向变化超过 0.05 弧度的帧。新增缓冲取原版诊断中出现 bufferData 及紧接的下一帧，重复帧只计一次。第三灯取第 592–600 帧，桥段取 152–162 帧。各组有交叠，按位置分别计算。</p>
<h2>同一条路线，交换先后顺序</h2>{tmain}
<p>第 595 帧触发第三盏灯，{len(pairs)} 轮中有 {data['dt']['wins']} 轮整帧耗时降低。中位帧时为 <b>{show(data['dt']['median'])} ms</b>，提交耗时中位数为 <b>{show(data['submit']['median'])} ms</b>。</p>
<p class="muted">每轮分别启动两个隔离的离线 Edge 无头浏览器，交替绘制，每 32 帧反转顺序。窗口 940 × 570，自动初始比例 0.88，渲染 827 × 501。固定路线使用 #check，按 3 次 1/60 秒逻辑步进提交一帧。移动、方向、进度、灯位、昼夜、三角形和绘制次数逐帧一致。帧时按浏览器动画帧回调间隔计算，提交耗时含输入、逻辑和 WebGL 调用，不能等同于 GPU 执行时间。1% 低帧为最慢 1% 帧的平均帧时取倒数。计时不含截图和 WebGL 诊断。{context} 设备有其他后台工作，未测独占环境、前台窗口或其他显卡，也未把单次结果当作帧率保证。</p>
<h2 id="graph">哪里停了一下</h2><p><span class="a">橙线为 A</span>，<span class="b">青线为 B</span>。横向为 738 帧行走顺序，纵向为毫秒。刻度上限 220 毫秒，精确峰值见逐轮表。</p>
{graphs}
<h2>载入和行走时分别做了什么</h2>
<p>沿用原版分级网格、材质、雾、光照和画质阈值。只把变动范围内的可见索引写入 GPU，保留三角形原顺序。独立诊断记录的 bufferSubData 请求总量为 {transfer} MiB，减少 {pct:.1f}%。这里统计 API 请求字节数，包含其他动态属性，不能直接推算显存占用或帧率。</p>
<p>第 595 帧，着色器编译调用 {fmt([A,B],'compiles')} 次，程序链接 {fmt([A,B],'links')} 次。候选版在载入时预编译天灯和火光{'，复用菜单首帧在相机后方提交这两组物件，画面中不会提前出现天灯。引路提示的淡入淡出仍为 0.3 秒，新增 will-change 提示让浏览器提前准备透明度动画' if final else '，并在加载幕下用 4 × 4 的视口先画一次这两组物件' if extra else ''}。诊断与计时分别采样，加载时间包含本地读取和场景准备。</p>
<h2 id="play">普通页实机回归</h2>
<p>从入口开始，跟随引路敲响三钟，第二钟后重载续玩，通过山门抵达金莲。错答后重新完成四声谜题，通关后自由漫游并再次续玩。检查夜雾、留影变焦、画质切换以及 940 × 570 和 390 × 844 两种窗口的本机时间显示。页面无脚本报错、无外网请求。使用隔离的临时进度，未用真人旧档，未核听声音或实测触屏。</p>
<div class="tri">{''.join(f'<a href="普通{t}.png"><img src="普通{t}.png" width="940" height="570" loading="lazy" alt="{t}">{t}</a>' for t in ('入山','夜雾','第三钟'))}</div>
<h2 id="first">首帧与三愿灯</h2>
<p>新浏览器资料下，四轮载入时间中位数为 3.04 → 4.48 秒。单独检测加载幕撤去的瞬间，A 用 1.914 秒，B 用 2.676 秒。候选的菜单首帧比 14 版多提交 2 次绘制、38,080 个三角形。两版首帧 RGB 完全相同，未见预先露灯或额外亮斑。程序只在第一个菜单画面预提交，行走时不重复。<a href="首屏-A.png">原菜单</a> · <a href="首屏-B.png">候选菜单</a></p>
<p>在临时环境中，轻行 14 写出的两份进度都能在候选中继续。第二钟两盏灯仍是白昼，第三钟三盏灯仍是夜间，山门完全打开。未读取用户日常存档。另测的 14 组画布包括首帧、三档昼夜、三盏愿灯互动前后和夜景，均逐像素一致。</p>
<details><summary>查看这 14 组对照图</summary>{coldGallery}</details>
<h2 id="gallery">同机位画面对照</h2>
<p>点击任一原图可查看像素细节。20 组来自独立采图轮次，比较三维画布的 RGB 值，不含时钟、提示等界面。每组均为 827 × 501，所有像素完全一致。</p>
<nav><a href="#f43">转头</a><a href="#f157">悬云桥</a><a href="#f492">第三钟</a><a href="#f595">点灯</a><a href="#f667">夜路</a><a href="#f736">金莲</a></nav>
{gallery}
<footer id="hash"><h2>校验与原始数据</h2>
<p class="muted">{escape(summ['gpu'])} · Edge {summ['version']}</p>
<p>A　<code>{a['sha256']}</code><br>B　<code>{b['sha256']}</code></p>
<nav><a href="测量汇总.json">整程数据</a><a href="分段统计.json">分段数据</a><a href="画面对照.json">像素校验</a><a href="普通页回归.json">通关记录</a><a href="首帧与愿灯核验.json">首帧与旧档复核</a><a href="悬云桥诊断.json">桥段诊断</a><a href="#top">回到页首</a></nav>
</footer></main></html>"""
for target in re.findall(r'(?:href|src)="([^"]+)"',page):
 if target.startswith('#'):assert f'id="{target[1:]}"' in page
 else:assert (out/target).is_file(),target
(out/'行走实测.html').write_text(page,'utf8')
print('Verified report links and image sources',len(page))
