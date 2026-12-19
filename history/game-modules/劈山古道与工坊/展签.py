"""生成纯本地检阅页和三个岗位的交付索引。"""
import sys, json, html, itertools
from pathlib import Path
sys.path.insert(0,str(Path(__file__).resolve().parent))
from 测绘 import R,W,read,table,save,write
rooms=table(W/'P06/房间索引.csv')
seams=table(W/'P20/相邻查重.csv')
sides=table(W/'P20/双端/脚点.csv')
land=table(W/'P06/乙案落点.csv')
parts=table(W/'P19/分层/取样.csv')
r='运行记录/1218/'
a=r+'P06/'
b=r+'P19/'
c=r+'P20/'
def pic(url,label,load='lazy'):
 return f'<figure><a href="{url}" target="_blank"><img src="{url}" alt="{html.escape(label)}" loading="{load}" width="1280" height="720"></a><figcaption>{label}</figcaption></figure>'
def links(root,data):
 return '<div class="links">'+''.join(f'<a href="{root}{file}">{name}</a>' for file,name in data)+'</div>'
def page(title,top='./'):
 return f'''<!doctype html><html lang="zh-CN"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>{title} · 劈山</title><link rel="stylesheet" href="{top}看样.css"></head><body><main id="top"><header><b>劈山　/　古道与工坊</b><nav><a href="{top}看样.html#trail">青萝潭</a><a href="{top}看样.html#yard">西峰</a><a href="{top}看样.html#motion">滚动</a><a href="{top}看样.html#atlas">十七室</a><a href="{top}{c}逐室接缝.html">接缝</a><a href="{top}看样.html#play">试走</a></nav></header>'''
end='<footer><a href="#top">回到页首 ↑</a>　　12 月 18 日　·　08 版独立副本　·　仅作样板复核</footer></main></body></html>'
# Alternate proposed connections use existing photographs at the matching coordinates only.
ks={row['旧名']:row['旧ID'] for row in rooms}
names={v:k for k,v in ks.items()}
at={(x['本室'],x['原图对室']):x for x in sides}
prop={(x['门号'],x['ID']):(float(x['x']),float(x['y'])) for x in land}
shown=set()
pairs=page('旧图双端与乙案接缝','../../../')+'''<section><em>20　/　两岸对读</em><h1>从哪儿来，往哪儿去</h1><p>按乙案室内边 B01–B17 排列。前十五条在旧图有对应连接，最后两条借用同一脚点的旧门画面并列。另列七条乙案不再直连的旧边。共用四十四张原程序双端取景，点击放大。</p><p>固定时间 1.25 秒，关闭界面，解锁能力并预开斧封。每张取自该端入室状态，未把两次定点取景拼成连续动作。B01 与 B09 有实际跨室回放。标签中的同底画指 08 版。</p>
<div class="tools" id="filters"><button data-filter="all" aria-pressed="true">全部 24 组</button><button data-filter="same">乙案同底画 9 组</button><button data-filter="dyn">已录跨室 2 组</button><button data-filter="proposal">跨格提案 2 组</button><button data-filter="extra">旧图余下 7 组</button></div>
<div class="links"><a href="双端/脚点.csv">双端脚点</a><a href="相邻查重.csv">邻室查重</a><a href="图层实测.csv">图层索引</a><a href="../../../看样.html#motion">查看跨室回放</a></div></section><div id="edges">'''
changes={'B01':'从潭底瀑布转入浅色山谷。','B04':'两端仍共用瀑布，井口远景待分离。','B05':'炉喉亮沿已压暗，远层仍与赤石谷共用。','B06':'炉喉有烟，出口的悬钟仍需独立轮廓。','B09':'渡口裁左岸，下一室换洞壁和垂根。','B10':'洞壁之后显露巨像。','B13':'桥头加雾，仍共用云台底图。','B14':'桥头加雾，月桂远景待画。','B03':'两端仍共用日盘底图，待替换。'}
def edge(no,k,l,same=False,extra=False):
 proposed=(k,l) not in at
 dyn=no in ('B01','B09')
 group=' '.join(item for item,flag in [('same',same),('dyn',dyn),('proposal',proposed),('extra',extra)] if flag)
 tag='旧图余边' if extra else ('拟议跨格，未接通' if proposed else ('有滚动回放' if dyn else '原门双端取景'))
 if same: tag+='　·　08 同底画'
 item=f'<article data-tags="{group}" id="{no}"><em>{no}　/　{tag}</em><h3>{names[k]}　↔　{names[l]}</h3><p>{changes.get(no,"")}</p><div class="pair">'
 for u,v in ((k,l),(l,k)):
  if proposed:
   match=[d for d in sides if d['本室']==u and (float(d['脚X']),float(d['脚Y']))==prop[no,u]]
   assert len(match)==1
   side=match[0]
  else:
   side=at[u,v]
   shown.add((u,v))
  desc='　·　原门通往'+names[side['原图对室']] if proposed else ''
  item+=pic('双端/'+side['截图'],f'''{names[u]}　脚点 {float(side["脚X"]):g}, {float(side["脚Y"]):g}　站面 {side["站面"]}{desc}''')
 return item+'</div></article>'
