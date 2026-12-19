"""生成基于实测而非估算的片段表和本地播放器数据，图像仅作只读分析。"""
import csv,json,os,sys,itertools,hashlib,math
from pathlib import Path
from collections import OrderedDict
import numpy as np
from PIL import Image
R=Path(__file__).resolve().parents[1]
os.chdir(R)
O=R/'运行记录/1218'
def obj(f):return json.loads(Path(f).read_text('utf8'))
def save(p,lines):
 p=Path(p);tmp=p.with_suffix('.tmp')
 with tmp.open('w',encoding='utf-8-sig',newline='') as h:csv.writer(h).writerows(lines)
 os.replace(tmp,p)
def png(f):return np.asarray(Image.open(f).convert('RGBA'))
def sha(p):return hashlib.sha256(p.read_bytes()).hexdigest()
def val(v):return round(v,4) if type(v)==float else v
def js(v):return json.dumps(v,ensure_ascii=False,separators=(',',':'))
def insist(cond,title):
 if not cond:raise AssertionError(title)
 checks.append(title)
checks=[]
D=obj(O/'实测.json')
F=obj(O/'实帧.json')
S=OrderedDict()
def scene(job,k,name,desc):
 S[k]=dict(job=job,title=name,note=desc)
scene('P02','sample','持斧跑 · 新稿','P02a 右向 8 帧。沿 08 实测平地位移排步，前 3 帧锁定承重脚，第 4 帧腾空。两轮共 32 个物理步。')
scene('P02','sampleL','向左持斧 · 新稿','P02L 独立绘制的左向八帧。承重与腾空沿用同一步距。斧仍在近侧可见，需与设定核对持斧手。')
scene('P02','runLeft','向左跑 · 旧稿','08 原版左向步幅，作为 P02L 的同向对照。')
scene('P02','idle' ,'呼吸','08 原帧，连续两个呼吸周期。观察发梢、衣摆和脚底基线。')
scene('P02','walk','行走','模拟摇杆半程，速度 195。原播放器按位移推进，两轮分别为 65 和 64 步。')
scene('P02','run','跑步 · 旧稿','08 以 390 的水平速度跑两轮。每轮 54 步，脚底纵向对齐仍会伴随水平滑动。')
scene('P02','turn','起步 · 反向 · 急停','从待机进入走跑，第 62 步反向，第 110 步站定。沿用行走帧与朝向切换，缺独立缓冲动作。')
scene('P03','mapAxe','地表 · 开山斧','使用地图角色脚本。人物先回到待机，斧击仍在恢复期。斧柄按实测握点绘制。')
scene('P03','mapSword','地表 · 挥剑','地图适配版按 6 个时间槽播放 5 张不同身体图，连续两个槽都指向 04。金点为剑柄枢轴。')
scene('P03','mapShoot','地表 · 射箭','弓身按 03、04、05、00、01、02 顺序播放。金点为弓把，青点为弦扣。')
scene('P03','mapHold','地表 · 连射','按住射箭 34 步，触发 4 次。原适配器分开推进弓身、弓弦和搭箭。')
scene('P03','mapInterrupt','地表 · 受击被遮','第 14 步注入受击，剑身仍在画面。第 18 步射箭后转弓身，直到第 27 步才看到受击末帧。')
scene('P03','axe','基础层 · 斧','08 地表斧击。攻击判定与画面分开计时，收势阶段人物会提前恢复待机。')
scene('P03','sword','基础层 · 剑','sword_swung 在命中查询后发出。本段检查视觉回待机，不推断命中敌人。')
scene('P03','shoot','基础层 · 弓','bullet_fired 触发四帧。展示人物层和双手挂点，发射先于画面张弓。')
scene('P03','hurt','受击 · 恢复','向原角色注入 player_damaged 测试信号。连续四张受击帧，恢复沿用末帧后切回待机。')
scene('P03','interrupt','基础层 · 打断','第 9 步挥剑，第 14 步注入受击。第 18 步仍有发箭信号，但画面保留受击。')
scene('P03','interact','互动触发','第 9 步发出 interact_requested，角色继续呼吸。任务分支仅据源码核对，暂无专用互动演出。')
scene('P03','dash','古道冲刺','古道冲刺期间固定借用 run 03，结束后切回按位移推进的步态。')
scene('P03','airAxe','空中劈斧','古道 heavy 倒计时控制姿态。与地表 attack_started 路径分开核对。')
scene('P03','airSword','空中挥剑','古道 swing 倒计时控制姿态。借用地表四帧，不能据此签收空中专帧。')
scene('P18','double','二次跳','第 9 步起跳，第 32 步再次获得上升速度。落地后依次经过接触、下压与收势。')
scene('P18','wallKick','挂壁 · 蹬墙转向','向右靠墙，保持贴墙到跳跃输入生效，再转向左。离墙后松手，首段仍朝向墙面。')
scene('P18','wallSlide','抓墙 · 下滑','先检查双手外缘到墙面的间隙，再观察竖直速度升至 140。手心挂点与真实指尖分开。')
scene('P18','slopeUp','上坡','18% 上坡碰撞斜面。对照矩形碰撞体与鞋底参考点，观察坡面造成的脚底间隙。')
scene('P18','slopeDown','逆坡下行','反向坡面，同速度输入。坡度为 +18%，世界坐标向下为正。')
scene('P18','jump','单次跳跃','原角色从 jump 02 蹬地，越过顶点再下落。准备姿势 00–01 存在于素材，输入时未播放。')
scene('P18','light','低处落地','试验架将角色置于地面上方 35 单位。记录真实落地前速度和 11–15 帧收势。')
scene('P18','heavy','高处落地','从 312 单位高度释放。落地帧仍与低处相同，未生成独立重落地演出。')
scene('P18','glide','古道滑翔','取得残魂的试验条件下按住跳跃，下降速度上限 115。滑翔借用 jump 08。')
scene('P18','hook','古道牵引','原古道马达选环、拉近和释放，牵引借用 shoot 01。此段不能代替攀崖翻越。')
scene('P18','spring','古道弹跳','莲台弹起后落回同一平台。原马达处理 -1060 的起跳速度。')
scene('P18','crawl','匍匐对照','按实际位移观察掌部交替。地面匍匐和崖面攀爬分开统计。')
B=obj(O/'P03/适配实测.json')
for key,take in B.items():
 tag='map'+key.capitalize();D[tag]=take
 take['motor']='adapter'
