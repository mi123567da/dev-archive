from repair import *
def chisel(x,y,amt=1):
 return g(crack(0,0,284,-673,amt,18,'090e19',298)+crack(0,0,576,-184,amt,9,'090e19',215)+crack(0,0,79,249,amt,11,'0d151c',255),x,y)
def mountain_face(open=0):
 # The audience looks across the summit at the exposed face of granite.
 q=land('air',478,238,131,True,68)+mist(457,.93,.58)+crag(165,905,727,567,'@far3',seed=27)
 q+=p('M1268 -94 L1218 158 L1181 214 L1156 405 L1033 481 L1058 574 L923 654 L896 790 L1800 961 L1813 -61Z','@stone')
 q+=p('M1273 -90 L1227 171 L1195 203 L1162 412 L1041 483 L1068 577 L922 662 L1180 587 L1263 465 L1356 81 L1429 -79Z','6b7b87')
 q+=p('M1567 -80 L1507 334 L1362 411 L1376 513 L1153 877 L1771 954 L1713 -247Z','1b2e3b')
 q+=p('M1247 375 L1398 343 L1337 485 L1192 575Z','9ba6a1',.32)+p('M1218 577 L1699 431 L1744 665 L987 757Z','0f2638',.57)
 q+=line((1273,-45,1217,160,1181,210,1158,410,1034,479,1056,571,919,658),'efda9d',5.4,.78)
 q+=scratches(1227,5,423,709,86,198,'c8cbb9',.3)
 q+=seal(1092,593,1.19,1,.14+.07*sin(D.T*1.7))
 q+=p('M-55 780 L250 773 L528 747 L756 781 L966 710 L1245 727 L1673 696 L1709 946 L-151 959Z','@stone')
 q+=p('M-158 773 L243 768 L552 741 L758 768 L909 726 L1268 734 L1035 781 L726 820 L298 793 L-74 805Z','8e9690')
 q+=line((243,768,551,742,749,774,901,731,999,721,1369,727),'e2d198',4,.74)+crack(714,793,-371,128,1,7,'203544')
 q+=scratches(55,775,1590,159,81,4,'a0afb1',.4,1)
 q+=mist(698,.66,.25)+mote(63,'f7e0b8',.83)
 return q
def firestrand(cx,cy,spread,alpha):
 s='';phase=D.T*5
 for j in range(2):
  path='M'+pt(cx-spread,cy)
  for i in range(12):
   ang=i*pi/6
   path+=' L'+pt(cx-spread*cos(ang),cy+(45+19*j)*sin(ang)*cos(phase+ang*4+j*1.1))
  s+=curve(path,'ffb93e',10,alpha*.17)+curve(path,'fff4a8',2.3,alpha*.84)
 return s+e(cx,cy,spread*1.19,76,'@ember',alpha*.55)
def strength(t):
 # degrees from vertical. Point of contact below relies on both arms and tool sharing the same local space.
 def lerp(*pairs):return key(t,*pairs)
 hx=lerp((0,62),(.94,43),(1.79,31),(3.41,50),(3.84,54),(4.22,84),(4.45,92),(4.68,90),(5.21,92),(8,92))
 hy=lerp((0,-170),(1.23,-246),(2.61,-286),(3.8,-283),(4.06,-272),(4.45,-201),(4.63,-204),(5.26,-201),(8,-201))
 ang=lerp((0,44),(1.45,-68),(2.68,-32),(3.64,-29),(3.88,-26),(4.11,-22),(4.45,52),(4.6,50.5),(5,52),(8,52))
 lean=lerp((0,11),(.81,-4),(1.54,-13),(3.4,-7),(3.79,-6),(4.26,18),(4.45,26),(4.9,25),(5.4,26),(8,26))
 return hx,hy,ang,lean
