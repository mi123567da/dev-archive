"""Visual continuity notebook. The PDF, standalone vector pages and raster copies share coordinates."""
from tiles import *
SURF='#192F38';DEEP2='#142730';RULE='#3F575E';RIVER='#74BFCB';SAND='#E9C898';GRAY='#8DA2A6';GLOW='#EFA862'
W=1080;H=694
def begin(name,tag,lead,note,dark=True):
 a.page(name,DARK if dark else CREAM)
 a.top(f'{tag}    /    {a.n:02d}     ·     10',lead,note,dark)
def foot(s,dark=True):a.foot(s,dark)
def label(x,y,t,color=GOLD,z=12,align='l',maxw=0):a.text(x,y,t,z,color,'b',align,maxw)
def note(x,y,t,color=MIST,z=12,align='l',maxw=0):a.text(x,y,t,z,color,'m',align,maxw)
def path(ls,c,w=1,dash=(),arrow=False):
 for i,((x,y),(x1,y1)) in enumerate(zip(ls,ls[1:])):
  if arrow and i==len(ls)-2:a.arrow(x,y,x1,y1,c,w,max(w*2.3,7),dash)
  else:a.ln(x,y,x1,y1,c,w,dash)
def imgrow(names,y,width,gap=10,x=39,captions=None,dark=True):
 for j,n in enumerate(names):
  f=img(n) if isinstance(n,str) else n
  left=x+j*(width+gap);a.pic(f,left,y,width)
  if captions:label(left,y+width*9/16+20,captions[j],MIST if dark else SUB,11,maxw=width)
def no(x,y,n,color=GOLD):
 a.dot(x,y,12,color);label(x,y+4,str(n),DARK,11,'c')
def box(x,y,w,h,lw=1,c=GOLD):
 path([(x,y),(x+w,y),(x+w,y+h),(x,y+h),(x,y)],c,lw)
def roof(x,y,k=1,col=SAND):
 a.rect(x-12*k,y-11*k,24*k,11*k,col)
 a.poly([(x-17*k,y-11*k),(x-4*k,y-18*k),(x+9*k,y-18*k),(x+17*k,y-11*k)],col)
 a.rect(x-3*k,y-7*k,6*k,7*k,SURF)
def peak(x,y,k=1,col='#27444D'):
 a.poly([(x-67*k,y),(x-35*k,y-40*k),(x-24*k,y-73*k),(x-9*k,y-86*k),(x+18*k,y-81*k),(x+27*k,y-44*k),(x+72*k,y)],col)
 a.poly([(x-67*k,y),(x-35*k,y-40*k),(x-24*k,y-73*k),(x-9*k,y-86*k),(x-14*k,y-59*k),(x-10*k,y-43*k),(x-27*k,y-12*k),(x-33*k,y)],'#395761')
def start():
 begin('一扇门与两次落斧','叙事全图','他要劈开华山，先得学会停手。','从沉香离开家起，记住右门柱边的那一小块黑。十二分二十三秒后，会有人从那里走出来。')
 imgrow(['DOOR','CHAMBER','STRIKE','BLOCK'],135,243,10,captions=['01′27″    放手，儿子走了','06′42″    再转就要压住人','12′30″    第二斧落向主印','13′50″    手在抖，脚没有退'])
 y=360
 note(40,326,'正片时长    /    15′24″',MIST,11);note(1040,326,'横向宽度按章长绘制，每格一章',MIST,11,'r')
 def pos(v):return 39+1002*v/924
 for j,c in enumerate(C):
  x=pos(c['start']);w=c['dur']*1002/924
  z=c['ch'];co=GOLD if z in (2,19) else RUST if z in (5,17) else BLUE if z in (10,13) else '#24434D'
  a.rect(x,y-18,w-2,35,co);label(x+w/2-1,y+4,f'{z:02d}',DARK if co!='#24434D' else LIGHT,11,'c')
 for v,t in [(0,'00′00″'),(201,'03′21″'),(402,'06′42″'),(578,'09′38″'),(717,'11′57″'),(817,'13′37″'),(924,'15′24″')]:
  x=pos(v);a.ln(x,y+18,x,y+26,RULE,1.4);note(x,y+42,t,MIST,10,'l' if v==0 else 'r' if v==924 else 'c')
 for j,(tag,first,last,col,txt)in enumerate([
 ('父亲',87,830,GOLD,'从让门到守门'),
 ('沉香',203.9,754.45,RUST,'从急着砍到等锣响'),
 ('母亲',410,563,BLUE,'从门后伸手到亲手合图')]):
  y=439+j*50;xx=pos(first);yy=pos(last)
  label(39,y+4,tag,col,12)
  a.ln(xx,y,yy,y,col,1.4);a.dot(xx,y,5,DARK,col,2);a.dot(yy,y,5,col)
  w=width(txt,'m',12)+22;a.rect((xx+yy-w)/2,y-11,w,22,DARK);note((xx+yy)/2,y+4,txt,LIGHT,12,'c')
 a.ln(39,574,1041,574,RULE,.8)
 a.text(39,615,'“你这一剑，收得住吗？”',24,LIGHT,'k')
 note(1041,613,'开场问的是一把木剑。到山顶，斧头已经在他手里。',MIST,13,'r')
 foot('章号可在《导演手册》中直接搜索。金色是两场家门戏，橙色是两次落斧，蓝色是井下的选择。')
