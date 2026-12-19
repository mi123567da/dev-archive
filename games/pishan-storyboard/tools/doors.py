from world import *
def court(night):
 s=full('@night' if night else '@blue')
 sx=866
 if night:s+=dot(sx,138,147,'@haze',.59)+dot(sx,138,34,'fdecc9')+mote(20,'e1cba1',.83,192,454,47,653,306)
 s+=ridge(3,392,211,'@far2',1)
 s+=crag(671,393,435,273,'@far2',seed=1,tree=False)
 s+=crag(967,413,404,206,'@far3',seed=3,tree=False)+mist(317,.55,.5)
 s+=house(646,563,1.35,False)+house(966,523,1.15,night)+house(1130,551,1.37,False)+house(420,523,1.62,False)
 s+=wallstone(465,.92)+rect(257,453,1000,13,'162e3b')+rect(340,452,940,3,'88a1a5')
 s+=rect(136,619,1200,274,'@stone')
 r=Random(1)
 for i,yy in enumerate([623,646,679,727,790]):
  s+=line((346,yy,1280,yy),'121e2a',3.5,.89)+line((400,yy+4,1270,yy+4),'91a4a6',1.3,.62)
  for j in range(4):
   x=423+j*225+40*i+19*sin(i)
   s+=line((x,yy,x+i*4,yy+19+10*i),'192934',3)
 s+=scratches(442,610,693,180,61,303,'a9c8cb',.43,1)
 s+=e(828,773,501,74,'@haze',.39)
 s+=branch(1177,6,.79,-1,True,'0d1b25')
 s+=full('081932',.39 if night else .08)
 s+=g(p('M0 -10 L12 0 L2 7 L-8 3Z','da6f32'),708+15*sin(D.T),756,.9,20*sin(D.T))
 return s
def roomdim():
 return rect(0,0,1600,900,'@darkroom')+rect(300,28,1360,852,'@frame',.63)+scratches(0,0,1600,800,55,8,'876751',.2)
def roomfront(night=True):
 s=rect(1148,0,420,835,'0a0d14')+rect(1183,100,201,752,'1b191b',.68)+rect(1394,55,48,776,'@wood')+rect(1430,101,182,730,'281a1c')
 s+=rect(0,794,1600,200,'@wood')
 for x in range(-490,2201,205):
  s+=line((800+(x-800)*.76,792,x,916),'090910',4)
 s+=scratches(0,820,1600,87,50,85,'aa7a52',.2,1)
 s+=rect(1125,0,74,829,'@frame')+rect(1124,0,8,822,'9e8460',.53)+rect(1134,10,4,807,'3a2924')
 s+=rect(-20,0,489,833,'@frame')+rect(42,60,268,702,'1c1518')+rect(36,62,257,692,'@wood')
 s+=rect(10,353,311,32,'2b1e1a')+rect(275,0,45,815,'120f14')
 s+=poly((315,-45,465,24,465,805,315,877),'@plank')
 s+=line((464,23,464,808),'b1966a',5.4,.69)+line((328,24,328,856),'1e1618',5)
 s+=line((366,40,366,849),'26191a',2.5)+line((424,40,424,817),'26191a',3)
 s+=scratches(314,23,139,680,56,1,'d59966',.22)+scratches(1125,40,68,638,35,0,'cd8551',.29)
 s+=e(380,399,21,30,'221c20',1,'986743',3)+dot(382,383,9,'a5784e')+e(384,427,22,37,'none',1,'110f14',8)+e(382,426,22,37,'none',1,'875332',5)
 s+=rect(462,799,668,40,'@plank')+rect(464,798,665,8,'9e7656')+line((470,799,1126,799),'dfab74',2.7)
 s+=rect(-2,0,1615,42,'160e13')+rect(466,42,659,8,'594337')+rect(463,49,665,6,'131420',.81)
 s+=e(105,599,409,390,'@ember',.45 if night else .25)+e(1530,774,285,312,'@ember',.52)
 return s