def hands_axe(x,y,k,hx,hy,ang,lean,lit=0,step=0,walk=0,power=1,head=-3):
 sn=sin(radians(ang));cs=cos(radians(ang))
 ex=sn*26;ey=-cs*26
 fx=axe(hx,hy,1.18,ang,lit)+g(dot(hx,hy,81,'@ember',.8)+curve('M'+pt(hx-ex,hy-ey)+' q'+pt(-22,-13,-4,-24)+' l'+pt(2*ex+12,2*ey+18),'ffce77',2),a=lit)
 return person('C',x,y,k,1,lean=lean,head=head-lean*.36,h1=(hx-ex,hy-ey),h2=(hx+ex,hy+ey),stance=1.07+.84*power,wind=1.68,extra=fx,shadow=True,step=step,walk=walk)
def summit_hit():
 t=D.t;z=D.z;f=z(4.56,6.46);a=z(3.91,4.45)
 q=mountain_face()+full('60340f',.095*sin(pi*z(.54,4.37)))
 q+=chisel(1048,616,f)+crack(1048,617,284,-673,z(4.61,6.58),4,'ffe8a3',298)
 q+=g(e(1048,624,694,612,'@halo',.92)+blade_glint(1047,617,.98,4.9),a=(1-z(4.451,4.92))*z(4.39,4.45))
 if 4.1<t<4.45:
  for i in [1,2]:
   xx,yy,r,b=strength(t-i*.026)
   q+=g(pivot(axe(xx,yy,1.18,r,.14),0,-133,b),621,791,1.54,0,.24/i)
 hx,hy,r,b=strength(t);glow=.17+.7*z(3.99,4.45)-.56*z(4.56,7.4)
 q+=hands_axe(621,791,1.54,hx,hy,r,b,glow)
 q+=firestrand(844,594,143,.87*sin(pi*z(4.44,6.68)))
 q+=spray(1052,619,(t-4.438)*.85,68,696,978,'fedba3')+spray(1113,518,(t-4.65)*.7,41,382,634,'b5b3a1')
 if t>4.45:
  for i in range(17):
   b0=(t-4.51-i*.066);vx=152*sin(6.8*i)
   if not 0<b0<1.46:continue
   q+=dressedrock(1097+i*12+vx*b0,533-31*i+782*b0*b0,.034+.073*(i%4)/3,83*i+224*b0)
 q+=g(mist(675,1.48,.56)+mist(730,1.07,.72),a=z(4.48,5.39)*(1-.58*z(5.8,7.7)))
 bump=0 if t<=4.45 else exp(-2.51*(t-4.45))*22*sin(36*(t-4.45))
 return camera(q,1.024,800,454,bump*.65,bump)
def split_cloud():
 z=D.z;T=D.T;t=D.t;u=D.u;w=z(1.86,6.92)
 q=full('@air')+ridge(942,511,396,'@far1',1)+sun(803,229,108)+mist(352,1.21,.64)
 q+=crag(73,838,952,577,'@far2',seed=51)+crag(1538,912,914,704,'@far2',seed=35)
 q+=mist(579,1.26,.83)+birds(1349+90*w,308-63*w,.88,8)
 # The two edges share one fracture contour at t=0. Displacement is horizontal, falling debris independent.
 xs=[(790,46),(801,128),(783,177),(806,233),(798,303),(832,376),(807,435),(818,477),(790,519),(781,581),(794,615),(769,688),(805,835),(782,1060)]
 for d in [-1,1]:
  
  edge=[(x,y) for x,y in xs]
  shell=edge+[(800+d*727,990),(800+d*525,653),(800+d*410,599),(800+d*367,379),(800+d*299,310),(800+d*268,172),(800+d*142,95),(800+d*98,58)]
  s=poly([c for v in shell for c in v],'@far3')
  s+=poly([790,46,800+d*114,58,800+d*221,160,800+d*187,298,800+d*288,562,800+d*153,624,800+d*72,310,800+d*102,241],'626f75',.71)
  rr=Random(311+d)
  for i in range(42):
   a=rr.uniform(19,233);b0=rr.uniform(300,595)+2*(a-88)
   c0=rr.uniform(.3,.85)
   s+=line((800+d*a*c0,b0*.54,800+d*a,b0,800+d*(a+42),b0+129),'829490',rr.uniform(1,8),rr.uniform(.11,.41))
  pts=[v for j in edge for v in j]
  s+=line(pts,'13202b',5,.26*(1-w))+line(pts,'ffdb92',4,w)
  q+=g(s,d*60*w,38+8*w,1,0,1,.966)
 q+=g(crack(793,739,-1,-681,z(.24,2.25),9,'0c1c26',517),a=1-z(1.71,2.58))
 q+=g(poly((774,109,825,97,1139,924,408,930),'@beam',.81)+dot(801,311,601,'@sun',.69)+e(795,568,193,743,'@light',1),a=w)
 for i in range(39):
  f=(t-1.6-.11*i)
  if not 0<f<1.5:continue
  q+=dressedrock(800+(-1)**i*(74*w+77*f),144+(i*51)%357+537*f*f,.024+.056*(i%5)/4,i*55+391*f)
 q+=mist(573+112*w,1.47,.87)+mist(629+105*w,1.17,.66)
 q+=crag(135,994,794,504,'@rock',seed=34)+crag(1568,980,904,462,'@rock',seed=91)
 q+=p('M-48 952 L657 871 L733 789 L812 801 L876 783 L988 824 L1678 946Z','14232b')
 q+=person('C',766,801,.196,1,lean=12,h1=(90,-158),extra=axe(79,-161,1.11,70,.79),wind=2)
 return camera(q,1.012,801,446,0,6*sin(t*34)*sin(pi*z(2,5.93)))
