"""根据 P11 乙案快照和独立局部地形编译地图。只在 P12 目录内读写。"""
from pathlib import Path
import csv, json, math, re
ROOT = Path(__file__).resolve().parents[1]
SNAP = ROOT / '资料'
def readcsv(file):
    with (SNAP / file).open(encoding='utf-8-sig',newline='') as f:
        return list(csv.DictReader(f))
def savecsv(file, rows):
    with (ROOT / file).open('w',encoding='utf-8-sig',newline='') as f:
        w=csv.writer(f)
        w.writerows(rows)
def origin(s):
    return json.loads(re.search(r'\[.*\]',s).group())
route=json.loads((SNAP/'乙案.json').read_text(encoding='utf8'))
# 每条折线为从左到右的连续脚面。离散台阶分别列出，向下为正。
floors = {
 'S': [[0,404,364,404,538,330,810,330,978,255,1280,255],
       [494,504,795,504,927,538,1280,538]],
 'fern': [[0,536,370,536,518,466,732,466,891,536,1280,536],
          [393,318,625,318],[668,176,946,176],[992,327,1190,327]],
 'brook': [[0,536,170,536,294,492],[428,492,549,492,680,446,825,446],
           [961,499,1060,536,1280,536],[590,269,839,269]],
 'falls': [[0,536,300,536,459,485,885,485,1050,536,1280,536],
           [288,334,536,334],[540,198,842,198],[960,351,1200,351]],
 'sun': [[0,536,1280,536],[540,362,918,362],[897,204,1164,204],[195,368,430,368]],
 'E': [[0,483,303,483,490,401,755,401,925,334,1280,334]],
 'W': [[0,443,264,443,387,396,968,396,1080,437,1280,437],[423,568,908,568]],
 'U': [[0,312,397,312,550,380,830,380,1050,292,1280,292],[483,546,1220,546]],
 'D': [[0,452,275,452,499,530,734,530,1003,416,1280,416]],
 'pool': [[0,536,327,536,505,452,785,452,981,536,1280,536],
          [257,314,484,314],[485,196,718,196],[871,295,1165,295]],
 'lotus': [[0,536,269,536],[402,488,517,488,662,444,838,444],[972,498,1074,536,1280,536],
           [524,271,735,271]],
 'soul': [[0,555,192,555,370,609,559,609,740,536,1280,536],
          [334,428,610,428],[624,343,852,343],[867,160,1220,160],[69,365,264,365]],
 'T': [[0,485,360,485,581,388,830,388,1014,310,1280,310]],
 'M': [[0,559,1280,559],[340,397,768,397],[713,234,1210,234]],
 'P': [[0,485,247,485,437,399,586,344,915,344,1092,418,1280,418]],
 'axis': [[0,536,317,536,451,533,811,533,946,536,1280,536],
          [211,389,422,389],[480,260,805,260],[862,376,1086,376]],
 'coal': [[0,573,248,573,479,482,628,482,796,536,1280,536],
          [48,407,282,407],[290,253,566,253],[770,350,1097,350]],
 'fire': [[0,538,228,538,411,448,666,448,869,536,1280,536],[397,271,744,271]],
 'bell': [[0,536,276,536,490,442,726,442,937,536,1280,536],[292,287,562,287]],
 'wind': [[0,536,360,536,542,465,690,465,835,397,885,397,1040,477,1148,536,1280,536],
          [201,344,455,344]],
 'bridge': [[0,536,190,536,304,487],[470,441,795,441],[961,487,1084,536,1280,536]],
 'summit': [[0,536,299,536,515,456,688,456,897,536,1280,536],[604,304,967,304],[166,362,385,362]],
}
# 归魂台从莲门向右下行，取消近距离重叠的旧低台。


# 外界同一旧站面上原有多个出口，按实际功能拆开；索和井另有运行中的过渡空间。
ports={
 'S':{18:(1080,255),24:(1090,538),28:(105,404)},
 'E':{19:(126,483),29:(1115,334)},
 'W':{20:(650,568),29:(134,443),30:(1156,437)},
 'U':{24:(124,312),25:(1010,546),30:(1110,292)},
 'D':{21:(1090,416),25:(124,452)},
 'T':{22:(148,485),26:(1120,310)},
 'M':{26:(133,559),27:(542,397),31:(1080,234)},
 'P':{23:(124,485),28:(1160,418),31:(499,None)}
}
# 17 个独立莲子 ID，低层回环不增加换场。坐标为可站脚点。
seeds={'fern':(1086,327),'brook':(714,269),'falls':(401,334),'sun':(322,368),'arch':(1230,536),
       'axis':(978,376),'root':(940,350),'coal':(553,482),'fire':(584,271),'bell':(406,287),
       'pool':(974,295),'pearl':(1136,536),'lotus':(611,271),'soul':(161,365),
       'wind':(311,344),'bridge':(634,441),'summit':(249,362)}
# 细分炉庭关卡，刻意分隔取弓/进门、打击/通行。
questX=[634,429,429,568,721,855,455,855,917,721,627,627,627,627,912,708,774]
rooms={}
paths=[['地点','线号','片段','x1','y1','x2','y2','坡度','坡角度','碰撞','左安全脚点','右安全脚点','站立式']]
def y_at(line,x):
    for (x0,y0),(x1,y1) in zip(line,line[1:]):
        if x0<=x<=x1:
            return y0+(x-x0)*(y1-y0)/(x1-x0)
