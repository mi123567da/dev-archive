from pathlib import Path as P
import json,csv,hashlib,sys
from PIL import Image
def sha(f):return hashlib.sha256(f.read_bytes()).hexdigest().upper()
def read(f):return json.loads(P('实测',f).read_text(encoding='utf8'))
rows=list(csv.DictReader(open('基线.csv',encoding='utf-8-sig')))
modified=[]
for row in rows:
 f=row['path']
 assert sha(P(sys.argv[1],f))==sha(P('备份-修改前',f))==row['SHA256'],f
 if sha(P('副本',f))!=row['SHA256']:
  modified.append(f)
  assert sha(P('复验',f))==sha(P('副本',f))
assert len(rows)==169 and set(modified)=={'source\\app\\public\\'+s for s in ['ui.css','app.js','hud.js']}
def diff(v):return {r['name']:r for r in read(v+'/layout.json')}
a,b=diff('before'),diff('after')
assert len(a)==len(b)==68 and a.keys()==b.keys()
def passed(r):
 return len(r['items'])>0 and all(i['full'] and (i['hit'] or i['name']=='pet-hud') for i in r['items'])
assert all(map(passed,b.values()))
assert '召唤风灵' in a['skills-1280x720-100']['toast'] and '存活 1' in a['skills-1280x720-100']['pet']
assert all('召唤风灵' not in r['toast'] and '存活 1' in r['pet'] for k,r in b.items() if k.startswith('skills-'))
assert '召唤风灵' in b['before-R-1280x720-100']['toast'] and '↑' in b['boost-1280x720-100']['pet']
live=read('after/live.json')
assert read('before/live.json')['resultStale'] and not any(live[k] for k in ['resultStale','bannerAtEnd','errors','settlementErrors'])
assert [e['id'] for e in live['allEdges']]==['summer','autumn','winter','spring'] and abs(live['visibleMs']-5000)<150
timing=read('计时.json')
assert sum(r['ok'] for r in timing if r['source']=='副本')==24
assert '立即复活' in read('受控回放.json')['down'] and read('边界.json')['secondSummon']==2
assert P('实测/原套件.log').read_text(encoding='utf8').count('PASS')==6
names={'online':'联机选人','select-gale':'风伴','select-blade':'刀客','select-bloom':'花医','select-shade':'影猎','camp':'营地商店','equipped':'已购武器','before-R':'召唤前','skills':'召唤后','boost':'强化后','choice':'选卡','result':'结算'}
cards=[]
for key,r in b.items():
 scene,res,z=key.rsplit('-',2)
 for v in ['before','after']:
  path=P('实测',v,key+'.jpg')
  with Image.open(path) as im:
   assert list(im.size)==r['pixels']
   im.verify()
 cards.append((key,names[scene],res,z,'×'.join(map(str,r['pixels'])),passed(a[key]),passed(r)))
with open('实测/矩阵.csv','w',encoding='utf-8-sig',newline='') as f:
 w=csv.writer(f);w.writerow(['文件名','场景','目标','缩放百分比','截图像素','改前可见与命中','改后可见与命中']);w.writerows(cards)
summary=dict(sourceFiles=len(rows),changed=modified,patch=sha(P('补丁/S05-S09.patch')),patchMatches=True,layoutBefore=sum(map(passed,a.values())),layoutAfter=sum(map(passed,b.values())),samples=sum(len(r['items']) for r in b.values()),visibleMs=round(live['visibleMs'],2),timerPassed=24,regressionGroups=6)
print(summary)
P('实测/复验.json').write_text(json.dumps(summary,ensure_ascii=False,indent=2),encoding='utf8')
html='''<!doctype html><html lang="zh-CN"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>四季同行 · 界面复测</title><style>body{background:#171914;color:#eee8d5;margin:3vw;font:16px/1.6 system-ui}h1,h2,a{color:#ebc78c}article{display:grid;grid-template-columns:1fr 1fr;gap:1vw}img{width:100%;display:block}a{margin-right:8px}section{margin:40px 0}p{max-width:80ch}header{position:sticky;top:0;background:#171914;padding:8px 0}@media(max-width:800px){article{grid-template-columns:1fr}}</style><h1>四季同行 · 界面复测</h1><p>左侧为联机候选，右侧为修复副本。窄窗口按先后顺序排列。点击图片查看实际尺寸。两次独立对局的敌人、时间和抽卡内容会不同。按 CSS 视口与像素倍率模拟缩放，150% 时部分位图宽度可能相差 1 像素。仅验功能。</p><header><a href="#select-gale-1280x720-100">选人</a><a href="#select-gale-1024x600-150">窄屏</a><a href="#camp-1024x600-150">营地</a><a href="#skills-1280x720-100">风灵</a><a href="#choice-1024x600-150">选卡</a><a href="#settlement-immediate">结算残留</a><a href="实测/矩阵.csv">矩阵</a></header>'''
for key,label,res,z,pixels,_,_ in cards+[('settlement-immediate','未召唤直接结算','1024x600','100','1024×600',False,True)]:
 html+=f'<section id="{key}"><h2>{label} · {res} · {z}%</h2><article>'
 for v,name in [('before','修复前'),('after','修复后')]:
  f=f'实测/{v}/{key}.jpg'
  html+=f'<a href="{f}">{name}　{pixels}<img alt="{label}{name}" loading="lazy" src="{f}"></a>'
 html+='</article></section>'
P('前后对照.html').write_text(html+'</html>',encoding='utf8')