def lower_two(v=0):
 q=land('cold',1201,211,79)+village(497,1.09,False)+p('M-114 464 L1671 406 L1807 966 L-85 955Z','@stone')
 q+=poly((292,432,454,433,683,927,-128,932),'@deep')+poly((573,434,719,426,1264,909,763,954),'3a3936')
 q+=poly((541,461,574,461,712,914,656,918),'a5aca1',.8)
 q+=torrent(298,628,1.16)+torrent(226,843,1.54)
 q+=g(torrent(676+147*v,493+260*v,.29+.61*v)+torrent(766+253*v,517+292*v,.26+v*.75),a=v)
 q+=beam(856,548,1815,457,24)+beam(784,788,1622,777,41)
 return q
def last(a):
 t=D.t;z=D.z;s=D.s;u=D.u;T=D.T
 if a=='alone':
  near=z(.15,2.43);h=z(2.24,4.73);kneel=z(4.56,5.35)
  q=mountain_face()+hands_axe(163+216*near,788,1.47,52,-168+23*kneel,104+11*kneel,4+3*kneel,.21+.55*h,near*1.8,.77*sin(pi*near),.4,-9+13*kneel)
  q+=g(firestrand(870-329*h,686-107*sin(pi*h),194,.86),a=sin(pi*h))+mist(677,.92,.31)
  return q
 if a=='wait':
  tick=z(2.62,3.3)-z(3.9,5.04);breathe=z(4.39,6.81);q=land('air',1001,277,132,True,73)+crag(1530,943,641,903,'@stone')
  q+=bust('C',569,302+32*breathe,5.16,1,head=9-18*tick+3*breathe,wind=1.93)
  q+=axe(950,726+43*breathe,3.96,107,.19)+single_hand(788,702+45*breathe,3.67,1,1,.82-.63*breathe,'C',287)
  return camera(q+mote(51),1+.066*u)
 if a=='tworivers':
  f=z(2.17,4.56);rise=z(5.01,6.64);q=lower_two(f)+gongbell(1435,493,1.46)
  q+=person('A',1112,777,1.72,1,head=14-21*rise,h1=(72,-129-88*rise),extra=mallet(97,-102-158*rise,.67,38-143*rise),stance=1+.45*rise,wind=1.16)
  return camera(q,1.042,805,458)
 if a=='gong':
  hit=z(.39,1.03);ret=z(1.05,1.47);v=z(2.15,4.86)
  shake=sin(44*t)*3.43*exp(-1.68*max(0,t-1)) if t>=1 else 0
  q=land('air',550,235,112,True,92)+gongbell(1023+434*v,407,3.51,shake)
  q+=g(mallet(0,0,2.88)+single_hand(-254,8,2.76,1,1,.85,'A',271),293+665*hit-1156*ret,441,1,-31+27*hit-9*ret)
  q+=spray(996,742,(t-1.03)*.87,61,681,366,'ffe7ab')
  return camera(q+e(1032,511,412,411,'@halo',.46*z(.93,1.01)*(1-z(1.12,3.3))),1.06+.18*v,819-87*v,437-38*v)
 if a=='lift':
  walk=(z(.44,1.21)+z(1.41,2.18)+z(2.67,3.42))/3;coil=z(3.72,5.86);travel=abs(sin(pi*walk*3))
  q=mountain_face()+hands_axe(379+242*walk,791,1.54,54+8*coil,-148-22*coil,112-68*coil,5+6*coil,.35,1.5*walk,.85*travel,.25+.75*coil,1)
  return camera(q,1.024+.04*(1-coil),749+51*walk,454)
 if a=='strike':return summit_hit()
 if a=='mountainopens':return split_cloud()
 if a=='safe':return divide()
 if a=='walkout':
  start=z(.48,2.11);come=z(2.76,6.55);q=full('@hall')+e(1190,286,564,737,'@sun',.94)
  q+=p('M-56 -12 L828 -62 L743 216 L793 262 L628 399 L592 793 L-128 917Z','@rock')
  q+=p('M1171 -10 L1211 121 L1107 245 L1181 423 L1056 795 L1663 938 L1691 -30Z','@stone')
  q+=poly((857,-77,1152,-35,1049,801,187,847),'@beam',.95)+stream(704,252,.21,'@deep')
  q+=torrent(333-711*start,726,1.07)+floor_rock(809,'@soil','d9c493')+beam(581,767,1031,741,21)
  q+=person('M',793+163*come,738+77*come,1.62+.57*come,1,head=9-16*come,h1=(71,-150),h2=(65,-141),extra=lotus(76,-160,1.07),wind=1.43,walk=.84*sin(pi*come),step=come*1.69,shadow=True)
  q+=e(1076,280,713,607,'@sun',.37*come)+mote(99,'ffe8bf',.84)+mist(624,.77,.27)
  return camera(q,1.09-.07*come,849,447)
 return journey(a)