def stove():
 s=e(1480,824,286,112,'@void')+p('M1333 936 L1357 655 Q1359 622 1438 618 L1695 606 L1684 948Z','@soil')
 s+=p('M1351 900 L1374 684 Q1470 639 1647 674 L1647 900Z','25191b')+e(1500,640,149,30,'392523')+e(1514,626,123,24,'170f16')
 s+=p('M1400 852 L1405 773 C1405 715 1550 703 1552 762 L1558 846Z','090a0d')
 for i in range(6):
  s+=g(p('M-19 1 Q-14 -17 -6 -24 L-5 -19 L-3 -52 Q21 -17 12 -5Z','db6222',.8)+dot(0,-14,49,'@halo',.64),1428+i*20,830+6*sin(i*4),.56+.18*sin(D.T*6+i*.94))
 s+=e(1476,813,168,172,'@ember',.55)+curve('M1356 667 Q1409 638 1612 644','b37849',3,.71)
 s+=curve('M1440 552 Q1439 408 1511 423 Q1585 430 1575 560','141118',11)+curve('M1440 525 Q1445 425 1496 423','bc8251',2,.82)
 s+=p('M1424 581 Q1431 539 1454 518 L1564 517 Q1602 539 1593 610 L1449 620 L1433 603 L1384 539 L1403 538Z','110f15')
 s+=e(1507,518,66,8,'4f3930')+dot(1509,505,13,'110e14')+curve('M1433 563 L1447 531 L1537 525','a36b46',3,.64)
 for i in range(3):
  tt=D.T*1.2+i*2.1;xx=1493+i*13
  s+=curve('M'+pt(xx,505)+' q'+pt(17*sin(tt),-42,10*sin(tt+1),-76)+' t'+pt(9*cos(tt),-60),'d9c5a6',3,.09+.04*sin(tt))
 return s
def lefttable():
 s=rect(-40,641,312,41,'241817')+rect(203,671,49,282,'281713')+rect(215,669,6,244,'b67541',.45)+poly((-40,590,221,590,342,624,342,656,-16,688),'38231f')+poly((-19,586,224,586,341,624,-15,655),'94613c')+line((0,656,342,625),'dc9f5d',4)
 s+=scratches(-40,590,243,34,16,5,'362521',.5,1)+e(146,610,205,45,'@ember',.76)+lotus(153,605,1.47)
 return s