def door():
 begin('同机位与两条动线','家门调度','盯住右门柱，别跟着人走。','左灯、右灶、门槛都不动。第一回，把门洞还给空院。第二回，让父亲把空院挡住。')
 x,y,w=39,142,573;h=w*9/16
 a.pic(img('EMPTY'),x,y,w)
 L=x+.29*w;R=x+.70*w;T=y+.89*h
 for xx,t in [(L,'29%'),(R,'70%')]:
  a.ln(xx,y,xx,y+h,GOLD,1,(4,3));label(xx,135,t,GOLD,10,'c')
 a.ln(x+10,T,x+w-10,T,BLUE,1,(5,3))
 a.rect(x+5,T-19,78,17,DARK);label(x+10,T-6,'槛顶  89%',BLUE,10)
 a.ln(L,y+25,R,y+25,GOLD,1)
 for xx in (L,R):a.ln(xx,y+20,xx,y+30,GOLD,1.5)
 a.rect(R+7,y+63,58,23,DEEP);note(R+36,y+79,'退入这里',GOLD,11,'c')
 for x1,t,col in [(x+10,'左桌铜灯',GOLD),(x+w*.485,'外景冷光',BLUE),(x+w-66,'右灶铁壶',GOLD)]:
  label(x1,487,t,col,11)
 a.ln(638,130,638,494,RULE,1)
 for j in range(2):
  bx=664;by=135+188*j
  label(bx,by+8,'0205    /    让开' if not j else '1903    /    站回去',GOLD,14)
  note(1040,by+8,'俯视    ·    上方通向院子',MIST,10,'r')
  by+=22;a.rect(bx,by,376,139,DEEP2);a.rect(bx+118,by,140,71,'#294651')
  a.rect(bx+257,by+70,72,69,'#0B141B')
  a.ln(bx+118,by+70,bx+258,by+70,BLUE,3)
  for ix in (118,258):a.rect(bx+ix-5,by+62,10,16,'#B7855A')
  note(bx+20,by+33,'院外',MIST,10);note(bx+20,by+112,'屋内',MIST,10)
  if not j:
   a.dot(bx+145,by+92,8,BLUE);a.dot(bx+205,by+87,8,GOLD)
   path([(bx+145,by+81),(bx+145,by+37),(bx+105,by+18)],BLUE,2.5,arrow=True)
   a.arrow(bx+218,by+88,bx+295,by+114,GOLD,2.8)
   a.dot(bx+305,by+117,8,GOLD)
   note(bx+144,by+121,'沉香',BLUE,11,'c');note(bx+204,by+112,'父亲',GOLD,11,'c')
   note(bx+285,by+46,'两小步',GOLD,11)
  else:
   a.dot(bx+151,by+16,9,RUST);a.arrow(bx+151,by+28,bx+162,by+54,RUST,2.8)
   note(bx+175,by+22,'杨戬',RUST,11)
   a.dot(bx+305,by+118,8,'',GOLD,2);a.arrow(bx+292,by+116,bx+212,by+88,GOLD,2.8)
   a.dot(bx+201,by+86,8,GOLD);a.ln(bx+201,by+86,bx+258,by+70,GOLD,3)
   note(bx+197,by+118,'父亲',GOLD,11,'c');note(bx+280,by+66,'掌根',GOLD,11)
 a.ln(39,512,1041,512,RULE,.8)
 for j,(t,d) in enumerate([('35 mm    /    机高 1.27 米','屋内正轴锁机。不越轴，不把观众挪到院里。'),('左出    /    右退','沉香背对镜头，从左半扇走远。父亲退回灶边，肩线塌下。'),('脚留在画里','再见杨戬，先从那片黑里站起来。手搭在门框上，给两双鞋各留一侧。')]):
  xx=39+j*341;label(xx,543,t,LIGHT,15)
  a.para(xx,567,295,d,12.5,21,MIST,limit=3)
 foot('虚线是排戏时的构图目标。Flow 画幅里的槛顶略低，位置约在画高 92%。两次都以同一根木柱和槛边对齐。')