def villagebank(v=0,light='eve',sunx=1177):
 q=land(light,sunx,253,103,True,74)+village(638,.9)+stream(578,535,.39,'@deep',glow=1178)+floor_rock(778)
 q+=beam(657,324,642,709,28)+beam(1079,364,1101,694,28)
 for i in range(5):
  k=clamp(v*5.2-i)
  q+=g(beam(676,635-i*48,1083,636-i*48,27),a=k)
 q+=beam(607,361,1137,359,23)
 for i in range(4):
  q+=dressedrock(239+172*i,757,.81,i*1.5-6)
 return q
def chopsticks(x,y,k=1,angle=0,d=1):
 return g(line((-138,-17,76,6),'58301d',7)+line((-135,-16,73,6),'d19861',2.3)+line((-129,-38,72,-4),'462820',7)+line((-129,-37,73,-4),'be8556',2.3),x,y,k*d,angle,sy=k)
def cap(x,y,k=1,rot=0):
 return g(p('M-119 4 L-4 -51 L114 4 L14 12 L-28 13Z','@brass')+line((-115,2,-4,-50,117,3,-114,3),'ecb760',3,.87)+''.join(line((-3,-43,i,1),'efc278',1.4,.66) for i in range(-86,93,17)),x,y,k,rot)
def pot(x,y,k=1):
 q=e(0,55,107,23,'291b19')+p('M-105 -15 Q-98 75 0 70 Q97 66 103 -11Z','473027')+e(0,-11,107,37,'986548')+e(0,-18,105,36,'3a2422')
 q+=p('M-99 -19 Q3 -88 102 -18 Q18 4 -99 -19Z','805241')+rect(-29,-65,61,19,'261f20',r=6)
 return g(q+heat(0,-49,1.36),x,y,k)