def set_door(a=None,force=False):
 a=a or D.a;t=D.t;u=D.u;s=D.s
 late=a in ['approach','block','brother','decree','account','tremble','choice','openlate']
 ss=roomdim()+define('court',rect(456,44,684,767,'000000'))
 bg=court(late);front=roomfront(late);people=''
 if a in ('bar','retreat','shadow','years','ack','shame'):
  if a=='bar':
   z=s(.08,.44);release=0;move=0;leave=0;turn=0
  elif a=='retreat':
   z=1;release=s(.08,.33);move=s(.35,.79);leave=s(.25,.6);turn=s(.72,.91)
  elif a=='years':
   z=1;release=.07*s(.76,1);move=0;leave=0;turn=0
  elif a=='ack':
   z=0;release=0;move=0;leave=0;turn=0
  else:z=1;release=1;move=1;leave=1;turn=1
  cx=604-431*leave-36*(1-z);cy=791-115*leave+10*(1-z)
  if a=='ack':
   st=s(.17,.42)
   bg+=person('C',551+65*st,794,2.03,1,head=-6+8*s(.71,.96),walk=sin(pi*st),step=.5*st,stance=1.08,wind=.16,shadow=True,carry='sheathed')
  else:bg+=person('C',cx,cy,2.05-.54*leave,-1,head=5+7*leave,walk=sin(leave*pi),step=t*1.07,stance=1.1,back=True,wind=.28,shadow=True,carry='sheathed')
  fx=905+move*356+(1-z)*336;fy=806+30*move
  # Screen-right brace at x=1130, outward hand initially at x=668
  extend=z*(1-release);L=-14*z+18*move
  far=(31+84*extend,-125-81*extend+sin(15*t)*.65)
  near=(-19-84*z*(1-move)+58*move,-92-123*z*(1-move)+8*move+sin(18*t)*.56)
  if a=='shadow':
   touch=D.z(.1,2.56)-.82*D.z(3.54,5.32);near=(39+65*touch,-84-75*touch)
  if a=='ack':fx=1134-76*s(.36,.72)
  pose=person('F',fx,fy,2.07-.19*move,-1,lean=2+L*.4+turn*16,head=-7+move*27+13*turn+(13*s(.67,.84) if a=='ack' else 0),h1=near,h2=far,walk=sin(pi*move)*.73+sin(pi*z)*.65,step=t*.94,stance=1.55-.73*move,close=move>.84,shadow=True)
  people+=pose
  if a=='shame':
   people=person('F',1270-253*s(.77,1),840,1.96,-1,head=19-20*s(.68,1),lean=7,walk=.45*s(.76,1),step=t)
   bg+=person('C',565-390*s(.44,.77),797-119*s(.44,.77),1.94-.59*s(.44,.77),-1,head=9,walk=.82*sin(pi*s(.44,.77)),step=t,back=True)
 elif late:
  if a=='approach':
   z=s(.04,.89);stride=0;rise=0;away=0;letting=0
  elif a=='block':
   z=1;stride=D.z(.08,4.99);rise=D.z(1.8,3.93);away=0;letting=0
  elif a=='brother':
   z=1;stride=1;rise=1;away=s(.02,.27);letting=s(.81,.99)
  else:z=stride=rise=1;away=letting=0
  X=619-210*(1-z)+52*stride-14*away;Y=677+97*stride-49*away
  sk=1.25+1.08*stride-.42*away
  if a=='openlate':sk=1.9;X=722;Y=723
  pole=(a in ['block','approach','tremble'])
  bg+=person('Y',X,Y,sk,1,head=5*stride-9*away+3*s(.62,.95)+(9*D.z(2.1,3.36) if a=='decree' else 9 if a=='account' else 11*D.z(2.01,4.61) if a=='choice' else 0),walk=.65*(sin(pi*stride)+sin(z*pi)+sin(pi*away)),step=.86*t,stance=1.23,h1=(-43,-127),h2=(32,-135),wind=.48,back=away>.24,carry='spear' if pole else '',shadow=True)
  if not pole:
   rest=D.z(.18,1.61) if a=='decree' else 1
   bg+=spear(560-47*rest,491+33*rest,1.42,-6*rest)
   if a in ('decree','account','choice'):
    fold=D.z(1.6,2.91) if a=='decree' else (1-.84*D.z(6.55,7.89) if a=='account' else .16-.16*D.z(5.7,6.9))
    x0=X+84;wid=8+99*fold;y0=365+51*(1-fold)
    paper0=rect(-wid,-58,wid*2,119,'@paper')+rect(-wid-7,-74,14,149,'@brass',r=3)+rect(wid-7,-74,14,149,'@brass',r=3)
    if fold>.25:
     paper0+=rect(10,-39,27,26,'ae492d')
     for j in range(5):paper0+=line(((-wid+19)+j*14*fold,-36,(-wid+19)+j*14*fold,28-3*(j%4)),'6c4633',3,.72)
    paper0+=g(sleeve('Y',(-53,38),(-wid*.5,19),5),0,0,1.32)
    bg+=g(paper0,x0,y0,1,-6,D.z(.22,1.62) if a=='decree' else 1)
  if a=='openlate':
   bg+=person('W',977,720,1.59,-1,hat=False,smile=.7,h1=(71,-133),shadow=True)
  fx=1252-355*rise+212*letting;fy=840-19*rise
  if a=='block':fy+=17*sin(pi*D.z(3.88,5.72))
  br=D.z(2.6,3.86) if a=='block' else rise
  dx=.52*sin(23*t)+.16*cos(43*t)
  F=person('F',fx,fy,1.92+.15*rise,1,head=14-20*rise+4*letting,lean=-3*(1-rise)+2,back=True,stance=.65+1.07*rise-.45*letting,walk=.83*(sin(pi*rise)+sin(pi*letting)),step=t*.87,h1=(-37,-102+2*sin(t*2)),h2=(31+73*br-70*letting,-102-95*br+97*letting+dx),shadow=True)
  if a in ['brother','choice']:people+=person('M',392 if a=='brother' else 237+155*s(.01,.32),884,2.28,1,head=-3 if a=='brother' else -5+7*s(.15,.46),back=a=='brother',walk=0 if a=='brother' else sin(pi*s(.01,.32)),step=D.t*.93)
  if a!='openlate':people+=F
 else:pass
 ss+=clip(bg,'court')+front+people
 ss+=rect(1149,45,300,793,'091019',.56)+rect(1088,39,212,793,'@faderight',.57)+rect(1186,52,201,797,'@fadeleft',.37)
 ss+=poly([479,59,830,56,1492,811,682,903],'@beam',.12)+e(673,806,450,150,'@haze',.23)
 ss+=rect(0,0,1600,900,'@noir',.26)+stove()+lefttable()+mote(22,'f7cf7b',.42,411,25,145,444,505)
 if force:return ss
 if a=='years':return camera(ss,2.17,837,331,dx=-20*u)
 if a=='ack':return camera(ss,1.56,828,359)
 if a=='shadow':return camera(ss,1.18+.04*s(),916,435)
 if a=='shame':return camera(ss,1.08,850,447)
 if a=='decree' or a=='account':return camera(ss,1.44 if a=='decree' else 1.64,740,340)
 if a=='choice':return camera(ss,1.14,775,438)
 if a=='approach':return camera(ss,1.04,777,447)
 return ss
def door_hand():
 u=D.u;t=D.t
 s=full('@night')+crag(570,923,1310,980,'@far3',tree=False)+person('Y',384,1574,5,1,h1=(-43,-139),carry='spear')
 s+=rect(938,-600,908,2356,'@plank')+scratches(939,0,677,956,103,222,'d79756',.41)+rect(930,-153,18,1450,'a27753')+rect(962,0,12,1347,'432019')
 s+=single_hand(986+1.3*sin(t*22),477+2*sin(t*13),5.65,-50,1,.1+.25*D.s(.3,.62),'F',220)
 s+=rect(0,0,1600,900,'@noir',.24)
 v=D.s(.43,.83)
 return g(s,a=1)+g(camera(set_door('tremble',True),2.35,832,724),a=v)

