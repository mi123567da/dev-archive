"""Visible, data-owned stair repairs; preserve the painted image and hero assets."""
import json, math
from pathlib import Path
ROOT=Path(__file__).resolve().parent.parent
BASE=ROOT/'data/painted_collision_source.json'
data=json.loads(BASE.read_text(encoding='utf-8-sig'))
nodes={}; solids=[]; masks=[]
route_anchors=[]
for route_data in data.get('main_route',[])+data.get('branch_paths',[]):
 for waypoint in route_data.get('waypoints',[]):
  if 'pos' in waypoint:route_anchors.append(waypoint['pos'])
route_anchors.extend(item['pos'] for item in data.get('landmarks',{}).values() if 'pos' in item)
def node(p,region):
 key=(region,*p)
 if key in nodes:return nodes[key]
 name='repair_landing_%03d'%len(nodes);nodes[key]=name
 x,y=p
 poly=[[x-4,y],[x+4,y],[x+4,y+2],[x-4,y+2]]
 solids.append(dict(id=name,name='修复石阶落脚台',region=region,kind='repair_landing',polygon=poly,surface=poly[:2],wall_climbable=False,one_way=True))
 masks.append(dict(region=region,polygon=[[x-8,y-140],[x+8,y-140],[x+8,y+12],[x-8,y+12]]))
 return name
edges=set()
def curved_surface(start,end,flight_index,anchors):
 dx=end[0]-start[0];dy=end[1]-start[1]
 distance=abs(dx)
 segments=max(3,math.ceil(distance/14.0))
 requested=1.8+(flight_index%3)*0.35
 phase=(flight_index%5)*math.pi/7
 def sample(amplitude,direction):
  points=[]
  for index in range(segments+1):
   t=index/segments
   # Spread the small bend through the first segment as well as the middle.
   # Shared spawn routes diverge immediately; a squared sine arch leaves them nearly
   # coincident for several pixels, inside the player's floor-snap distance.
   arch=math.sin(math.pi*t)**0.35*(0.84+0.16*math.cos(2*math.pi*t+phase))
   roll=0.18*math.sin(math.pi*t)*math.sin(2*math.pi*t+phase)
   points.append([start[0]+dx*t,start[1]+dy*t+direction*amplitude*(arch+roll)])
  points[0]=[float(start[0]),float(start[1])]
  points[-1]=[float(end[0]),float(end[1])]
  return points
 def steepest(points):
  return max(abs(b[1]-a[1])/abs(b[0]-a[0]) for a,b in zip(points,points[1:]))
 def candidate(direction):
  low=0.0;high=requested
  for _ in range(20):
   middle=(low+high)/2
   if steepest(sample(middle,direction))<0.97:low=middle
   else:high=middle
  return sample(low,direction)
 def clearance(points):
  # Keep unrelated authored landings from being hidden inside a curved flight.
  # Crossings remain possible, but the collision surface should pass clearly to
  # one side so the intended landing owns its visible top face.
  best=math.inf
  for anchor in anchors:
   ax,ay=map(float,anchor)
   if ax<=min(start[0],end[0])+8 or ax>=max(start[0],end[0])-8:continue
   if (abs(ax-start[0])<1 and abs(ay-start[1])<1) or (abs(ax-end[0])<1 and abs(ay-end[1])<1):continue
   linear_y=start[1]+(end[1]-start[1])*(ax-start[0])/(end[0]-start[0])
   if abs(ay-linear_y)>8.0:continue
   for a,b in zip(points,points[1:]):
    if min(a[0],b[0])<=ax<=max(a[0],b[0]):
     t=(ax-a[0])/(b[0]-a[0])
     best=min(best,abs((a[1]+(b[1]-a[1])*t)-ay))
     break
  return best
 up=candidate(-1);down=candidate(1)
 up_clearance=clearance(up);down_clearance=clearance(down)
 if math.isclose(up_clearance,down_clearance,rel_tol=0.0,abs_tol=1e-6):
  return up if flight_index%2==0 else down
 return up if up_clearance>down_clearance else down