def journey(a):
 t=D.t;z=D.z;s=D.s;T=D.T;u=D.u
 if a=='notyet':
  nod=z(3.67,5.49);go=z(5.08,7.8);pick=z(1.58,2.52)
  q=land('eve',849,312,128,True)+village(663,.99)+stream(661,341,.21,glow=873)+floor_rock(800)
  q+=person('M',496-289*go,786,1.72,1 if go<.15 else -1,head=5+14*sin(pi*nod),h1=(61,-144),walk=sin(pi*go),step=t*.89,shadow=True,extra=lotus(71,-152,.81))
  q+=person('C',1094+267*go,804,1.83,-1 if go<.15 else 1,head=9-14*pick,lean=17*sin(pi*pick),h1=(57,-101-66*pick),h2=(21,-111),walk=sin(pi*go),step=t*.91,shadow=True)
  q+=g(beam(-265,0,223,0,43),1114+255*go,741-243*pick,1,5-17*pick+28*go)
  return camera(q+branch(-11,-38,.74,1)+mote(59),1.036,822,455)
 if a=='tools':
  offer=z(1.62,3.37);hand=z(3,3.86);kneel=z(3.33,4.95);hit=z(5.25,5.82)-.41*z(5.92,6.56)
  q=villagebank(.21)+person('V',242,871,2.42,1,head=6,h1=(62+52*offer-79*hand,-157),h2=(49,-141))
  q+=person('C',1003-126*offer,859+95*kneel,2.34,-1,lean=5+16*kneel,head=-5+15*kneel,h1=(46+72*hand-48*kneel,-142+23*kneel-51*(kneel-hit)),h2=(92,-141))
  q+=dressedrock(666,824-19*hit,1.48,14-14*z(5.8,6.11))+mallet(339+128*offer+46*hand+65*kneel,467+31*offer+72*kneel+97*hit,1.49,186-31*kneel+26*hit)
  q+=spray(674,715,(t-5.81)*1.31,29,267,238,'d9be82')
  return camera(q,1.12,749,399+104*kneel)
 if a=='days':
  d2=z(2.29,2.8);d3=z(5.2,5.7);add=z(6.4,7.03);f=sin(pi*z(.56,1.81))+sin(pi*z(3.54,4.75))+sin(pi*z(6.2,7.38))
  day1=villagebank(.13,'cold',431+u*777);day2=villagebank(.36,'air',696+u*473);day3=villagebank(.93,'eve',1217+u*111)
  q=day1+g(day2,a=d2)+g(day3,a=d3)
  q+=person('B',1169,757,1.6,-1,head=2,lean=17*(1-d2),h1=(82,-135),shadow=True)
  q+=person('C',591,788,1.77,1,lean=13+21*f,head=9,h1=(74,-109+23*f),h2=(86,-122),shadow=True)
  q+=g(beam(-177,0,193,0,35),740,561+52*f,1,7+21*f,a=1-d2)
  q+=g(mallet(758,485+178*f,1.38,13-34*(1-f)),a=d2*(1-d3))
  q+=dressedrock(816,729,.82)+dressedrock(954,737,.65,-6)+g(dressedrock(740+37*add,572+89*add,.82,-17+17*add),a=d3)
  q+=g(branch(1631,-33,1.02,-1),rot=1.1*cos(T*2))+mote(39)
  return q
 if a=='dropgate':
  drop=z(1.09,3.31);go=z(5.2,7.24)
  q=land('eve',1157,268,92,True,86)+village(572,.81)+stream(566,484,.18,glow=934)+floor_rock(792)
  q+=beam(545,92,579,731,31)+beam(1110,59,1110,786,28)+beam(474,145,1196,126,26)
  q+=g(grate(578,736,489,493,1.41,True)+line((617,352,636,-281),'d7ac67',11)+line((1034,326,1041,-314),'d7ac67',11),0,-387+388*drop)
  q+=person('A',1292,753,1.71,-1,head=6+13*sin(pi*z(0,1.25)),h1=(82,-207+97*drop),shadow=True)
  q+=person('C',368-443*go,781,1.78,1 if go<.11 else -1,head=16-15*z(4.51,6.5),h1=(79,-200+91*drop),walk=sin(pi*go),step=t*.94,shadow=True)
  q+=line((503,409+178*drop+311*go,628,142),'9c7647',8)+line((1132,151,1153,418+168*drop),'c6a060',8)
  q+=torrent(838,819,.96)+mist(477,.68,.27)+mote(48)
  return camera(q,1+.059*(1-s()))
 return supper(a)