for row in seams:
 pairs+=edge(row['门号'],ks[row['起室']],ks[row['到室']],row['底画起']==row['底画到'])
assert len(shown)==30
n=0
for k,l in at:
 if (k,l) not in shown:
  n+=1
  pairs+=edge('旧%02d'%n,k,l,False,True)
assert len(shown)==44 and n==7
pairs+='''</div><script>
document.querySelectorAll('[data-filter]').forEach(b=>b.onclick=()=>{
 document.querySelectorAll('[data-filter]').forEach(t=>t.setAttribute('aria-pressed',String(t===b)));
 document.querySelectorAll('[data-tags]').forEach(a=>a.hidden=b.dataset.filter!=='all'&&!a.dataset.tags.split(' ').includes(b.dataset.filter));
});
</script>'''+end
write(W/'P20/逐室接缝.html',pairs)

def wipe(root,key,label,ratio=28):
 p=root+'实景/'
 return f'''<div class="compare"><div class="wipe" style="--cut:{ratio}%"><img alt="{label}样板" src="{p}候选-{key}.png"><img src="{p}08-{key}.png" alt="{label}原版"><i></i></div><div class="bar"><button data-pos="100">08 原版</button><input type="range" value="{ratio}" min="0" max="100" aria-label="{label}原版显示比例"><button data-pos="0">本轮样板</button></div></div>'''
main=page('古道与工坊')+'''<section id="trail"><div class="row"><em>06　/　古道第一室</em><span class="stamp">隔离样板　待复审</span></div><h1>一座根桥，三种落脚处</h1><p>青萝潭的入口原有三块相似浮台。左侧把盘根架到莲门上方，中央用厚苔压住石梁，右侧把阶底凿成断齿。拖动下方滑杆，对照同一时刻的两版实景。</p>'''+wipe(a,'入口','青萝潭入口',14)+links(a,[('实景/08-入口.png','原版全图'),('实景/候选-入口.png','样板全图'),('结构图.html','17 室结构图'),('台面边缘.csv','104 段站面'),('门洞净宽.csv','71 条门洞扫描线'),('乙案物理.csv','乙案 41 个脚点')])
main+='<details open><summary>门洞与台面边缘　·　展开尺寸图</summary><div class="split"><div class="overlay"><img alt="入口同机位" loading="lazy" src="'+a+'实景/候选-入口.png"><svg viewBox="0 0 1280 720" role="img" aria-label="青萝潭技术标线，橙色为门框与桥底，青色为可站面">'
for j in table(W/'P06/台面边缘.csv')[:7]:
 x,y,xx=int(j['左']),int(j['站立线y']),int(j['右'])
 main+=f'<path d="M{x} {y} H{xx}m0 -7v14 M{x} {y-7}v14" stroke="#79ffdd" fill="none" stroke-width="4"/>'