def support(r, x,y=None):
    for i,line in enumerate(r['lines']):
        v=y_at(line,x)
        if v is not None and (y is None or abs(v-y)<1e-5):
            assert min(x-line[0][0],line[-1][0]-x)>=30,(r['name'],i,x,v)
            return [x,round(v,4),i]
    raise ValueError((r['name'],x,y))
for a in readcsv('双案节点.csv'):
    if a['方案']!='B':continue
    key=a['ID']
    lines=[list(map(list,zip(A[::2],A[1::2]))) for A in floors[key]]
    cave=a['类别']=='古道'
    rooms[key]={'name':a['地点'],'cave':cave,'grid':origin(a['地表站面或旧室格']) if cave else None,
                'lines':lines,'ports':[],'seeds':[],'springs':[], 'zone':
                'night' if key in ['D','lotus','pool','soul','T'] else 'fire' if key in ['W','coal','fire','bell'] else
                'high' if key in ['P','M','summit','sun','wind','axis','bridge','E'] else 'mist'}
    for i,l in enumerate(lines):
        for j,((x0,y0),(x1,y1)) in enumerate(zip(l,l[1:])):
            assert x1>x0
            k=(y1-y0)/(x1-x0)
            assert abs(k)<0.7,(key,k)
            paths.append([a['地点'],i,j,x0,y0,x1,y1,round(k,5),round(math.degrees(math.atan(k)),3),
                          '向下相交，向上穿过',l[0][0]+30,l[-1][0]-30,f'y = {y0} + (x - {x0}) × ({y1-y0} / {x1-x0})'])
edges=[]
landings=[['通道','类型','出发地点','到达地点','P11到达脚点','P12局部x','P12局部y','线号','安全落区左','安全落区右','走向x','走向y','条件','保留与调整']]
for n,row in enumerate([r for r in readcsv('门槛落点返程.csv') if r['方案']=='B'],1):
    a,b,gate,bit,label=route['E'][n-1]
    assert [rooms[a]['name'],rooms[b]['name'],label,int(row['破纹位值'])]==[row['起站'],row['终站'],row['通道'],bit]
    info={'id':row['边号'],'a':a,'b':b,'name':label,'need':[0,1,15,16,17][gate],'seal':bit,'main':row['用途']=='主线'}
    assert info['id']==f'B{n:02d}'
    edges.append(info)
    for dest,src,col in [(b,a,'正向到达脚点'),(a,b,'反向到达脚点')]:
        r=rooms[dest]; other=rooms[src]; old=origin(row[col])
        xyz=support(r,*(old if r['cave'] else ports[dest][n]))
        x,y,i=xyz
        direction=[0,0]
        if r['grid'] and other['grid']:
            direction=[(u>v)-(u<v) for u,v in zip(other['grid'],r['grid'])]
        r['ports'].append(dict(edge=n-1,to=src,at=xyz,out=direction,fromP11=old))
        line=r['lines'][i]
        landings.append([info['id'],label,other['name'],r['name'],str(old),x,y,i,max(x-42,line[0][0]+30),
                         min(x+42,line[-1][0]-30),*direction,row['通行条件'],'古道原脚点' if r['cave'] else '外界拆分重叠门，改用独立局部脚点'])
for row in readcsv('17区取舍.csv'):
    k=row['旧ID']
    r=next(r for r in rooms.values() if r['name']==row['乙莲子归属'])
    r['seeds'].append(dict(id=k,at=support(r,*seeds[k])))
rooms['falls']['springs'].append(support(rooms['falls'],689,485))
quests=[]
for row,x in zip(readcsv('进度表.csv'),questX):
    key=next(k for k,r in rooms.items() if r['name']==row['任务地点'])
    quests.append(dict(room=key,at=support(rooms[key],x),title=row['成功动作'],key='K' if len(quests) in (14,16) else 'E'))
assert len(quests)==17 and len(edges)==31 and len(rooms)==22
for key,r in rooms.items():
    for i,p in enumerate(r['ports']):
        for q in r['ports'][:i]:
            assert math.dist(p['at'][:2],q['at'][:2])>=104
    # 出口包围区按门牌上缘与落点下方留白定界，单次取景须容纳所有出口的高度。
    heights=[p['at'][1] for p in r['ports']]+[q['at'][1] for q in quests if q['room']==key]
    r['framing']=[min(heights)-118,max(heights)+48]
    assert r['framing'][1]-r['framing'][0] <= 543.75
    r['rescueY']=max(y for line in r['lines'] for x,y in line)+145
cfg={'stepHz':60,'worldWidth':1280,'body':[30,58],'spawn':['S',288,404,0],'safeEdge':30,'safeTicks':12,'gateRadius':48,
     'cave':dict(speed=410,jump=636,g=1600,accel=4400,brake=2900,grace=.105,buffer=.13,maxFall=1024,spring=1060,pad=12),
     'surface':dict(speed=390,jump=590,g=1450,grace=0,buffer=.075,pad=0,snap=12),
     'camera':dict(width=1160,height=543.75,canvas=[1280,600],look=0.22,lookResponse=3.6,smoothing=7,
                   gutter=32,dropMargin=48,offset=92,maxPan=132),
     'rides':{'B29':[1540,224,367,82,2.7],'B30':[1450,191,468,47,2.45],'B26':[520,890,187,0,2.35]}}
db=dict(config=cfg,rooms=rooms,edges=edges,quests=quests)
(ROOT/'地形.json').write_text(json.dumps(db,ensure_ascii=False,indent=2),encoding='utf8')
savecsv('碰撞站立线.csv',paths)
savecsv('落点与门向.csv',landings)
print(len(rooms),'rooms',len(edges),'gates',len(paths)-1,'segments',len(landings)-1,'arrivals')