def pressure():
 begin('杨戬的压迫先到','权力与声音','先让观众知道，他能一刀拦下谁。','山门前让沉香仰头。到了家门口，镜头留在凡人这边。',False)
 imgrow(['BLADE','POWER','YANG'],130,327,10,captions=['0401    /    02′33.2″    刀先到','0401    /    02′35.6″    顺刀杆向上看','0402    /    02′37″    做决定的人'],dark=False)
 a.text(39,386,'“封山令是我签的。你娘，也是我亲自送来的。”',20,INK,'k')
 note(1041,384,'这句话说完，回家那声铁响就够了。',SUB,12,'r')
 a.ln(39,411,1041,411,LINE,1)
 label(39,438,'饭桌到门口   /   累计秒数从 1901 开始',BRICK,12)
 start=70;end=1015
 def X(t):return start+(end-start)*t/21
 y=523;a.ln(start,y,end,y,INK,1.2)
 for r in range(22):a.ln(X(r),y-2,X(r),y+3,SUB,.6)
 for j,(t,k,lbl) in enumerate([(.8,'碗放下','0.8 秒'),(2.7,'铁响在画外','2.7 秒'),(7.4,'院左露刀','7.4 秒'),(10.6,'铁靴踩水','10.6 秒'),(13,'转回旧机位','13 秒'),(14.9,'父亲才动','14.9 秒'),(16.8,'右掌抵框','16.8 秒'),(18,'靴停','18 秒'),(21,'切手部','21 秒')]):
  x=X(t);dy=1 if j%2 else -1
  cc=BRICK if j in [1,2,3,7] else INK
  a.ln(x,y,x,y+dy*21,cc,1);a.dot(x,y,4,cc)
  label(x,y+dy*38+4,k,cc,12,'c');note(x,y+dy*55+4,lbl,SUB,10,'c')
 a.rect(39,607,1002,27,'#EEE3D0')
 note(53,625,'杨戬进院以前，观众已听见他。转回正轴后再留近两秒给铁甲逼近，父亲最后拿这一小步，抵住整座山。',INK,12)
 foot('声音与动作按正片标记。1901 的铁声起于 13′39.7″，1903 起于 13′50″。入选试拍中的手和靴有约数帧浮动。',False)