insist(len(D)==31 and set(D)==set(S)-{'sample','sampleL'},'26 组基础与古道轨迹、5 组地图适配轨迹齐全')
layers=[['片段','物理步0起','基础层片段','基础层帧','基础层可见','屏幕身体','时间槽','外部原帧','外部挂层','原事件']]
for k,d in B.items():
 for t,q in enumerate(d['rows']):
  layers.append([k,t,q['base_clip'],q['base_frame'],int(q['body_visible']),q['k'],q['i'],q.get('original',''),'|'.join(l['file'] for l in q['layers']),'/'.join(q['events'])])
save(O/'P03/实际出镜.csv',layers)
def showseq(k):
 return [q for q,g in itertools.groupby((r['k'],r['i']) for r in B[k]['rows']) if q[0]!='idle']
insist(showseq('sword')==[('swMap',i) for i in range(6)],'地表剑身 6 槽连续')
insist(len(set(r.get('original') for r in B['sword']['rows'] if r['k']=='swMap'))==5,'实测地表剑身 5 个不同文件')
insist(showseq('shoot')==[('bowMap',i) for i in [3,4,5,0,1,2]],'地表弓身释放与回搭采样')
insist([i for i,q in enumerate(B['hold']['rows']) if 'bullet_fired' in q['events']]==[8,17,26,35],'按住射箭四次触发')
insist(all(r['base_clip']=='hurt' and not r['body_visible'] for r in B['interrupt']['rows'][14:27]) and B['interrupt']['rows'][27]['k']=='hurt','复现适配层连续 13 步遮挡受击')
insist(all(len(r.get('axe',[]))==3 for r in B['axe']['rows'] if r['k']=='axe'),'适配版斧击三点完整')
insist(all(r['rows'][-1]['k']=='idle' for r in B.values()),'地图五段均返回待机')
insist(sum(len(v) for v in F.values())==100,'100 个原角色实帧')
for i,row in enumerate(F['axe']):
 p=O/'P03'/('axe_%02d.png'%i)
 x,y,w,h=row['reg']
 insist(np.array_equal(png(row['path'])[y:y+h,x:x+w],png(p)),f'斧击 AtlasTexture 第 {i} 帧解码一致')
 row.update(path=p.relative_to(R).as_posix(),reg=None)
for k,src in [('swMap','sword'),('bowMap','shoot')]:
 F[k]=[]
 for i in range(6):
  q=next(q for q in B[src]['rows'] if q['k']==k and q['i']==i)
  p=R/q['original'].replace('res://','源样/') if k=='swMap' else O/'P03/弓身'/('bow_%02d.png'%i)
  a=png(p);y,x=np.where(a[:,:,3]>=64)
  b=[int(t) for t in (x.min(),y.min(),x.max(),y.max())]
  low=float(np.median(x[y>=b[3]-3]))
  F[k].append(dict(path=p.relative_to(R).as_posix(),size=512,box=b,base=480,low=low))