def meal_table(dinner=False):
 q=room()+g(rect(-11,-16,106,54,'@wood')+dot(35,4,73,'@ember')+lotus(42,-21,1.57),1358,452)
 for x in (139,498,1205,1544):
  q+=rect(x,438,27,451,'@plank')+rect(x-91,428,209,36,'@wood')
 if not dinner:q+=axe(1307,603,1.37,165)
 return q+e(660,477,788,687,'@ember',.31)+mote(21,'fce5bd',.37)
def dinner_table(d=0,f=0,r=0):
 q=table(586)
 for x in (403,1076):
  q+=plate(x,718,1.07)+heat(x,712,.73)
 q+=pot(865,635,.79)+plate(287,804,1.06,True)+plate(1341,801,1.07,True)
 q+=plate(569,626-112*f,.89,True)
 if d:q+=plate(1112,631,.86,True)+plate(816,813,1.03,True)
 q+=lotus(127,609,1.7)
 return q
def homeward(a):
 t=D.t;z=D.z;u=D.u;T=D.T
 if a=='late':
  step=z(.28,2.69);q=land('night',775,193,72)+village(648,1.22)+wallstone(581,1.19)+floor_rock(783)
  q+=bust('Y',1314,309,4.15,-1,head=8-12*z(.4,2.61),h1=(61,-132))+spear(1534,571,2.41,4)
  q+=person('W',11+432*step,784,1.84,head=-7+8*z(4.2,5.51),hat=False,h1=(66,-124),h2=(41,-131),walk=sin(step*pi),step=step*1.78,smile=1,shadow=True,extra=cap(65,-124,.71,-21))
  q+=p('M-57 -40 Q154 483 22 927 L232 941 Q326 610 202 249 L238 -51Z','0b1621')+g(branch(53,-11,1.09),rot=5*exp(-1.8*t)*cos(8*t))
  return camera(q+mote(33),1+.03*u)
 if a=='bowls':
  invite=z(.09,2.26);v=z(2.84,3.73);put=z(4.32,4.93);p2=z(5.17,5.79)
  q=set_door('openlate',True)+person('C',243+183*invite,827,1.84,1,back=True,h1=(77,-148-45*invite),h2=(75,-185+20*sin(t*6)),walk=sin(pi*invite),step=1.4*invite)
  b=meal_table(True)+dinner_table()
  b+=plate(1127,386+236*put,1.02,True)+plate(814,490+307*p2,1.17,True)
  b+=single_hand(996-1152*z(4.99,6.06),365+254*put,2.47,24,1,.48,'C',441)+single_hand(693-885*z(5.84,6.8),468+294*p2,2.11,27,1,.48,'C',415)
  return q+g(camera(b,1.19,822,521),a=v)
 if a=='five':
  down=z(3.25,4.3);put=z(1.72,2.45)
  q=meal_table(True)
  q+=bust('W',348,338,2.19,1,hat=False,head=6,smile=.87,h1=(69,-157),extra=chopsticks(117,-146,.39,-13))
  q+=bust('Y',1235,286,2.33,-1,head=6,h1=(59,-145))
  q+=bust('F',814,205+118*down,2.33,1,head=11-6*down,h1=(82,-149))
  q+=cap(153,524,.94,-29)
  q+=bust('C',136,393,2.31,1,head=7-9*z(5.08,6.39),h1=(74,-155))
  q+=bust('M',1453,399,2.5,-1,head=-4,h1=(72,-146))
  q+=dinner_table(1)+plate(610+133*put,432+241*put,.95)+heat(749,669,.83)
  return camera(q,1.003+.032*z(3.1,6.81),804,481)
 raise KeyError(a)