def strip():
 begin('两场门戏逐秒看','Flow 实拍对照'.replace('实拍','试拍'),'八秒对八秒。看右边那个人。','每列截在同一时刻，A02 和 B03 取自入选的两个 Google Flow 视频。最下方是同机位的 SVG 尾帧。')
 for j,(t,act) in enumerate(zip(['0.00','1.85','3.75','5.45','7.95'],['手还搭着','一人先动','去路分开','脚步停住','看谁在门中'])):
  x=39+j*202
  label(x,139,t+' 秒',GOLD,12);note(x+194,139,act,MIST,11,'r')
 for n,code in enumerate(['A02','B03']):
  y=151+151*n
  imgrow([tile(code,j)for j in range(5)],y,194,8)
  label(39,y+130,code,GOLD,12)
  note(96,y+130,'父亲先松肩，沉香背着镜头向外走，到院墙折左。儿子已经走远了，父亲仍在找地方缩进去。' if not n else '杨戬先动。父亲从右侧扑向门中，右手拍柱，膝盖下沉。杨戬的刀一直竖着，他没有跨过门槛。',LIGHT,12)
 a.ln(39,447,1041,447,RULE,.7)
 imgrow([tile('0205',4),tile('1903',4)],466,241,9,captions=['0205   /   让出的门','1903   /   这回没退'])
 label(564,485,'退到框后，再把框撑住。',LIGHT,18)
 note(564,518,'第一段里父亲退得比预演早，末尾又扶了一下框。',MIST,12.5)
 note(564,544,'第二段两只布鞋挨着槛边，杨戬的铁靴仍在院中。',MIST,12.5)
 note(564,570,'接 1904 手脚特写，交代父亲还在怕，站位却没有让开。',MIST,12.5)
 label(564,613,'随片可看    /    两道门  ·  同秒四格.mp4',GOLD,12)
 foot('两段试拍均为横幅 1280 × 720，24 帧每秒。截帧按最接近的原始画格取样。两个动作的实际早晚有别，保留差异。')
def hands():
 begin('父亲怎么走回来','人物调度','两场门戏中间，再让他敲一次别人的门。','在家里他能拦住儿子。到了失踪矿工的母亲门口，手举起来，停在还差一寸的地方。',False)
 y=134
 imgrow(['GRIP',tile('1203'),tile('1204')],y,327,10,captions=['0204　他怕儿子也被关进去','1203　走了几步，听见屋里的咳嗽','1204　回来，敲了两下'],dark=False)
 xs=[75,261,447,633,819,1005];ys=[405,458,487,446,391,426]
 path(list(zip(xs,ys)),SUB,1.3)
 for j,(x,y,t1,t2) in enumerate(zip(xs,ys,['抓肩','贴着柱子滑下','手放回身侧','转身敲门','掌根撑住柱子','他才松开'],['01′19″','01′33″','08′21″','08′31″','13′54″','14′36″'])):
  a.dot(x,y,6,BRICK);label(x,y-15,t1,BRICK,12,'c');note(x,y+24,t2,SUB,11,'c')
 a.ln(39,532,1041,532,LINE,1)
 for j,(v,k) in enumerate([('“那她一个人，怕不怕？”','儿子等着父亲自己松开。'),('“婶子，是我。”','拳头再举起来，先承认自己没来问。'),('“吃了饭再走。”','母亲说完，才轮到父亲让路。')]):
  xx=39+j*340;a.text(xx,573,v,18,INK,'k');note(xx+5,607,k,SUB,12.5)
 foot('手势按出场顺序排列，横向间距为了阅读作了压缩。门与门之间，他先做了一件别人也能看见的小事。',False)