sheet=png('源样/P02a.png')
xs=[0,444,887,1330,1774];ys=[0,444,887]
F['sample']=[]
tab=[['来源','序号0起','PNG','左上X','左上Y','原宽','原高','统一画布','开始ms','时长ms','阶段','脚底X','脚底Y','离地源像素','主手X','主手Y','副手X','副手Y','实像框α≥64','SHA256']]
for i in range(8):
 p=O/'P02/跑步右'/('run_%02d.png'%i);a=png(p);j=i%4;l=i//4
 orig=sheet[ys[l]:ys[l+1],xs[j]:xs[j+1]]
 w,h=orig.shape[1],orig.shape[0]
 insist(np.array_equal(a[:h,:w],orig) and not a[h:,:,3].any() and not a[:,w:,3].any(),f'P02a 第 {i} 帧像素与原图一致，补边全透明')
 y,x=np.where(a[:,:,3]>=64)
 b=[int(t) for t in (x.min(),y.min(),x.max(),y.max())]
 low=float(np.median(x[y>=b[3]-3]))
 c=D['run']['rows'][i*2]['candidate']
 hands=[[round((c[k]-c['left'])/c['scale']),round((c[z]-c['top'])/c['scale'])] for k,z in [('hx','hy'),('ox','oy')]]
 gap=round((D['run']['rows'][i*2]['y']-c['fy'])/c['scale'])
 insist(c['i']==i and min(b[:2]+[443-b[2],443-b[3]])>=12 and all(a[v,u,3]>=64 for u,v in hands),f'P02a 第 {i} 帧双手命中且轮廓未碰边')
 F['sample'].append(dict(path=p.relative_to(R).as_posix(),size=444,box=b,base=b[3]+1,low=low,hands=hands))
 tab.append(['P02a',i,p.name,xs[j],ys[l],w,h,'444×444',round(1000*i/30,4),round(1000/30,4),c['phase'],low,b[3]+1,gap,*hands[0],*hands[1],str(b),sha(p)])
save(O/'P02/持斧右跑帧表.csv',tab)
D['sample']={**D['run'],'rows':[]}
for r in D['run']['rows'][:32]:
 c=r['candidate']
 D['sample']['rows'].append({**r,**c,'k':'sample','sx':c['scale'],'sy':c['scale'],'state':c['phase']})
sheet=png('源样/P02L.png')
xs=[0,444,887,1330,1774];ys=[0,444,887]
F['sampleL']=[]
tab=[['来源','序号0起','PNG','左上X','左上Y','原宽','原高','统一画布','开始ms','时长ms','阶段','脚底X','脚底Y','离地源像素','主手X','主手Y','副手X','副手Y','实像框α≥64','SHA256']]
for i in range(8):
 p=O/'P02/跑步左'/('run_%02d.png'%i);a=png(p);j=i%4;l=i//4
 orig=sheet[ys[l]:ys[l+1],xs[j]:xs[j+1]]
 w,h=orig.shape[1],orig.shape[0]
 insist(np.array_equal(a[:h,:w],orig) and not a[h:,:,3].any() and not a[:,w:,3].any(),f'P02L 第 {i} 帧像素与原图一致，补边全透明')
 y,x=np.where(a[:,:,3]>=64)
 b=[int(t) for t in (x.min(),y.min(),x.max(),y.max())]
 low=float(np.median(x[y>=b[3]-3]))
 c=D['runLeft']['rows'][i*2]['candidate']
 hands=[[round((c[k]-c['left'])/c['scale']),round((c[z]-c['top'])/c['scale'])] for k,z in [('hx','hy'),('ox','oy')]]
 gap=round((D['runLeft']['rows'][i*2]['y']-c['fy'])/c['scale'])
 insist(c['i']==i and min(b[:2]+[443-b[2],443-b[3]])>=12 and all(a[v,u,3]>=64 for u,v in hands),f'P02L 第 {i} 帧双手命中且轮廓未碰边')
 F['sampleL'].append(dict(path=p.relative_to(R).as_posix(),size=444,box=b,base=b[3]+1,low=low,hands=hands))
 tab.append(['P02L',i,p.name,xs[j],ys[l],w,h,'444×444',round(1000*i/30,4),round(1000/30,4),c['phase'],low,b[3]+1,gap,*hands[0],*hands[1],str(b),sha(p)])