def path(points,region):
 expanded=[points[0]]
 for p in points[1:]:
  a=expanded[-1]
  if abs(p[1]-a[1])>max(1,abs(p[0]-a[0])-8)*1.0:
   # A visible switchback replaces an over-steep perspective flight.
   detour=min(a[0],p[0])-abs(p[1]-a[1])-28
   if detour<20:detour=max(a[0],p[0])+abs(p[1]-a[1])+28
   expanded.append((detour,(a[1]+p[1])/2))
  expanded.append(p)
 local_anchors=route_anchors+expanded
 for a,b in zip(expanded,expanded[1:]):
  edge=tuple(sorted((a,b)))+(region,)
  if edge in edges:continue
  edges.add(edge);direction=1 if b[0]>a[0] else -1
  start=[a[0]+4*direction,a[1]];end=[b[0]-4*direction,b[1]]
  if abs(end[0]-start[0])<1:continue
  flight_id='repair_flight_%03d'%len(edges)
  surface=curved_surface(start,end,len(edges)-1,local_anchors)
  top=surface if start[0]<end[0] else list(reversed(surface))
  poly=[p[:] for p in top]+[[p[0],p[1]+2] for p in reversed(top)]
  solids.append(dict(id=flight_id,name='修复石阶',region=region,kind='repair_flight',polygon=poly,surface=surface,wall_climbable=False,one_way=True))
  corridor_path=[surface[0][:]]+surface[1:-1]+[surface[-1][:]]
  corridor_path[0][0]-=direction*5
  corridor_path[-1][0]+=direction*5
  corridor=[ [p[0],p[1]-140] for p in corridor_path ]+[ [p[0],p[1]+12] for p in reversed(corridor_path) ]
  masks.append(dict(id=flight_id,region=region,polygon=corridor))
 return [dict(pos=list(p),surface_id=node(p,region),action='walk' if i else 'setup',cue='沿可见修复石阶前进') for i,p in enumerate(expanded)]
spawn=(781,524);court=(1037,416);bow=(1588,191);forge=(116,359);portal=(1022,538);B=(1381,760);soul=(289,628)
prefix=[spawn,(868,515),(909,489),(990,442),court]
east=prefix+[(1100,443),(1237,500),(1395,432),(1280,390),(1135,353),(1164,271),(1388,307),(1480,281),(1550,255),bow]
west=[spawn,(690,511),(632,443),(575,483),(451,480),(344,440),(279,451),(190,418),forge]
summit=prefix+[(932,358),(1010,323),(976,289),(920,240),(970,167),(953,136),(1000,103)]
under=[B,(1265,728),(1153,728),(1080,810),(955,837),(840,790),(716,728),(779,659),(639,695),(512,753),(443,798),(356,761),(235,746),(179,659),soul]
routes=[]
def route(id,points,region='mountain'):
 w=path(points,region);routes.append(dict(id=id,region=region,waypoints=w));return w
route('central_to_summit',summit)
route('central_to_east',east)
route('central_to_west',west)
route('underworld_return',under+under[-2::-1],'underworld')
route('bow_to_spawn',east[::-1]);route('forge_to_spawn',west[::-1])
route('spawn_to_portal',[spawn,(875,540),portal]);route('portal_to_spawn',[portal,(875,540),spawn])
main_count=len(routes)
route('west_upper_loop',[forge,(244,345),(387,335),(476,326),(508,242),(363,295),(273,251),(207,221),(101,147)])
route('under_east_loop',[B,(1530,758),(1622,726),(1560,671),(1460,831),(1360,834),B],'underworld')
data['main_route']=routes[:main_count];data['branch_paths']=routes[main_count:]
data['solids']+=solids;data['repair_corridors']=masks
for key,point,region in [('spawn',spawn,'mountain'),('bow',bow,'mountain'),('forge',forge,'mountain'),('mother_mid',(1010,323),'mountain'),('summit',(1000,103),'mountain'),('upper_portal',portal,'mountain'),('underworld_portal',B,'underworld'),('soul',soul,'underworld')]:
 data['landmarks'][key]=dict(pos=list(point),surface_id=node(point,region))
(ROOT/'data/painted_collision.json').write_text(json.dumps(data,ensure_ascii=False,indent=2),encoding='utf-8')
print('Visible repairs:',len(solids),'supports;',len(masks),'clearance corridors')