def wheel():
 begin('铁轮与双闸','地下空间','右边刚看见母亲，左边就要压住十二个人。','同一根链带两道闸。机位留在轮子前，矿工始终在左边，托灯的手始终在右边。')
 for j,(head,ve,dsc) in enumerate([('1001    /    先开右闸',1,'右侧抬起一掌，左栅下沉。阿梁喊停。'),('1003    /    把轮子转回来',-1,'左栅升起，右侧落下。母子之间又是一道门。'),('1006    /    先支木梁，再撬销',0,'矿工出来顶住左闸，众人分头拉起石闩。')]):
  x=39+j*338;cy=293;cx=x+163;a.rect(x,135,326,292,DEEP2)
  label(x+15,160,head,LIGHT,13)
  for ix in (0,1):
   xx=x+21+ix*208;m=ve if ix==0 else -ve
   a.rect(xx,231,76,137,DARK)
   for dx in [0,72]:a.rect(xx+dx,222,4,153,'#57727A')
   a.ln(xx,228,xx+76,228,GRAY,4)
   if ix:
    a.dot(xx+38,351,10,GOLD);a.dot(xx+38,351,4,'#FDECCA')
   else:
    for h1 in range(3):a.dot(xx+17+21*h1,355-6*(h1%2),7,BLUE)
   bottom=343 if m==1 else 297
   a.rect(xx+5,233,66,bottom-233,'#2A454E')
   if not ix:
    for tx in range(9,73,14):a.ln(xx+tx,234,xx+tx,bottom,'#88A8AB',3)
   else:
    for ii in range(3):a.ln(xx+6,245+ii*17,xx+69,245+ii*17,'#415E64',1)
   a.ln(xx+5,bottom,xx+71,bottom,BLUE if not ix else GOLD,4)
   if m==1:a.arrow(xx+38,253,xx+38,321,RUST,4,12)
   elif m==-1 or ix:a.arrow(xx+38,314,xx+38,252,GOLD,4,12)
   else:
    a.ln(xx+5,305,xx+71,305,SAND,6)
    for xx2 in [xx+14,xx+62]:a.ln(xx2,305,xx2,368,SAND,6)
   label(xx+38,392,['左  矿工','右  母亲'][ix],BLUE if not ix else GOLD,11,'c')
  for k in [0,1]:
   u=x+59+208*k
   path([(u,228),(u,199),(cx-(1-k*2)*27,199),(cx-(1-k*2)*27,cy-16)],GRAY,1.9,(4,2))
   a.dot(u,199,6,DEEP,GRAY,2)
  a.dot(cx,cy,35,DARK,GOLD,3)
  for r0 in (0,math.pi/4,math.pi/2,math.pi*.75):
   dx=math.cos(r0)*33;dy=math.sin(r0)*33;a.ln(cx-dx,cy-dy,cx+dx,cy+dy,GOLD,2)
  a.dot(cx,cy,8,GOLD)
  if ve:
   pts=[(cx+math.cos(rr)*47,cy+math.sin(rr)*47)for rr in np.linspace(-math.pi*.05,-math.pi*1.05,19)]
   path(pts if ve>0 else pts[::-1],GOLD,2.2,arrow=True)
   note(cx,364,'左手下拉' if ve>0 else '肩膀反压',MIST,11,'c')
  else:
   a.dot(cx,cy,7,DARK,GRAY,2);a.arrow(cx,cy+11,cx,cy+45,GOLD,2,8)
   a.rect(cx-7,cy+48,14,5,GOLD);note(cx,369,'脱销',MIST,11,'c')
  note(x+163,414,dsc,MIST,10.9,'c',303)
  a.pic(tile(['1001','1003','1006'][j]),x,438,326)
 foot('06′42″   拉轮    /    06′56″   反转    /    07′04″   母亲把灯光送给矿工    /    07′12″   数齐十二人    /    07′19″   脱销')