save(O/'P02/持斧左跑帧表.csv',tab)
D['sampleL']={**D['runLeft'],'rows':[]}
for r in D['runLeft']['rows'][:32]:
 c=r['candidate']
 D['sampleL']['rows'].append({**r,**c,'k':'sampleL','sx':c['scale'],'sy':c['scale'],'state':c['phase']})
walk=D['walk']['rows']
insist([t for t,q in enumerate(walk) if t and q['i']==0 and walk[t-1]['i']==15]==[65,129] and [i for i,g in itertools.groupby(q['i'] for q in walk[:129])]==list(range(16))*2,'行走依实测边界 65+64 步，帧序完整')
D['walk']['rows']=walk[:129]
for k,n in [('sampleL',16),('runLeft',54),('run',54),('idle',128),('sample',16)]:
 r=D[k]['rows']
 seq=lambda x:[(q['k'],q['i']) for q in x]
 insist(len(r)==2*n and seq(r[:n])==seq(r[n:]) and len(set(seq(r)))==len(F[r[0]['k']]),k+' 连续两个完整周期')
for k in ('shoot','sword','axe','hurt'):
 r=D[k]['rows'];insist([i for i,_ in itertools.groupby(q['i'] for q in r if q['k']==k)]==list(range(4)) and r[-1]['k']=='idle',k+' 4 帧递进后回待机')
insist(D['turn']['rows'][62]['sx']>0>D['turn']['rows'][61]['sx'] and D['turn']['rows'][110]['k']=='idle','反向及急停')
insist(D['interrupt']['rows'][18]['k']=='hurt' and 'bullet_fired' in D['interrupt']['rows'][18]['events'],'发箭事件不覆盖受击表现')
insist('interact_requested' in D['interact']['rows'][9]['events'] and set(q['k'] for q in D['interact']['rows'])=={'idle'},'互动信号已发，画面仍待机')
for k in ('slopeUp','slopeDown'):
 r=D[k]['rows'];insist(all(q['g'] for q in r) and abs(r[-1]['y']-r[0]['y'])>100,k+' 全程接地')
insist([t for t,q in enumerate(D['double']['rows']) if q['vy']==-590]==[9,32],'两次上升冲量')
insist(D['wallKick']['rows'][43]['i']==3 and D['wallKick']['rows'][43]['k']=='wall' and D['wallKick']['rows'][43]['vx']==-200 and D['wallKick']['rows'][49]['sx']>0,'真实蹬墙转向')
insist(any(q['k']=='wall' and q['i']==2 and q['vy']==140 for q in D['wallSlide']['rows']),'真实贴墙下滑')
insist(sum(q.get('plunge') and q['vy']==115 and q['k']=='jump' and q['i']==8 for q in D['glide']['rows'])>20,'古道滑翔速度与借帧')
for k in ('light','heavy','double','wallKick','wallSlide','jump','glide','spring','hook'):
 r=D[k]['rows']
 insist([j for j,_ in itertools.groupby(q['i'] for q in r if q['state']=='land')]==[11,12,13,14,15] and r[-1]['k']=='idle',k+' 落地收势后回待机')
