"""只读取隔离工程和 P11 清单。输出结构审查用图与数值，不改动美术原图。"""
import csv,json,re,html,os
from pathlib import Path
R=Path(__file__).resolve().parent
W=R/'运行记录/1218'
def table(p):
 with p.open(encoding='utf-8-sig',newline='') as f:return list(csv.DictReader(f))
def save(p,cols,rows):
 with p.with_suffix('.tmp').open('w',encoding='utf-8-sig',newline='') as f:
  w=csv.writer(f);w.writerow(cols.split(','));w.writerows(rows)
 os.replace(p.with_suffix('.tmp'),p)
def read(s):return (R/s).read_text(encoding='utf-8-sig')
def write(p,s):
 t=p.with_suffix('.tmp'); t.write_text(s,encoding='utf-8'); os.replace(t,p)
def index(rows):
 save(R/'结果.csv','编号,状态,证据,下一步',[[key,s,'|'.join(str(W/key/x) for x in path.split('|')),todo] for key,s,path,todo in rows])
def main():
 plans=table(R/'依据/17区取舍.csv')
 edges=[e for e in table(R/'依据/门槛落点返程.csv') if e['方案']=='B']
 layout=json.loads(read('game/maps/lotus/chambers.gd').split(':=',1)[1])
 graph=read('game/maps/lotus/veins.gd')
 arts=dict(re.findall(r'"(\w+)": \{"name": "[^"]+", "art": "(\w+)"',graph))
 links=json.loads(graph.split('const LINKS := ')[1].split('const GATE_TITLES')[0])
 names={x['旧ID']:x['旧室名'] for x in plans}
 assert set(names)==set(arts)==set(layout) and len(layout)==17
 pos={n:[] for n in names.values()}
 for e in edges:
  for field,end in [('起站','反向'),('终站','正向')]:
   if e[field] in pos:
    xy=json.loads('['+e[end+'到达脚点'].split('[')[1])
    pos[e[field]].append([e['边号'],*xy])
 motifs=['盘根半拱／厚苔梁／阶底断齿','细桩挑栈与萤笼','泉裂双崖','日晷圆孔','悬弦对钩','层叠八角井','倒卷根须','余烬斜脊','炉喉三箍','单只垂钟','斜桨短篷','半没莲瓣','双手托灯','鱼尾藏珠','倾斜风幡','梭形羽梢','半轮桂冠']
 depth=['右瀑隔帘，左塔退后','退至深谷，浅栈靠右','左岸泉口上升，留天光','日盘靠右，下层让出牵环','移到栖日台下层，淡去第二日盘','天井竖光收束，不再复用主瀑','压为赤石近根，不新增远瀑','低烟斜上，立柱留暗','炉后减亮，高位铜沿隐入烟中','压炉下缘，侧面留钟影','低舟接西行，巨像退远','雾中截水，只见倒莲','巨像只在终端作背光','并至渡口东岸，留下点状愿灯','低云层让出高空','云间短桥，空出右侧落点','近桂压月，峰顶留白']
 out=[]; points=[]; platforms=[]; figs=[]; twins=[]
 for i,row in enumerate(plans):
  k,n=row['旧ID'],row['旧室名'];L=layout[k]['land']; recipients=row['乙莲子归属']
  out.append([k,n,arts[k],recipients,row['乙·取舍与理由'],motifs[i],depth[i],len(L),' '.join(j[0] for j in pos[n]),'、'.join(names[b if a==k else a] for a,b,_ in links if k in (a,b))])
  fig='<svg viewBox="0 0 1280 720" xmlns="http://www.w3.org/2000/svg" aria-label="'+n+'"><rect width="1280" height="720" fill="#0d242f"/>'
  for j,(x,y,w,h) in enumerate(L):
   platforms.append([k,j,x,y,x+w,w,h])
   fig+=f'<rect x="{x}" y="{y}" width="{w}" height="{h}" fill="#224455"/><path d="M{x},{y}h{w}" stroke="#88e8cd" stroke-width="4"/><text x="{max(x+8,4)}" y="{y+24}" fill="white" font-size="20">{j} · {x}—{x+w} / y{y}</text>'
  for z,x,y in pos[n]:
   hit=[(j,min(x-xx,xx+w-x)) for j,(xx,yy,w,_) in enumerate(L) if x>=xx and x<=xx+w and yy==y]
   assert len(hit)==1,(n,z,x,y)
   j,margin=hit[0]; overhead=min([y-yy-h for xx,yy,w,h in L if yy<y and xx<=x+22 and xx+w>=x-22]+[y])
   points.append([z,n,k,x,y,j,margin,margin-22,overhead,overhead-96])
   fig+=f'<rect x="{x-22}" y="{y-96}" width="44" height="96" fill="#eebb6540" stroke="#eebb65" stroke-width="3"/><text x="{x}" y="{y-104}" text-anchor="middle" fill="#ffe5a2" font-size="22">{z}</text>'
  sx,sy=layout[k]['seed']
  fig+=f'<circle cx="{sx}" cy="{sy}" r="10" fill="#ffa57d"/></svg>'
  figs.append(f'<article><b>{i+1:02}　{n}　↦　{recipients}</b><p>{motifs[i]} · {depth[i]}</p>{fig}<p>{row["乙·取舍与理由"]}</p></article>')
 for e in edges[:17]:
  k,b=[next(k for k,v in names.items() if v==e[p]) for p in ['起站','终站']]
  twins.append([e['边号'],names[k],names[b],arts[k],arts[b],('同底画，重点复看' if arts[k]==arts[b] else '换区'),depth[list(names).index(k)],depth[list(names).index(b)]])
 assert len(points)==41 and len(platforms)==104 and len(twins)==17
 save(W/'P06/房间索引.csv','旧ID,旧名,五区,乙归属,旧室处置,地标设计,纵深处理意向,原站面数,乙案门号,旧邻室',out)
 save(W/'P06/乙案落点.csv','门号,室名,ID,x,y,站面号,至近端,扣除半宽22余量,矩形上沿保守净空,扣96余量',points)
 save(W/'P06/台面边缘.csv','ID,段号,左,站立线y,右,宽,原画深',platforms)
 save(W/'P20/相邻查重.csv','门号,起室,到室,底画起,底画到,08底画初查,起室意向,到室意向',twins)
 write(W/'P06/结构图.html','''<!DOCTYPE html><html lang="zh"><meta charset="utf-8"><meta name="viewport" content="width=device-width"><title>十七室站面图</title><style>body{margin:3% auto;padding:0 3%;max-width:1600px;background:#f0ede2;color:#163743;font:16px/1.6 "Microsoft YaHei",sans-serif}main{display:grid;grid-template-columns:repeat(auto-fit,minmax(min(560px,100%),1fr));gap:2vw}article{border-top:2px solid;padding-top:12px}b{font-size:21px}svg{width:100%}p{margin:6px 0}</style><h1>古道十七室　/　站面与乙案脚点</h1><p>08 的 104 段亮色实线对应单向碰撞表，端点和高度以原画布 1280 × 720 计。橙点为原莲子。黄框按游戏预留宽 44 高 96 检查乙案 41 个室内到达点。B27 是拟议井口。三间并入室保留原址索引，地标和纵深说明是设计意向。图仅作结构核对。</p><main>'''+''.join(figs)+'</main></html>')
 data=json.loads(read('game/data/story_v2/forge_rescue.json'))
 save(W/'P19/原站位.csv','角色或事件,x,y,基准脚线,说明',[[z,x,y,520,'浮空阵眼' if z=='sigil' else '平地互动脚点'] for z,(x,y) in data['anchors'].items()])
 print('布局',len(out),'站面',len(platforms),'乙案到达点',len(points),'矩形净空风险',[(p[0],p[1],p[-1]) for p in points if p[-1]<0],'同底画边数',sum(t[3]==t[4] for t in twins))
 if not (R/'结果.csv').exists():
  index([['P06','已交结构初查，样板制作中','结构图.html|房间索引.csv|乙案落点.csv','在隔离副本实测门洞、落脚和青萝潭地标'],['P19','已交站位初查，样板制作中','原站位.csv','按真实人物与互动点验证冷暖、遮挡、落锤'],['P20','已交接缝初查，样板制作中','相邻查重.csv','接入层差并复验连续滚动与重复背景']])
if __name__=='__main__':main()