def waterways():
 begin('旧河与旁沟','水路示意','让观众知道，这一次水会去哪里。','图中画的是水流和村子的相对位置。山印在上游，矿工的铜锣放在能同时看到两路进水的位置。')
 for j in range(2):
  x=39+j*508;cx=x+246
  a.rect(x,131,494,369,DEEP2)
  label(x+18,157,'第一斧    /    外门已破' if j==0 else '第二斧    /    两道旧槽都已过水',GOLD,14)
  note(x+473,157,['03′21″','12′30″'][j],MIST,11,'r')
  for xx,k in [(cx-65,.56),(cx+69,.55),(cx,.84)]:peak(xx,245,k)
  label(cx,226,'山印',LIGHT,12,'c')
  a.dot(cx,247,6,GOLD)
  for side in (-1,1):
   run=[(cx,247),(cx+side*66,269),(cx+side*119,292),(cx+side*132,323)]
   cc=RIVER if j else RULE;path(run,cc,5,(4,4) if not j else (),False)
   note(cx+side*154,277,'旧槽一' if side<0 else '旧槽二',cc if j else MIST,11,'c')
   if not j:
    xx=cx+side*117
    a.ln(xx-7,284,xx+7,298,RUST,3);a.ln(xx-7,298,xx+7,284,RUST,3)
    path([run[-1],(cx+side*164,373),(cx+side*175,462)],RULE,3,(5,5))
   elif side<0:
    path([run[-1],(cx-149,349),(cx-178,370),(cx-186,408),(cx-166,468)],RIVER,5,arrow=True)
   else:
    path([run[-1],(cx+158,332),(cx+185,375),(cx+169,422),(cx+165,468)],RIVER,5,arrow=True)
  for u,v,k in [(-53,374,.83),(-20,396,1.2),(18,364,1.1),(49,390,.85),(-42,415,1),(28,422,1.25)]:roof(cx+u,v,k)
  note(cx,449,'村 口',LIGHT,12,'c')
  a.ln(cx-137,355,cx-131,366,RUST,5);a.ln(cx-122,370,cx-114,381,RUST,5)
  if j==0:
   path([(cx,251),(cx-6,278),(cx-53,321),(cx-110,330),(cx-128,366),(cx-67,389)],RUST,5,arrow=True)
   label(cx+4,296,'黑水',RUST,12)
   note(cx-226,355,'西闸冲垮',RUST,11)
  else:
   a.ln(cx-128,324,cx-111,334,GOLD,2);a.dot(cx-99,334,9,DEEP2,GOLD,2)
   note(cx-81,339,'阿梁看见两路水',GOLD,11)
   note(cx-215,335,'开旁沟',RIVER,12)
   note(cx-111,393,'残闸',RUST,11)
   note(cx+163,487,'空谷',RIVER,11,'c');note(cx-161,487,'空谷',RIVER,11,'c')
  a.ln(x+13,480,x+37,480,RUST if not j else BLUE,3)
 a.ln(39,521,1041,521,RULE,1)
 for j,(n,s,sub)in enumerate([('1401','杨戬撤侧印','先放回两道旧河，主印还留着。'),('1404','公冶衡改道','西闸当天修不好，先挖村外旁沟。'),('1703','第二道槽进水','等白浪折进旁沟，阿梁抡起锣锤。'),('1708','主印裂开以后','镜头回村口，让院门稳稳站着。')]):
  xx=39+j*253;label(xx,552,n,GOLD,11);label(xx,579,s,LIGHT,15)
  a.para(xx,604,222,sub,12,18,MIST,limit=2)
 foot('橙色标出险处，青色标出已接水的两道河。西闸的修复留在第十八章。此图只供影片调度。')
def axes():
 begin('两次落斧的次序','剪辑次序','第一斧过后才看见水。第二斧要先等水。','第一回，剪辑比他想得快。第二回，他和观众一起等同一声锣。',False)
 rows=[
 (['0407',tile('0501'),'0502','0503','0504'],[('03′15″','别挡着我'),('03′23.9″','一斧砍在外门'),('03′27″','黑水循槽而下'),('03′32″','西闸垮了'),('03′38″','家里的凳子')]),
 (['1702','1703',tile('1704'),tile('1706',3),tile('1708')],[('12′04″','误听石响，没动'),('12′12″','第二槽才来水'),('12′20″','锣只敲一记'),('12′34.45″','斧刃砍中主印'),('12′46″','村口院门还在')])]
 for j,(pics,labs) in enumerate(rows):
  y=141+244*j
  imgrow(pics,y,194,8)
  for k,(tc,act)in enumerate(labs):
   xx=39+k*202
   c=BRICK if (k==1 and not j) or (k==3 and j) else SUB
   label(xx,y+134,tc,c,11);label(xx,y+159,act,INK,13)
   if k<4:a.arrow(xx+149,y+153,xx+187,y+153,BRICK if not j else SUB,1.5,6)
  a.rect(39,y+181,1002,34,'#F0E5D3' if not j else '#E3EBE9')
  note(52,y+203,['斧声在前。水一路往下走，顺着木凳的月牙缺角，认出那是自己家。','水在前。锣声传上山，沉香走三步才举斧。整整六十四秒，不插一句解释。'][j],INK,12.2)
 a.text(39,635,'“两条河都接住了，我才敲锣。”',17,INK,'k')
 a.text(1041,635,'“听不见，我就等。”',17,BRICK,'k','r')
 foot('图下注记为镜头起点或关键声响时刻。第一斧的石缝向下走。第二斧的裂纹向上爬。',False)