main+='''<path d="M206.75 521H279.25M221 377.42H265M221 384H265M243 384V536" stroke="#ffd289" stroke-width="3"/><path d="M260 378L337 300H511" stroke="#ffd289" stroke-width="3" fill="none"/><text x="333" y="294" fill="#fff8d3" font-size="23" stroke="black" stroke-width="4" paint-order="stroke">桥底与门冠</text></svg></div><div><div class="number">58 → 72.5 px</div><p>门洞最窄处。按离地 15–85 px 扫描，保留 44 px 站位后每侧余 14.25 px。门冠高 152 px，中心左右 22 px 内桥底采样最低 158.58 px。</p><p>青线为原站面，橙线为测量辅助线。角色 16 张待机姿势每隔 2 个源像素抽样，未命中门框。未检验全部攻击姿态。</p></div></div></details></section>'''
main+='''<section id="yard"><em>19　/　西峰炉庭</em><h2>交芯之前，落锤之后</h2><p>同一机位看炉温和角色受光。先看铁芯在手时的冷炉，再看锻造时的炉口、梁柱与井沿。拖动每张图下的滑杆可单独查看旧版。</p><div class="pair"><div><h3>持芯　·　冷炉</h3>'''+wipe(b,'core_taken','冷炉',0)+'</div><div><h3>锻造　·　旺炉</h3>'+wipe(b,'forging','旺炉',0)+'</div></div>'
main+='<details><summary>隐藏主角与界面，查看布景</summary><div class="pair">'+pic(b+'实景/候选-布景-core_taken.png','冷炉背景')+pic(b+'实景/候选-布景-forging.png','旺炉背景')+'</div></details>'
main+='''<h3>落锤时，谁挡在前面</h3><p>按左、中、右三个位置取景。炉口在世界坐标 x = 987，角色面向炉心。实心像素按透明度 ≥ 0.99 取样，逐点比较单独角色和最终画面。点击图片打开原图。</p>'''
for key,label in [('strike','第一次命中'),('core_taken','交芯之前'),('forging','锻造中')]:
 main+='<details'+(' open' if key=='strike' else '')+'><summary>'+label+'　/　三个站位</summary><div class="trio">'
 for s in (x for x in parts if x['状态']==key):
  alt=f'''x {s["角色X"]}　·　{s["角色实心像素"]} 个实心点　·　{s["合成后异常像素"]} 个异常'''
  main+=pic(b+'分层/'+key+'-'+s['角色X']+'.png',alt)
 main+='</div>'+links(b+'分层/',[(key+'-1020-角色.png','中位单独角色层')]+([('strike-925-角色.png','左位单独角色层'),('strike-1115-角色.png','右位单独角色层')] if key=='strike' else []))+'</details>'
