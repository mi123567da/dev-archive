from pathlib import Path
from hashlib import sha256
from collections import Counter,deque
import csv,json,re
D=Path(__file__).resolve().parent
G=D.parent/'劈山重构'/'waves'/'08-云开寻路'/'work'/'game'
def table(f,rows):
 with (D/f).open('w',encoding='utf-8-sig',newline='') as file:csv.writer(file).writerows(rows)
def save(f,data): (D/f).write_text(json.dumps(data,ensure_ascii=False,indent=2),encoding='utf-8')
def read(p):return (G/p).read_text(encoding='utf-8-sig')
files='project.godot maps/painted_session.tscn ui_v2/session_ui.gd maps/painted_session.gd maps/painted_map.tscn maps/terrain_v2/terrain_map.gd maps/painted_map.gd maps/painted_navigation.gd data/painted_collision.json story/chapter_v2/chapter_bridge.gd story/chapter_v2/chapter_state.gd maps/lotus/veins.gd maps/lotus/chambers.gd maps/lotus/lotus_caves.gd maps/forge_axe_path/forge_axe_path.gd maps/lotus/lotus_motor.gd'.split()
hashes={str(G/p):sha256((G/p).read_bytes()).hexdigest() for p in files}
v=read(files[11]); c=read(files[12]); data=json.loads(read(files[8]))
rooms={k:dict(name=n,x=int(x),y=int(y),anchor=a) for k,n,x,y,a in re.findall(r'"(\w+)": \{"name": "([^"]+)".*?Vector2i\((\d+), (\d+)\), "anchor": "(\w*)"',v)}
edges=re.findall(r'\["(\w+)", "(\w+)", "(\w*)"\]',v.split('const LINKS := [')[1].split('const GATE')[0])
for k,r in rooms.items():
 block=c.split('"'+k+'": {',1)[1].split('"verse"',1)[0]
 for m in re.finditer(r'"(\w+)": (\[[0-9,\- \[\]]+\])',block):r[m[1]]=json.loads(m[2])
 if r['anchor']:assert 'gate' in r
assert len(rooms)==17 and len(edges)==22 and sum(len(r['land']) for r in rooms.values())==104
assert 'run/main_scene="res://maps/painted_session.tscn"' in read(files[0])
assert 'if snapshot.stage == "completed"' in read(files[9])
assert 'has_bow and has_axe and has_soul and player.can_axe' in read(files[6])
assert 'if focus in seen:' in read(files[13])
def port(a,b):
 r=rooms[a]; q=rooms[b]
 dx=q['x']-r['x'];dy=q['y']-r['y'];assert abs(dx)+abs(dy)==1
 if dy:return r['up' if dy<0 else 'down']
 x=64 if dx<0 else 1216
 return [x-26*dx,next((y for l,y,w,_ in r['land'] if l<=x<=l+w and y>=500),536)]
def shelf(k,xy):return any(l<=xy[0]<=l+w and y==xy[1] for l,y,w,_ in rooms[k]['land'])
rows=[['起点','终点','通行条件','正向入室脚点','反向入室脚点','正向命中站面','反向命中站面','行号']]
for a,b,t in edges:
 p=port(b,a);q=port(a,b)
 rows.append([a,b,{'':'开放','axe':'开山斧＋首破朱纹','soul':'残魂','bow':'弓'}[t],p,q,shelf(b,p),shelf(a,q),next(i for i,l in enumerate(v.splitlines(),1) if f'["{a}", "{b}",' in l)])
steps=[]
for i in range(4):
 reach={'fern'};Q=deque(reach)
 while Q:
  a=Q.popleft()
  for u,w,t in edges:
   if t not in ['','bow','axe','soul'][:i+1] or a not in [u,w]:continue
   b=u if w==a else w
   if b not in reach:reach.add(b);Q.append(b)
 steps.append(len(reach))
assert steps==[4,9,14,17]
surface={k:dict(pix=v['pos'],world=[v['pos'][0]*data['scale'],v['pos'][1]*data['scale']-2],id=v['surface_id']) for k,v in data['landmarks'].items()}
old=dict(rooms=rooms,edges=edges,landmarks=surface,reachable=steps)
if __name__=='__main__':
 table('来源校验.csv',[['08只读文件','SHA256'],*hashes.items()])
 table('原图22边.csv',rows)
 table('地表航点.csv',[['分组','路线','区域','依次经过的站面ID','点数']]+[[t,r['id'],r['region'],' → '.join(w['surface_id'] for w in r['waypoints']),len(r['waypoints'])] for t in ['main_route','branch_paths'] for r in data[t]])
 save('08原图.json',old)
 print('rooms, links, gate counts, reachable, unsupported entries',len(rooms),len(edges),Counter(t for _,_,t in edges),steps,[r for r in rows if False in r])
