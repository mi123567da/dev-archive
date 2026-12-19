from pathlib import Path
import sys,json
sys.path.insert(0,str(Path(__file__).resolve().parent))
from 推演 import *
db=json.loads((D/'推演数据.json').read_text(encoding='utf-8'))
notes=[
('引入莲门，教方向与返程','起点，持斧后可下忘川','保留；兼西返支路，入门即见第一盏灯'),
('无弓练短跳，溪上认东','残魂后接沉星湾返环','保留；撤去下出口，封井口并改图例'),
('借泉上升，第一眼看到栖日台','首次纵向换室','保留；纵向教学不可被弓索跳过'),
('出莲门才取弓，留登峰回口','取弓后左入穿云','保留；下层吸收穿云牵环，挂弓索提示'),
('用弓牵环跨涧','主路首次验弓','并入栖日台下层；右崖牵环取莲子后回门，免独立换室'),
('听母亲灯声，辨上下层','西去炉庭，归魂后向上','保留；作上层支路入口，提供古道登顶备选'),
('看根脊找到回家路','出炉下行返乡；打通悬钟廊','并入赤石谷根脊；原上行门撤销，免与炉口抢方向'),
('追余火找到炉底','返程带斧下谷，归魂再接魂台','保留；根脊牵环取第二子，接回青萝潭'),
('莲门出炉，救人取斧','按钟声抵炉，铸成后下谷','保留；从西峰反入支线，试斧近道开环'),
('听钟辨西，打通两峰','弓门引向烛龙炉，斧后开下层','保留；斧后破两侧朱纹，向东回井，撤下门'),
('区分归途门和西行魂路','西取魂，东探愿灯','保留；东侧吸收沉星愿灯，主线破西纹'),
('在倒影中找母亲，借莲越水','斧破入口，沿水向西','保留；首次强制手动破纹，保证不会只会坐索'),
('从古道转魂台，听到母亲回应','归魂前只出门，归魂后上返谷','保留；地表接魂后再选升井或返谷'),
('绕往东边取藏愿莲子','遇封口原路回，得魂后上栈','并入忘川渡东岸；藏愿支台原路短返，不再设跨室死端'),
('乘风验证残魂滞空','归魂后从井上行','保留；可选滞空挑战，失败回本室'),
('过高桥看月下山顶','登顶前横越','保留；与扶摇关组成上层支线，莲子奖励'),
('莲门见峰顶，提醒停稳','出门重击，回栖日台成环','保留；山顶反入接东峰，做结局后回访')]
surfaceNotes=['新档朝东寻找母声，结局裂隙返家','地表交互取弓并解锁横渡','先救工人再取铁楔，三锤后试劈才交斧','斧后入幽，回程落在山脚门侧','传送冷却后可原路返回，进入忘川渡','交互接魂，点亮中央升井','魂归后选择登顶或再访千灯井','停稳重击救母，开启山脚裂隙']
assert len(notes)==len(rooms)==17
table('17区取舍.csv',[['旧ID','旧室名','室内职责','甲·全保留','乙·取舍与理由','原莲子位置','乙莲子归属']]+[[k,name(k),*r,rooms[k]['seed'],name({'arch':'sun','root':'coal','pearl':'pool'}.get(k,k))] for k,r in zip(rooms,notes)])
uses=dict(zip(rooms,[r[0] for r in notes]))|dict(zip(marks,surfaceNotes))
oldE={frozenset((a,b)):t for a,b,t in edges}
aRows=[['方案','ID','地点','类别','最短主路/支线','职责','地表站面或旧室格','地表候选脚点或莲门局部点','首达阶段','关联边数']]
bRows=[['方案','边号','起站','终站','通道','通行条件','破纹位值','正向到达脚点','反向到达脚点','返程条件','用途','相对08差异']]
cRows=[['方案','所处地点','当前任务索引','已破纹位值','回家步数','同进度逐步返程（含破纹）']]
dRows=[['方案','状态ID','阶段','地点','行动','下一状态ID','落点','任务推进']]
def exit_ref(k,z):
 if {k,z}=={'sun','axis'}:return port(k,'arch')
 if {k,z}=={'coal','fern'}:return port(k,'root')
 return port(k,z)
def point(k,z):
 if k in marks:return '地表'+str(surface[marks[k]]['world'])
 if z in rooms:return '室内'+str(exit_ref(k,z))
 if k=='axis':return '拟设井台 [524, 533]'
 return '室内莲门'+str(rooms[k]['gate'])
for v in 'AB':
 p=db[v];e=p['E'];zs=p['Z'];tw=p['T'];dist=p['H'];walk=p['stats']['walk']
 spine={frozenset(pair) for pair in pairwise(walk)}
 assert len(e)==len(set(frozenset(r[:2]) for r in e))
 for k in names:
  if k not in {r[0] for r in zs}:continue
  x=rooms.get(k)
  aRows.append([v,k,name(k),'古道' if x else '外界','主' if name(k) in walk else '支',uses[k],str([x['x'],x['y']]) if x else surface[marks[k]]['id'],x.get('gate','见边表') if x else surface[marks[k]]['world'],goals[phase(min(f for a,f,m in zs if a==k))],sum(k in r[:2] for r in e)])
 for j,(a,b,n,m,t) in enumerate(e,1):
  kind='主线' if frozenset((name(a),name(b))) in spine else '支线／回环'
  if t=='古道':
   ty=oldE[frozenset((a,b))]
   delta='沿用' if {'':0,'bow':1,'axe':2,'soul':3}[ty]==n else '旧斧纹改为弓门，先通炉庭'
  else:delta={'山脚石径':'沿用原站面000→055→056','莲门':'沿用锚点；地标互动与进出分开','幽门双渡':'旧门只验冷却，新增双侧持斧','结局裂隙':'沿用结局往返概念，端点按山顶和庭院抽象','中央登顶':'旧中央上段，新增魂门'}.get(t,'提案新增；两端须设独立提示并复测')
  bRows.append([v,v+str(j).zfill(2),name(a),name(b),t,req[n]+('＋首次贴门站稳挥斧' if m else ''),m,point(b,a),point(a,b),'破纹永久双向，无需再劈' if m else ('双向，等待0.8秒冷却' if t=='幽门双渡' else '双向，进度不消耗'),kind,delta])
  for k,z in [(a,b),(b,a)]:
   if k in rooms:assert shelf(k,exit_ref(k,z) if z in rooms else [524,533] if k=='axis' else rooms[k]['gate'])
 for i,(a,f,o) in enumerate(zs):
  here=i;path=[name(a)]
  while dist[here]:
   here,label=next((j,t) for j,t in tw[here] if zs[j][1]==f and dist[j]<dist[here]);path.append(label)
  assert zs[here][0]=='S'
  cRows.append([v,name(a),f,o,len(path)-1,' → '.join(path)])
  for j,t in tw[i]:dRows.append([v,i,f,name(a),t,j,name(zs[j][0]),zs[j][1]])
table('双案节点.csv',aRows);table('门槛落点返程.csv',bRows);table('逐态回家.csv',cRows);table('全部行动.csv',dRows)
table('进度表.csv',[['阶段','任务地点','成功动作','成功后阶段','已得能力']]+[[i,name(k),t,i+1,goals[phase(i+1)]] for i,(k,t) in enumerate(zip(site,acts))])
print(len(aRows)-1,len(bRows)-1,len(cRows)-1,len(dRows)-1)