main+=links(b,[('分层/取样.csv','九组像素比对'),('站位实测.csv','十五组站位'),('全章.log','全章 28 项记录'),('验收.md','工坊复验说明')])+'</section>'
clips=[(0,'A　潭口向东','青萝潭 → 流萤栈。无能力，观察主瀑换山雾。'),(1.4,'B　渡口向西','忘川渡 → 照影沼。预开斧封，观察巨像退场。'),(2.85,'C　桥头折返','鹊羽桥往返右岸。本段临时移除两名敌人，便于看清落点。'),(4.85,'D　炉边高落','从高处落右侧真台，起跳回到中台。'),(6.6,'E　低位补跳','低位立刻补跳，能到右台。'),(7.65,'F　直落救回','同一低位不补跳，落空后救回中台。'),(8.95,'G　根桥','原门前二段跳，落到盘根桥的原站面。')]
main+='''<section id="motion"><em>20　/　纵深与落点</em><h2>两次换室，五段落脚</h2><p>每段起点独立设置。物理每秒计算 60 步，每 3 步录 1 帧。两种尺寸各 212 帧，时长 10.6 秒。静音回放，非设备性能测试。</p><video id="reel" controls playsinline preload="metadata" poster="'''+c+'连续/1280/0000.jpg" src="'+c+'滚动1280.mp4"></video>'
main+='<div class="tools"><label for="size">片源</label><select id="size"><option>1280 × 720</option><option>960 × 540</option></select><label for="pace">速度</label><select id="pace"><option value="1">原速</option><option value="0.5">半速</option><option value="0.25">四分之一速</option></select><button id="prev">上一帧</button><button id="next">下一帧</button><span id="counter" class="num">001 / 212</span></div><div class="tools" id="chapters">'+''.join(f'<button data-time="{t}">{label}</button>' for t,label,desc in clips)+'</div><p id="desc">'+clips[0][2]+'</p>'
main+=links(c,[('逐室接缝.html','查看全部双端接缝图 →'),('滚动1280.mp4','1280 原片'),('滚动960.mp4','960 原片'),('连续/1280.csv','636 步轨迹'),('图层实测.csv','逐室图层'),('验收.md','纵深复验说明')])+'</section>'
main+='''<section id="atlas"><em>17　/　旧室与乙案</em><h2>五区，十七处旧址</h2><p>仍运行 08 版的十七室与二十二条边。乙案拟收至十四室，此处列出拟归属和地标草案。当前实作集中在青萝潭、流萤栈、忘川渡、照影沼、鹊羽桥与烛龙炉。其余房间保留原貌供核对。</p><div class="tools" id="versions"><button data-ver="候选" aria-pressed="true">本轮实景</button><button data-ver="08">原版实景</button><label for="area">底图区</label><select id="area"><option value="">五区全部</option>'''+''.join(f'<option value="{v}">{t}</option>' for v,t in [('jade','青玉'),('dawn','东峰'),('kiln','西峰'),('abyss','幽冥'),('heaven','云上')])+'</select></div><div class="gallery" id="photos">'
for row in rooms:
 k=row['旧ID']; name=row['旧名']
 main+=f'''<article data-zone="{row['五区']}"><h3>{name}<b>乙案 → {row['乙归属']}</b></h3>'''+pic(a+'实景/候选-'+k+'.png',f'''地标草案　{row["地标设计"]}''')+'<p>'+row['旧室处置']+'</p></article>'