segments={j:[['场景','中文名','起步0起','止步含','开始ms','实际时长ms','底层状态','片段','帧0起','朝向','地面','事件','武器阶段','素材']] for j in ['P02','P03','P18']}
detail={j:[['场景','第几步0起','时间ms','片段','帧0起','坐标X','坐标Y','速度X','速度Y','实像底部中位X','实像底Y','脚底至地面间距','主手X','主手Y','副手X','副手Y','主掌外缘至墙','副掌外缘至墙','受力标记','输入','信号','signedScaleX','scaleY']] for j in segments}
stats={};flat=[];flatL=[];wall=[]
for k,scene in S.items():
 d=D[k];T=d['rows'];job=scene['job']
 scene.update({x:v for x,v in d.items() if x!='rows'})
 scene['rows']=[]
 def grp(q):return (q['state'],q['k'],q['i'],'右' if (q['sx']<0 or k=='sample') else '左',int(q['g']),'/'.join(q['events']),q['weapon'])
 first=0;tx=[];st=[]
 for key,g in itertools.groupby(T,grp):
  dur=len(list(g))
  segments[job].append([k,scene['title'],first,first+dur-1,round(first*1000/60,3),round(dur*1000/60,3),*key,{'sample':'主控 P02a','sampleL':'主控 P02L'}.get(k,'云开 08 旧帧')])
  first+=dur
 wall_edges={}
 for t,q in enumerate(T):
  f=F[q['k']][q['i']]
  fx=q['left']+f['low']*q['sx'];fy=q['top']+(f['box'][3]+1)*q['sy']
  gap=d['floor']+d['slope']*(fx-d['origin'])-fy
  edges=['','']
  if q['state']=='wall':
   if q['i'] not in wall_edges:
    a=png(f['path'])[:,:,3];edges0=[]
    for x,y in f['hands']:
     x,y=round(x),round(y);yy,xx=np.where(a[y-6:y+7,x-25:x+23]>=64)
     edges0.append(int(xx.min())+x-25)
    wall_edges[q['i']]=edges0
   edges=[d['wall']-(q['left']+q['sx']*x) for x in wall_edges[q['i']]]
   wall.append([k,t,q['i'],*map(val,edges)])
  phase=q.get('phase','')
  if q['k']=='swMap':phase='剑柄枢轴，未绑定副手'
  if q['k']=='bowMap':phase='弓把、弦扣'
  if q.get('axe'):phase='实测斧柄握点' 
  if k=='sampleL' and q['contact']:flatL.append([q['step'],t,fx,fy,gap])
  if k=='sample' and q['contact']:flat.append([q['step'],t,fx,fy,gap])
  if k=='run' and q['i'] not in (7,15):st.append((t//27,fx))
  if q['g'] and not (q['k']=='run' and q['i'] in (7,15)):tx.append(gap)
  detail[job].append([k,t,round(t*1000/60,3),q['k'],q['i'],*map(val,[q['x'],q['y'],q['vx'],q['vy'],fx,fy,gap,q['hx'],q['hy'],*(('','') if q['k']=='swMap' else (q['ox'],q['oy'])),*edges]),phase,js({z:u for z,u in q['input'].items() if u}),'/'.join(q['events']),val(q['sx']),val(q['sy'])])
  lite={z:val(q[z]) for z in ['x','y','vx','vy','g','state','k','i','left','top','sx','sy','hx','hy','ox','oy','weapon','events']}
  if 'base_clip' in q:
   lite.update(base=q['base_clip'],visible=q['body_visible'],layers=q['layers'],axe=q.get('axe',[]))
  lite.update(fx=val(fx),fy=val(fy),gap=val(gap),edges=list(map(val,edges)))
  scene['rows'].append(lite)
 stats[k]={'steps':len(T),'minGap':val(min(tx)) if tx else None,'maxGap':val(max(tx)) if tx else None,'landing':[(t,val(T[t-1]['vy'])) for t,q in enumerate(T) if t and q['g'] and not T[t-1]['g']]}
 if st:stats[k]['horizontalRanges']=[val(float(np.ptp([x for _,x in g]))) for i,g in itertools.groupby(st,lambda v:v[0])]
for j in detail:
 save(O/j/'逐步测点.csv',detail[j]);save(O/j/'时间表.csv',segments[j])
stats['sample']['horizontalRanges']=[val(float(np.ptp([x[2] for x in g]))) for i,g in itertools.groupby(flat,lambda v:v[0])]
save(O/'P02/承重脚.csv',[['承重段','步0起','实测鞋底X','实测鞋底Y','碰撞面减鞋底Y']]+[[val(x) for x in r] for r in flat])
stats['sampleL']['horizontalRanges']=[val(float(np.ptp([x[2] for x in g]))) for i,g in itertools.groupby(flatL,lambda v:v[0])]
save(O/'P02/左向承重脚.csv',[['承重段','步0起','实测鞋底X','实测鞋底Y','碰撞面减鞋底Y']]+[[val(x) for x in r] for r in flatL])
save(O/'P18/挂壁手点.csv',[['场景','步0起','wall帧','主掌距墙','副掌距墙']]+wall)
stats['wallSlide']['edgeRange']=[val(min(v for q in wall for v in q[3:])),val(max(v for q in wall for v in q[3:]))]
insist(len(flatL)==24 and max(stats['sampleL']['horizontalRanges'])<=0.01,'左向 4 段承重脚底 X 极差均不超过 0.01')
insist(len(flat)==24 and max(stats['sample']['horizontalRanges'])<=0.01,'4 段承重脚底 X 极差均不超过 0.01')
insist(len(wall)>50 and min(v for q in wall for v in q[3:])>-1 and max(v for q in wall for v in q[3:])<1,'挂壁双手外缘误差在测量范围内')
(O/'实测摘要.json').write_text(json.dumps(dict(stats=stats,checks=checks),ensure_ascii=False,indent=2),'utf8')
(O/'数据.js').write_text('window.TAKE='+js(dict(scenes=S,frames=F))+';\n','utf8')
print(len(checks),'checks',sum(len(v['rows']) for v in D.values()),'steps')
for k in ['mapShoot','mapSword','sample','sampleL','run','wallSlide','light','heavy','slopeUp','slopeDown']:print(k,stats[k])