def supper(a):
 t=D.t;z=D.z;u=D.u;s=D.s;T=D.T
 if a=='meal':
  sit=1-z(3.76,5.3);go=z(4.91,6.71);listen=z(2.65,3.29)
  q=meal_table(False)+stool(370,814,2.05,0,True)
  q+=bust('M',1161,343,2.78,-1,head=11-16*listen,h1=(51,-169))
  q+=bust('C',417,352,2.76,head=11-19*listen,h1=(68,-178),extra=chopsticks(105,-173,.56,-9))
  q+=bust('F',829+783*go,191+118*sit,2.34,head=14-12*listen,h1=(76,-142))
  q+=dinner_table(0,1-z(.24,.87))
  return camera(q,1.02+.046*u,801,446)
 if a=='choice':return set_door('choice')
 if a in ['late','bowls','five']:return homeward(a)
 if a=='finishq':
  q=meal_table(True)+bust('C',537,318,4.81,1,head=16-8*z(4.87,7.79),h1=(28,-147),h2=(45,-146))+table(789)
  q+=plate(647,837,1.67,True)+chopsticks(871,801,1.32,16)+lotus(1245,739,3.71)
  pinch=z(1.47,2.43)
  q+=single_hand(677,747,2.64,14,1,.44,'C',184)
  q+=single_hand(378+91*pinch,736,2.33,-9,1,.14+.81*pinch,'C',218)
  q+=g(line((593,684,566+4*pinch,704,570-7*pinch,741),'1f3546',4,.74)+line((602,679,576+4*pinch,705,578-9*pinch,739),'a9a280',3,.71),a=pinch)
  return camera(q+heat(687,807,1.59),1+.052*u,804,449)
 if a=='answerhome':
  pause=z(.67,1.43);low=z(2.03,3.33);v=z(4.34,6.84);setdown=z(7.02,7.57)
  q=meal_table(True)+bust('M',1086,332,4.49,-1,head=2+16*low-24*v,smile=.89*v,h1=(84,-195+49*setdown))
  q+=table(787)+chopsticks(638,567+166*setdown,1.27,-19+17*setdown,-1)+plate(855,784,1.54,True)+heat(854,765,1.45)
  q+=lotus(217,722,2.77)+e(759,469,511,656,'@ember',.17)
  return camera(q,1+.052*s())
 if a=='push':
  f=z(3.09,4.24);move=z(4.25,5.66);ret=z(5.81,7.66);taste=z(6.43,7.19);rel=z(.6,2.32)
  q=room(True)+bust('C',179,-148,4.06,head=18+11*rel,h1=(32,-113))+bust('M',1444,-144,4.11,-1,head=6,h1=(44,-110))
  q+=table(396)+e(753,519,833,383,'@ember',.71)+lotus(778,442,2.07)+plate(258,628,2.23,True)+plate(1475,496,1.39,True)
  q+=plate(964-238*move,659,2.05)+heat(946-238*move,585,1.94)
  q+=single_hand(1639-310*f-238*move+734*ret,624,2.53,7,-1,.08,'M',339)
  q+=single_hand(116-338*rel,731,2.38,8,1,.94-.88*rel,'C',232)
  q+=g(chopsticks(0,0,2.43,27)+single_hand(-209,-102,1.77,18,1,.75,'C',272),-336+812*taste,474+61*taste)
  return camera(q,1.11,791,525)
 raise KeyError(a)