main+='</div>'+links(a,[('房间索引.csv','全室索引'),('结构图.html','结构图'),('旧图脚点.csv','旧图双向落点'),('验收.md','古道复验说明')])+'</section>'
main+='''<section id="play"><em>LOCAL　/　试走</em><h2>进游戏看脚下</h2><p>在本目录双击「试走.cmd」启动独立副本。<kbd>F1</kbd> 青萝潭起点　<kbd>F2</kbd> 带铁芯进炉庭　<kbd>F3</kbd> 烛龙炉　<kbd>F4</kbd> 鹊羽桥　<kbd>F5</kbd> 忘川渡　<kbd>F6</kbd> 西峰全章。<kbd>PgUp</kbd> / <kbd>PgDn</kbd> 切换旧室，切换会重置本段。</p><p><kbd>A</kbd> <kbd>D</kbd> 走　<kbd>空格</kbd> 跳　<kbd>E</kbd> 交互或落锤　<kbd>J</kbd> 射箭　<kbd>V</kbd> 挥斧。F2 先走至炉前交芯，再按提示完成三锤。</p><p>使用现有素材与程序绘制。乙案连通、整套新绘、手机与手柄、独立美术签收均未完成。</p>'''+links('',[('结果.csv','结果清单'),('工作报告.md','工作报告'),(r+'实测.json','实测数据'),(r+'复验.log','复验日志')])+'</section>'
main+='''<script>
const $=id=>document.getElementById(id);
document.querySelectorAll('.compare').forEach(el=>{
 const w=el.querySelector('.wipe'),i=el.querySelector('input');
 i.oninput=()=>w.style.setProperty('--cut',i.value+'%');
 el.querySelectorAll('button').forEach(b=>b.onclick=()=>{i.value=b.dataset.pos;i.oninput()});
});
const reel=$('reel'), clips='''+json.dumps(clips,ensure_ascii=False)+''', chapters=Array.from($('chapters').children);
const tick=()=>{
 const f=Math.min(211,Math.floor(reel.currentTime*20+0.0001));
 let n=clips.filter(item=>item[0]<=reel.currentTime+0.0001).length-1;
 if(n<0)n=0;
 $('counter').textContent=String(f+1).padStart(3,'0')+' / 212';
 $('desc').textContent=clips[n][2];
 chapters.forEach((b,k)=>b.setAttribute('aria-pressed',String(k===n)));
};
function go(t){reel.pause();reel.currentTime=Math.max(0,Math.min(10.575,t));tick()}
chapters.forEach(b=>b.onclick=()=>go(Number(b.dataset.time)+0.001));
$('prev').onclick=()=>go((Math.floor(reel.currentTime*20+0.0001)-1)/20+0.001);
$('next').onclick=()=>go((Math.floor(reel.currentTime*20+0.0001)+1)/20+0.001);
$('pace').onchange=()=>reel.playbackRate=Number($('pace').value);
$('size').onchange=()=>{
 const t=reel.currentTime;
 reel.pause(); reel.onloadedmetadata=()=>{go(t);$('pace').onchange()};
 reel.src="运行记录/1218/P20/滚动"+$('size').value.split(' ')[0]+".mp4";reel.load();
};
reel.ontimeupdate=tick;reel.onseeked=tick;tick();
const cards=Array.from($('photos').children);
document.querySelectorAll('[data-ver]').forEach(b=>b.onclick=()=>{
 cards.forEach(card=>{let img=card.querySelector('img');img.src=img.getAttribute('src').replace(/(候选|08)-/,b.dataset.ver+'-');card.querySelector('a').href=img.src});
 document.querySelectorAll('[data-ver]').forEach(t=>t.setAttribute('aria-pressed',String(t===b)));
});
$('area').onchange=()=>cards.forEach(card=>card.hidden=!!$('area').value&&card.dataset.zone!==$('area').value);
</script>'''+end
write(R/'看样.html',main)
def files(row,items):
 return '|'.join(str(x) for x in [R/'看样.html',W/row/'验收.md',*(W/row/f for f in items)])
def publish():
 data=[
 ['P06','青萝潭样板已实测，17 室结构对照待审',files('P06',['结构图.html','房间索引.csv','实景/候选-入口.png','门洞净宽.csv','台面边缘.csv','乙案物理.csv'])+'|'+str(R/'试走.cmd'),'P12、P13 与 P10 复审门洞、地标辨识和新图后再铺开。41 个乙案点只验站立，路线未合入'],
 ['P19','冷热两态及 9 组遮挡已实测，全章通过，待审',files('P19',['实景/候选-core_taken.png','实景/候选-forging.png','分层/取样.csv','分层/strike-1020.png','站位实测.csv','全章.log']),'待 P12、P13 和 P10 复审。新角色替换后重测完整动作和边缘遮挡'],
 ['P20','双端和双尺寸回放已交，待审',files('P20',['逐室接缝.html','双端/脚点.csv','滚动1280.mp4','滚动960.mp4','图层实测.csv','连续/无头.csv']),'已录两次真实换室及五段起落。B16、B17 仅并列，余下同画远景及乙案全线待 P06 与美术复审后再做']]
 save(R/'结果.csv','编号,状态,证据,下一步',data)
if '--publish' in sys.argv:publish()
print('ATLAS_OK',len(rooms),len(seams),len(shown),len(parts))