def strike():
 begin('劈山的八秒','1706 动作板','从脚跟到斧刃，一镜落到底。','12′30″ 至 12′38″。右侧留出落点，上沿给足斧头的弧线。撞印以前不推、不切、不震镜。')
 imgrow([tile('1706',i)for i in range(5)],134,194,8,captions=['0.25 秒   /   握斧','2.75 秒   /   过顶','4.25 秒   /   下劈','4.50 秒   /   刃入石','7.67 秒   /   扛住回劲'])
 x=39;y=299;w=525;h=w*9/16
 a.pic(tile('1706',1),x,y,w)
 def off(u,v):return x+w*u,y+h*v
 ls=[off(u,v)for u,v in [(.32,.166),(.355,.134),(.41,.12),(.47,.147),(.53,.204),(.58,.303),(.617,.428),(.645,.54),(.66,.624)]]
 path(ls,GOLD,2.2,(3,3),True)
 for (u,v,t) in [(.32,.166,'1'),(.569,.286,'2'),(.67,.64,'3')]:no(*off(u,v),t)
 a.ln(x+.295*w,y+.885*h,x+.485*w,y+.885*h,GOLD,1.6)
 note(39,620,'28 mm    /    全身略偏背     ·     1 过顶     2 胯先转     3 刃撞印',MIST,11)
 start=606;tt=[0,2.5,3.2,4.45,4.65,5.7,8]
 for j,(t1,t2,t3) in enumerate([
 ('0 至 2.5 秒','举','后脚压住石缝。双手走在前面，重斧略迟才越肩。'),
 ('2.5 至 3.2 秒','停','斧刃在亮处停住。云还在走，留一口风声。'),
 ('3.2 至 4.45 秒','落','胯带肩，肘带柄。前手往回收，膝盖跟着下沉。'),
 ('4.45 秒','撞','斧刃碰到主印，镜头才短震。配乐让开这一击。'),
 ('4.65 秒','裂','从接触处长出第一道石纹，别让山抢在斧前裂。'),
 ('5.7 至 8 秒','收','斧刃卡住。余震沿岩面上行，下镜才看整座山。')]):
  top=308+j*52;label(start,top+8,t1,GOLD if j==3 else MIST,10.8);no(start+122,top+3,t2,GOLD if j==3 else BLUE)
  note(start+145,top+8,t3,LIGHT,11.9,'l',286)
  if j<5:a.ln(start,top+29,1041,top+29,RULE,.8)
 foot('时间轴精确到声音落点。分镜逐秒绘制 12 帧，图示取邻近一帧。接 1707 山开窄隙，再接 1708 水绕村口。')
def table():
 begin('一只手与一盘菜','收尾','他终于把那半句话问完了。','一头在山外，一头在家里的饭桌。对面始终是同一个人。')
 imgrow(['WAIT','SONMEAL','MUMEAL'],132,327,10,captions=['00′44.5″    娘，我小时候……','14′58″    这次没有人打断他','15′07.4″    抱过。'])
 a.ln(39,365,1041,365,RULE,.9)
 a.text(39,406,'“你一睡着就攥着我的袖口，不肯松。”',21,LIGHT,'k')
 label(1041,405,'1914    /    最后十秒',GOLD,12,'r')
 for i,(tx,sub)in enumerate([('0 至 3.2 秒','手终于松开自己的袖口'),('3.2 至 4.3 秒','白袖入画，指尖先碰盘沿'),('4.3 至 6.7 秒','盘子向左推一点，刚好够着'),('6.7 至 10 秒','筷子伸来，灶火留到黑场')]):
  xx=39+i*253
  a.pic(tile('1914',i),xx,428,243)
  label(xx,588,tx,GOLD,11);note(xx,611,sub,LIGHT,12)
 foot('袖口出现在 0107、1912、1913。最后一镜里，母亲先收手，沉香再伸筷子。此处没有配乐。')
def run():
 global a
 a=Press(OUT/'结构图.pdf',W,H,'镜头结构图',OUT/'结构图')
 for func in [start,door,pressure,strip,hands,wheel,waterways,axes,strike,table]:func()
 a.done()
if __name__=='__main__':run()