def divide():
 t=D.t;z=D.z
 # The upstream fork is behind the near headland. A ribbon of white water
 # passes the two banks of the lit island. Its roof line never moves.
 q=land('air',1120,136,87,True,-95)+crag(109,503,688,577,'@far3',seed=13)+mist(304,.74,.78)
 q+=p('M-47 330 L365 387 L584 361 L1086 338 L1396 381 L1659 347 L1644 964 L-48 948Z','@stone')
 q+=p('M-36 542 L366 456 Q615 372 969 356 L1628 419 L1712 669 L815 758 L6 900Z','677471')
 q+=p('M-59 762 Q422 587 858 561 L1659 590 L1675 966 L-24 943Z','@rock')
 def river(points,tf,seed):
  r=Random(seed)
  def sample(u,depth):
   j=clamp(u)*(len(points)-1);i=min(int(j),len(points)-2)
   a,b=points[i:i+2];x,y,h=[mix(m,n,j-i) for m,n in zip(a,b)]
   return (x,y+depth*h)
  def two(left,right,dist):
   return [v for j in range(left,right,1 if left<right else -1) for v in sample(min(j/40,tf),dist)]
  s=poly([v for x,y,h in points for v in (x,y-h-9)]+[v for x,y,h in reversed(points) for v in (x,y+h+9)],'132633')
  s+=poly(two(0,41,-1)+two(40,-1,1),'@deep')
  s+=line(two(0,41,-.95),'8fb3ad',3,.76)+line(two(0,41,.9),'83b2b5',2,.74)
  for i in range(96):
   u=(r.random()+t*r.uniform(.18,.42))%1
   h=r.uniform(-.93,.95)
   if u>tf-.01:continue
   l=min(.045,r.uniform(.009,.066),u)
   x,y=sample(u-l,h);x1,y1=sample(u,h)
   b=2.1+2.4*sin(D.T*4+i)
   s+=curve('M'+pt(x,y)+' Q'+pt((x+x1)*.5,(y+y1)*.5-b,x1,y1),'e1efe0',r.uniform(1,4.6),.44+.18*cos(t*4+i))
  if .006<tf<.995:
   for i in range(97):
    v=r.uniform(-.95,.95);hump=.029*(1-v*v)+.006*sin(v*6+t*4);x,y=sample(tf+hump-.074*r.random()**1.8,v);y+=r.uniform(-9,2)
    s+=e(x,y,r.uniform(3,22),r.uniform(2,9),'d4e8d9',.55+.23*sin(i+6*t))
    s+=dot(x+9,y-abs(19*sin(i+6.5*t)),r.uniform(1,5),'e8f4d6',.69)
  return s
 q+=river([(-120,490,69),(178,459,63),(423,486,62),(627,428,40),(796,405,41),(1022,413,49),(1366,425,37),(1693,391,52)],z(-.9,4.78),501)
 q+=p('M549 533 Q724 417 1006 468 L1484 495 L1663 434 L1694 576 L1577 632 L1185 675 L996 628 L621 608Z','3f5051')
 q+=p('M535 534 L724 481 L895 461 L1202 492 L1406 482 L1660 446 L1646 533 L1402 598 L917 610 L672 574Z','a29675')
 for i,x in enumerate([764,856,987,1190,1315,1461,1562]):
  q+=house(x,494+(i%3)*27,.56+.11*(i%2),True)
 q+=house(1112,556,1.01,True)+house(1397,581,1.09,True)+house(898,566,.89,True)
 q+=line((714,566,1054,614,1194,621,1485,592,1679,528),'f6c97d',5,.87)
 q+=g(pine(1498,589,.49),a=.88)+g(pine(1283,565,.42,-1),a=.95)
 q+=p('M-102 360 L231 327 L387 381 L464 486 L347 557 L22 552 L-82 589Z','@rock')+line((208,340,394,385,458,490),'7d8a83',7)
 q+=dressedrock(226,171+138*z(.05,2.48),1.24,11-11*z(1.92,2.59))
 q+=person('Y',348,470,.83,-1,lean=8+5*z(.19,2.16),h1=(86,-209+23*z(.35,2.36)),h2=(79,-207+26*z(.4,2.54)),wind=1.41)
 q+=spray(262,343,(t-2.49)*1.01,19,163,126,'dbbb84')
 q+=beam(449,419,465,578,15)+beam(548,442,585,624,12)+beam(435,441,525,493,12)
 q+=river([(-189,479,57),(158,479,63),(390,489,62),(512,564,63),(617,628,75),(889,710,76),(1192,749,88),(1502,747,103),(1753,685,98)],z(-.96,5.89),603)
 q+=p('M-53 611 Q246 516 358 582 L424 679 L595 791 L895 914 L-15 947Z','@rock')
 q+=house(79,766,1.84,True)+pine(340,744,.75,-1)+pine(526,864,.69,1)
 q+=p('M797 945 Q1097 849 1395 867 L1724 824 L1698 927Z','142733')+branch(1628,-78,1.16,-1)
 q+=g(birds(841+48*t,224-11*t,.59,5),a=z(1.95,3.3))
 return camera(q+mist(413,.65,.11)+mote(38,'fee5ae',.72),1.045,802,446)

