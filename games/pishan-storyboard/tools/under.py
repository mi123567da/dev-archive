from opening import *
def yardwall(x,y,k=1,open=0,light=1):
 s=rect(-250,-656,495,700,'@plank')+rect(-199,-636,375,637,'0d141c')
 s+=rect(-185,-551,350,550,'@warm',light*.64)+e(-75,-252,180,398,'@ember',light*.57)
 s+=rect(-186-75*open,-557,178,561,'@plank')+rect(-9+266*open,-557,184,561,'@plank')
 for i in range(2):
  q=scratches(-181,-530,163,503,56,4,'cfa16a',.24)
  for j in range(4):q+=rect(-185+45*j,-563,3,563,'150f16',.4)
  q+=rect(-186,-408,176,34,'331e1c')+rect(-186,-94,176,36,'331e1c')+ring(-45,-247,19,'d19963',5)+dot(-45,-264,5,'c68f50')
  s+=g(q,-75*open if not i else -16+266*open,0,1 if not i else -1,sy=1)
 for i in [-215,180]:s+=rect(i,-593,33,603,'@wood')+rect(i+1,-599,3,600,'98735d')
 s+=rect(-282,-626,588,63,'@wood')+rect(-300,-626,625,7,'94714a')
 s+=rect(-298,0,621,52,'@stone')+rect(-298,0,621,5,'98a9a6')
 return g(s,x,y,k)
def byriver(rise=0):
 return land('rain',r=0)+village(455+rise,.92,True)+house(1373,601+rise,2.4,False)+house(141,656+rise,2.8,False)+stream(483+rise,550,1,'@deep')
def roil(y=655,scale=1,fast=1):
 return stream(y,1035-y,fast,'@deep')+''.join(torrent(xx+73*sin(D.T*2+i),y+37*sin(i*5+D.T*3),scale*(.77+.25*sin(i)),i*2) for i,xx in enumerate([140,672,1360]))
def halfpin(x,y,k=1,rot=0):
 return g(p('M-7 -5 L-3 -116 L5 -151 L9 -116 L10 4Z','@silver')+rect(-19,-7,35,15,'45332d')+curve('M-12 34 A33 33 0 1 1 33 82','0d1e25',17)+curve('M-12 33 A33 33 0 1 1 33 82','bd9362',10)+rect(-9,6,15,27,'@brass')+line((-2,-8,-2,-109),'c0cabe',2),x,y,k,rot)
def grate(x,y,w,h=590,k=1,wood=False):
 c='@plank' if wood else '@rock'
 s=''
 for i in range(int(w/(49*k))+1):
  xx=i*49*k
  s+=rect(xx,-h,20*k,h,c)+rect(xx+1,-h,3*k,h,'848986',.72)
 for y0 in [-h+38,-178*k,-46*k]:
  s+=rect(-10,y0,w+26,41*k,c)+line((-10,y0,w+16,y0),'acb5a5',2*k,.55)
  for j in range(1,5):s+=dot(j*w/5,y0+16*k,5*k,'8c6e4f')
 return g(s,x,y)
def tunnelwall(x=0,y=0,k=1):
 s=rect(-428,-177,946,1235,'@stone')+scratches(-368,-118,764,934,126,2,'859999',.27)
 s+=crack(-60,-40,307,719,1,9,'182e3e')+crack(-85,545,503,68,1,4,'162833')
 s+=poly((383,-50,437,215,393,436,451,687,427,932,559,1047,556,-100),'102029')+line((399,-50,456,209,422,443,465,683,448,906),'809494',9,.55)
 return g(s,x,y,k)
def cord(x,y,k=1,ang=0):
 s=curve('M-17 -4 C-88 -66 -67 21 -6 4 C76 -53 62 32 8 0 M0 0 Q33 39 31 107 M1 4 Q-31 36 -12 79','81291e',8)
 s+=curve('M-14 -5 C-88 -66 -67 21 -6 4 C76 -53 62 32 8 0 M0 0 Q33 39 31 107 M1 4 Q-31 36 -12 79','de522b',3.5)+dot(0,0,8,'d24327')
 return g(s,x,y,k,ang)
def below(a):
 t=D.t;T=D.T;u=D.u;s=D.s;z=D.z
 if a=='breakwater':
  v=z(1.8,3.1);b=z(2.2,4.5);q=byriver(167)+rect(-80,194,711,444,'@rock')+wallstone(449,2)
  q+=house(1311,623,2.36,False)+person('V',1260,292,.55,-1,lean=12,h1=(97,-157),h2=(85,-131))
  q+=house(829,501,1.09,False)+stream(671,465,.4)
  q+=rect(137,168,538,332,'152736')+grate(151,556,477,382,1.05,True)
  q+=beam(125,164,127,591,32)+beam(77,183,805,185,24)+beam(694,154,694+147*v,589,36)
  q+=pivot(grate(341+166*v,584+156*v,318,374,1.22,True),676+100*v,535,41*v)+crack(671,236,54,296,z(.9,2.1))+spray(660,443,(t-1.8)*.88)
  q+=g(torrent(380+b*226,524+65*b,1.02+.83*b)+torrent(745+b*460,721-49*b,1.36),a=v)
  q+=g(stream(669,309,1,'@deep')+torrent(628+u*411,761,1.88),a=b)
  q+=curve('M1208 196 Q'+pt(795,53+465*z(4.8,5.55),1123-695*z(4.7,5.9),204+636*z(4.92,5.96)),'c69260',6)
  q+=g(beam(-104,0,182,0,19),439+817*b,630+141*b,1,67*b+6*sin(T*3),a=b)
  return camera(q+rain(153,.77),1.05,800,454,dx=6*sin(39*t)*v*(1-b))
 if a=='floating':
  xx=key(t,(0,-229),(2.8,767),(3.1,703),(4,755),(5,828),(7,1888));yy=546+34*sin(4.1*t)+109*z(4.61,6.8)
  turns=key(t,(0,-25),(1.8,177),(2.8,205),(3.39,401),(4.6,373),(5.5,356),(7,387))
  q=byriver()+g(yardwall(1308,815,1.31,.24),98,0,rot=7)+stream(484,505,.78,'@deep')
  q+=curve('M-86 262 Q639 801 1700 332','140e16',17)+curve('M-86 260 Q639 801 1700 332','a37546',7)
  q+=stool(xx,yy,3.47,turns)+spray(929,535,(t-2.81)*.98,40,314,285,'e8eac6')
  q+=torrent(452,713,1.53)+torrent(1354,829,1.33)+stream(791,250,.89)
  return camera(q+rain(114,.7),1.06,765+64*s(0,.53),444)
 if a=='rescue':
  v=z(.35,2.15);lift=z(2.63,5.88);take=z(5.6,7.55);x=594+369*lift;y=880-88*v+14*cos(lift*5*pi)
  q=byriver()+beam(220,395,146,792,39)+beam(126,401-201*v,1185,162,42)+beam(1277,418,1668,374,75)
  q+=person('X',x,y,2.05,1,lean=12-10*v,stance=1.76,h1=(75,-114-82*lift),h2=(40,-203-43*v+75*lift),walk=.86*sin(pi*lift),step=lift*1.8)
  kx=x+135+74*lift+307*take;ky=y-86-147*lift-189*take
  q+=person('K',kx,ky,1.03,1,lean=9,h1=(85,-193),h2=(75,-188),head=-12)
  q+=g(sleeve('X',(-22,-195),(86+14*lift,-131-59*lift),18),x,y,2.05)
  q+=single_hand(1537-304*lift+251*take,258+107*lift-85*take,2.14,-20,-1,take,'V',230)+single_hand(1587-311*lift+237*take,317+156*lift-145*take,2.16,-17,-1,take,'A',223)
  q+=roil(712,.99)+line((61,956,1702,622),'3a2521',17)+line((65,951,1702,617),'b38960',6)+rain(187,.86)
  return camera(q,1.08,731+116*lift,443)
 if a=='nail':
  v=z(.23,1);clean=z(1.42,2.89);look=z(3.1,4.8)
  q=byriver()+bust('A',363,290+107*(1-look),3.79,head=19-25*look,lean=4)
  x=848;y=867-325*v
  q+=single_hand(x-38,y+44,2.55,-11,1,.41,'A',218)+halfpin(x,y,1.45,17)
  q+=g(single_hand(697+248*clean,y-65-73*clean,1.87,-22,1,.31,'A',223),a=z(.75,1.46)*(1-z(2.68,3.45)))
  q+=single_hand(1346-96*look,356+74*look,2.33,12,-1,.9-.45*look,'X')+rain(117,.6)
  return camera(q,1.09-.06*look,833-52*look,497-47*look)
 if a=='take':
  v=z(2.9,6);point=z(.67,2.4)
  q=byriver()+person('A',556-727*v,763,1.72,-1,head=11,walk=.81*sin(pi*v),step=2.25*v)
  q+=person('V',726-723*v,758,1.77,-1,lean=6,h1=(103,-197),walk=.9*sin(pi*v),step=2.25*v)
  q+=person('X',1235,921,2.58,-1,head=7-8*point,h1=(57+69*point,-124-83*point),h2=(63,-133))
  q+=roil(740,.82)+g(beam(-374,0,489,0,69)+beam(-255,-76,641,-76,45),-854+3249*z(3.88,7.5),691,1,11*sin(4*t))+rain(122,.71)
  return q
 if a=='ashamed':
  arrive=z(.3,2.72);v=z(4.92,7.7)
  q=byriver()+g(grate(726,559,188,313,1,True),60,10,1,10)+beam(612,485,935,288,14)
  q+=bust('F',341,307,4.05,1,head=8-15*arrive,h1=(64,-174))+bust('C',1499-321*arrive,295,4.08,-1,head=-4+22*z(4,6.3))
  q+=beam(578,588,645,978,42)+curve('M-18 744 L573 615 Q705 661 538 679 T650 687 L982 910','b38650',18)
  q+=g(beam(-175,0,296,0,52),-309+2264*v,766+21*cos(T*3),1,4)+rain(107,.57)
  return q
 return down(a)


def miners(x=184,y=679,k=1,light=1,move=0):
 q=''
 for i in range(11):
  xx=(i%6)*86+34*(i//6);yy=-67*(i//6)-move*91
  q+=person('V' if i%3 else 'B',xx,yy,.59-.12*(i//6),1,lean=8+3*sin(i*9+D.T),head=-16,h1=(64,-188),walk=move,step=D.t+i)
  q+=g(lantern(xx+31,yy-132-66*(i//6)+7*sin(i*12+D.T),.67),a=light)
 q+=person('A',544,-88*move,.88,1,lean=6,head=-7,h1=(61,-184-91*light))
 q+=g(lantern(603,-144-86*move-108*light),a=light)
 return g(q,x,y,k)
def pinhole(x,y,k=1):
 return g(rect(-58,-61,113,130,'@metal',r=7)+dot(0,5,38,'151a20')+ring(0,5,38,'c89964',3)+dot(-31,-38,8,'0b1216')+dot(31,44,8,'0b1216'),x,y,k)
def forechain(x,w=1,sg=1):
 return chain(x,-55,x+sg*226,969,w,83*D.s(),c='0c1820')
def lever(x,y,k,ang,red=0):
 return g(dot(0,0,66,'1a1f25')+ring(0,0,56,'b67d4f',9)+g(rect(-13,-223,26,261,'@metal',r=5)+rect(-17,-224,34,83,'b28d53',r=6)+dot(0,-223,21,'@brass')+ring(0,0,39,'e7ad70',5)+dot(0,0,23,'@brass'),rot=ang)+dot(0,0,158,'@halo',red),x,y,k)
def down(a):
 t=D.t;T=D.T;u=D.u;s=D.s;z=D.z
 if a=='descend':
  q=full('@rock')+dot(686,308,376,'@deep')+dot(686,308,286,'@blue')+ring(686,308,306,'44647a',22)+dot(687,308,214,'80a1ae')
  for i in range(13):q+=g(line((309,0,367,6,704,58),'132633',9)+line((371,16,540,46),'5f756f',2,.7),686,308,1,360*i/13)
  q+=e(702,353,681,592,'@haze',.42)+poly([539,199,782,141,1564,972,20,972],'@beam',.39)
  f=z(1.42,2.33);v=z(.1,6.8);lift=z(2.28,3.28)
  q+=person('W',783,288,.47,-1,h1=(81,-192),lean=28,head=31)+g(beam(-283,0,279,0,13),680,204,1,52*(1-lift))
  q+=line((612,187,515-40*f,510+267*v,430,932),'2d211f',14)+line((611,186,510-39*f,508+266*v,425,953),'dabc76',4)
  q+=person('C',653-33*v,662+205*v+26*f,1.2+.87*v,-1,h1=(64,-225),h2=(31,-162),lean=8,head=9+9*f,walk=.9,step=2.65*v,extra=jian(-36,-173,.85,-45,True)+lotus(36,-147,.84))
  q+=p('M1163 -88 L1083 121 L1197 394 L1099 608 L976 811 L1015 977 L1698 1006 L1732 -99Z','@rock')
  return q+forechain(40,1.35)+mote(54)
 if a=='answer':
  close=z(2.3,2.6)-z(4,4.47);tap=sum(sin(pi*z(at-.23,at+.2)) for at in [2.7,3.3,3.9])
  q=cavern(False)+tunnelwall(0,0,1.22)
  q+=bust('C',698+245*close,369,4.13,-1,lean=6,head=11-17*close,close=close<.3,h1=(75,-169),wind=z(5.05,5.7))
  q+=g(jian(0,0,1.55,-66-23*tap,True),781-39*tap,638)+single_hand(838-50*tap,634,1.73,17,-1,.85,'C',119)+lotus(1046,741,2.46,1,-21*z(5.12,6.15))
  for i in [.4,1,1.6,2.7,3.3,3.9]:
   f=z(i,i+.5);q+=ring(506,509,19+65*f,'e0d4aa',3,3*f*(1-f))
  return camera(q+rect(-40,-30,390,999,'@fadeleft'),1.06,779,439)
 if a=='mark':
  lit=z(.14,2.2);mark=z(1.62,3.87);reach=z(3.75,5.94);x=524+500*lit
  q=full('@stone')+scratches(0,0,1650,940,204,33,'9aaba4',.36)+crack(159,0,459,845,1,15,'162432')+seal(867,263,1.91,.83)
  q+=rect(0,-60,417,1002,'@rock')+line((412,-66,402,373,483,543,396,1055),'0a151e',63)+line((383,0,375,391,459,537,363,973),'6e8988',8)
  q+=arrow(805,547,2.38,1,-7)+e(x,425,553,594,'@ember',.55)+full('050d16',.32-.15*lit)
  q+=g(lotus(0,0,4.7,1,18+23*lit),280+742*lit,855)
  q+=single_hand(1705-1061*reach,533+30*reach,2.74,-2,-1,.1,'C',476)+mote(39)
  return camera(q,1.05+.16*mark,830-131*reach,450+58*mark)
 if a=='prison':
  l=z(1.43,3.23);step=z(5.23,7.68)
  q=cavern(False,True)+wheel(1014,344,1.33,-7)+chain(1180,-100,1170,685)+chain(811,-60,823,639)
  q+=floor_rock(635)+miners(159,655,.9,l,step)+grate(72,690,715,634,1.49)
  q+=stream(658-51*step,406,.21,'@deep',glow=388)
  q+=person('C',1441,1103,2.67,-1,back=True,lean=7,head=15,wind=.36)+forechain(20,2.36)+forechain(1573,2.32,-1)
  return camera(q+mote(39),1+.12*u,800-58*u,455)
 if a in ('falsehome','grievance','glance'):
  b=a=='glance';u1=z(.18,.91);up=z(2.56,4.78);q=cavern(True,False,.13)
  q+=person('V',277+46*up,967-147*up,2.1,1,lean=24-24*up,head=5)+lantern(262,652-79*up,1.57)
  q+=bust('A',761,339,3.89,1,lean=4,head=9-19*up+6*z(5,6.4),h1=((59,-177-47*up) if b else (79,-163+21*up)),h2=(-25,-140))
  for i in [434,1120]:
   q+=rect(i,-70,69,1096,'@rock')+line((i+3,-20,i+4,937),'b9cec2',4,.65)
  if a=='falsehome':
   q+=pinhole(1157,573,1.33)+halfpin(879+235*u1,606-31*u1,1.32,42+43*u1)
   q+=single_hand(763+216*u1,645-37*u1,2.02,-20,1,.65,'A',158)
   q+=chain(1214,565,1637,415,1.5,78*up)
  elif a=='grievance':
   v=z(1.82,4.4)
   q+=paper(1531-229*v,790,1.54,-12)+single_hand(1545,695,2.05,2,-1,.72,'C')
   q+=g(beam(-111,0,184,0,13),1071+91*u1,613+49*u1,1,12)+single_hand(935,633,2,19,1,.63,'A')
  else:q+=lantern(1008,704-187*up,2.03)
  return camera(q+forechain(66,1.9)+mote(23),1+.052*s())
 if a=='watermemory':
  f=z(1.34,3.6);v=z(3.61,5.57)
  q=cavern(False)+stream(379,750,.016,'@deep',glow=873)+e(898,634,666,228,'@haze',.35)
  q+=g(lotus(0,0,2.28),837,494,1,0,1-.91*v,sy=-.84)+g(lotus(0,0,2.51)+single_hand(-84,31,2,0,1,0,'C',340),823-1083*f,373)
  q+=dot(903,69+524*z(3.09,3.62),8,'e1e5d7',1-z(3.62,3.65))+g(ripple(903,594,411,113),a=z(3.59,3.81))
  q+=g(arrow(712,553,2.25,z(4.77,6.8))+single_hand(1105-271*z(4.58,5.96),537,2.27,1,-1,.57,'Q',334)+cord(1175-271*z(4.58,5.96),511,1.21),a=v*.75)
  return camera(q+full('92a7a3',.2*v),1.12+.22*v,815,439+130*f)
 return memory(a)


def hammerstaff(x,y,k=1,rot=0):
 return g(rect(-6,-87,12,182,'@metal')+poly((-6,-85,0,-116,6,-85),'aeb8b5')+rect(-11,67,22,12,'8a6e56'),x,y,k,rot)
def gate_slope(q,breaks=0):
 x=672
 return q+beam(x,46,x,757,42)+beam(54,123,724,121+54*breaks,32)+beam(142,47,156-142*breaks,642,41)
def weir(open=0,broken=0):
 q=land('rain',1101,225,46)+crag(263,853,674,1011,'@rock',seed=8)
 q+=p('M-100 56 L142 171 L713 251 L864 527 L823 697 L-14 784Z','@stone')+rect(134,104,537,615,'@deep')
 q+=grate(157,716-382*open,492,688,1.14,True)+g(torrent(405,693,1.14)+torrent(853,791,1.32),a=open)
 return gate_slope(q,broken)+stream(771,324,.59+open,'@deep')+floor_rock(796)
def redribbon(x,y,k=1,rot=0):
 return g(line([-6,-13,0,16],'bc221d',6)+line([-10,-12,-3,17],'f16332',2)+cord(0,0,.53),x,y,k,rot)
def rolled(x,y,k=1,angle=0):
 return g(rect(-109,-17,218,34,'@plank')+rect(-97,-23,194,45,'@paper',r=6)+line((-88,-12,91,-14),'ffe0ac',3)+line((-4,-24,2,21,9,-23),'9b271e',6),x,y,k,angle)
def flash(a):
 return full('ac8149',(.087 if a in ('report','loan','hour','no','sink') else .055))
def memory(a):
 t=D.t;T=D.T;u=D.u;s=D.s;z=D.z
 if a=='carve':
  f=z(.25,1.78);offer=z(2.13,3.48)-z(4.34,5.92);listen=z(6,7.9)
  q=land('rain',920,181,52)+tunnelwall(-79,0,1.35)+arrow(286,469,1.65,f,-6)
  q+=bust('Q',1069,325,3.83,-1,head=12-18*offer+11*listen,smile=offer,wind=.57+listen,h1=(101,-187),h2=(69,-128))
  q+=hammerstaff(589-115*f+209*offer,484+104*offer,1.85,-89+46*offer)
  q+=single_hand(654-103*f+214*offer,490+92*offer,2.33,14,-1,.89,'Q',174)+redribbon(705-103*f+214*offer,501+92*offer,2,15)
  q+=g(rolled(0,0,2.13,-13)+single_hand(-172,75,2.41,-19,1,.46,'X'),-328+952*offer,564)
  return camera(q+rain(156,.55)+flash(a),1+.03*s())
 if a=='promise':
  touch=z(.28,1.82);v=z(4.97,5.75);free=z(5.7,6.85);q=land('rain',824,245,72)+house(786,825,1.27)
  q+=bust('X',382,291,3.89,1,lean=4,head=12-18*v,wind=.75+v,h1=(94,-167))
  q+=bust('Q',1204,311,3.92,-1,lean=4,head=7-19*v,wind=.75+v,h1=(87,-167))
  q+=single_hand(912+253*free,623+65*free,2.33,12,-1,.12,'Q')+redribbon(949+253*free,638+65*free,2.47,11)
  q+=single_hand(575+199*touch-293*free,631+18*sin(6*t)*(1-free),2.33,-12,1,.65,'X')
  q+=e(836,638,289,158,'@ember',.26)+rain(165,.68)
  return camera(q+flash(a),1+.08*s(.1,.5),810,451+34*sin(pi*u))
 if a=='rainknock':
  f=z(1.56,2.64);run=z(3.1,4.85);tap=sum(sin(pi*z(x-.23,x+.25)) for x in [.9,1.5,5.1])
  q=land('night',r=0)+wallstone(410,1.3)+floor_rock(733)
  for i,xx in enumerate([0,869,1691]):
   q+=yardwall(xx,674+77*i,.99,f if i==1 else 0)
   q+=lantern(xx+273,208+77*i,1.07)
  q+=define('crackInDoor',rect(848-72*f,104,302*f,654,'000000'))+clip(person('L',975-36*f,733,1.43,1,head=10),'crackInDoor')
  q+=person('X',1178-871*run,767-79*run,1.85,-1,lean=7+12*sin(pi*run),head=9,h1=(65+39*tap,-193-17*tap),h2=(43,-116),walk=.91*sin(pi*run),step=2.5*run,wind=1.4)
  return camera(q+rain(255,.91)+flash(a),1.1,1067-779*run,449)
 if a=='storm':
  down=z(1.15,3.87);f=z(3.48,5.84);collapse=z(5.8,7.15)
  q=weir(f,collapse)
  y=296+273*down-341*collapse
  q+=person('Q',1201,767,1.95,-1,head=6,lean=3+18*down-30*collapse,h1=(81,-230+123*down-81*collapse),h2=(104,-225+107*down-114*collapse),stance=1.69,wind=1)
  q+=beam(462,534-212*down+328*collapse,1148,y,23)+dot(714,454,32,'@brass')
  q+=redribbon(1030,y+29-52*down,1.63,4)+torrent(89+519*f,840,1.14+f*.31)
  q+=spray(786,155,(t-5.74)*.77,53,664,443,'96968b')
  for i in range(5):
   h=z(5.76+i*.14,6.82+i*.17)
   q+=g(poly([-267,-800,280,-800,290,71,160,51,50,182,-165,125,-319,12],'@rock')+line((-227,-480,-238,26,-168,104,63,162,145,31),'61717a',15),i*369,-354+1143*h,1,-7+i*2)
  return camera(q+rain(192,.8)+flash(a),1.06,810,459,14*sin(38*t)*collapse*(1-z(7.1,7.8)))
 if a in ['loan','hour']:
  h=a=='hour'
  push=1-.43*z(.3,3.5)+.43*z(5.7,7.51) if h else z(.68,3.71)
  q=cavern(False,True,.18)
  q+=bust('M',347,303,3.34,head=12-8*push,h1=(78+58*push,-154),h2=(55+51*push,-146))
  q+=bust('X',1238,282+105*z(.1,3.75) if h else 336,3.54,-1,lean=4+(6*z(.5,3.59) if h else 1),head=(7+14*z(.43,3.44) if h else 13),h1=(83,-159))
  q+=cord(938,611,1.55)+stream(683,339,.053,'@deep',glow=793)
  q+=lotus(632+193*push,598,2.88,1)+g(lotus(0,0,2),810,698,1,3,.42,sy=-1)
  if not h:q+=g(eye('Q',839,802,2.1,-1,close=True),a=.34*z(3.2,5.07))
  else:
   q+=dot(1060,483+233*z(3.77,4.44),8,'b7d3cb',1-z(4.43,4.54))
   q+=g(ripple(1064,710,336,74),a=z(4.35,4.65))
  q+=mist(668,1.04,.37)+flash(a)
  return camera(q,1.31 if h else 1.03+.08*u,963 if h else 799,527 if h else 454)
 if a=='report':
  d=z(4.15,6.4);test=z(.55,1.95)-z(2.17,3.47)
  q=table(-90)+full('@wood',.45)+lotus(181,370,2.75)+e(602,465,719,583,'@ember',.58)
  q+=paper(530,466-13*test,1.18,-11+8*test)+cord(832,255,.96)
  q+=books(1146+613*d,453-171*d,1.42,13-28*d,True)+seal(1142+613*d,465-171*d,.97,light=.18)
  q+=single_hand(922-302*test+401*d,742-194*test-251*d,2.83,-60+24*d,1,.1+test*.64,'X',280)+g(single_hand(1479,363,2.63,3,-1,d,'V',192),a=z(4.02,5))
  return camera(q+flash(a),1.09,762+106*u,455)
 if a=='no':
  press=z(4.46,5.1);look=z(2,2.72)
  q=cavern(False,True,.14)+bust('M',354,305,3.38,head=16-23*look,h1=(97,-154))+bust('X',1257,284,3.39,-1,head=8+7*press,h1=(85,-182+64*press))
  q+=lotus(759,632+242*press,2.97)+chain(958,626,948,986,1.6,353*press)+lever(949,701,1.14,-21-71*press,press*.48)
  return camera(q+flash(a)+mote(71),1+.06*s())
 if a=='sink':
  fall=z(.36,3.3);q=cavern(False,True,.31)+bust('M',350,291,3.62,head=9+7*fall,h1=(72,-186+10*fall),h2=(46,-101))
  q+=stream(648,382,.23,'@deep',glow=898)+chain(889,474+431*fall,900,1152,2.21,522*fall)+lotus(889,470+438*fall,4.27,1-.66*fall)
  q+=g(torrent(982,748,.95),a=sin(pi*z(1.82,4.86)))+ripple(872,689,357,78)
  q+=single_hand(652,526-21*fall,2.13,-5,1,0,'M',101)+e(868,779,281,341,'@halo',.31*fall)
  for i in range(7):q+=g(rect(-52,-310,89,1477,'06101a',.26+.16*fall),334*i-243,0,1,-12)
  return camera(q+flash(a),1.05,778,451+23*fall)
 if a=='box':
  open=z(2.15,3.97);v=z(4.05,5.7)
  q=cavern()+floor_rock(738)+books(906,751,1.47,-11)
  q+=rect(477,433,837,291,'@plank')+rect(477,433,837,26,'@metal')+rect(483,686,830,31,'@metal')
  for x in [501,738,1048,1256]:q+=rect(x,419,29,299,'@metal')+dot(x+14,481,8,'e8b368')
  q+=g(rect(-421,-159,842,166,'@metal')+rect(-398,-136,796,117,'@plank'),896,434,1,0,sy=1+.24*open)
  q+=rect(480,408-89*open,828,126*open,'101921')+ring(892,485-42*open,46,'c2925f',16)
  q+=g(paper(0,0,1.23,-9,fold=.79*(1-v))+cord(314,-199,1.32),873,481-132*v,a=v)
  q+=single_hand(665-57*v,552-112*v,2.82,-16,1,.67,'C',314)+lotus(331,732,2.43)
  return camera(q+full('122533',.05),1.09,800,478)
 if a=='rivers':
  f=z(.33,3.85);v=z(5.19,7.52)
  q=cavern()+grate(1202,753,292,799,1.45)+paper(736-126*v,439,1.98-.56*v,-4-5*v)+cord(1237-319*v,101+65*v,1.8)
  q+=single_hand(121+426*f-103*v,314+194*f,2.75,4,1,0,'C',234)
  return camera(q,1.12-.1*v,783,451)
 if a=='grievance':return down(a)
 return fork(a)


def forkset(open=0,axle=1,hand=1,released=0,beamup=0):
 # Positive travel raises stone slab at screen right, lowers grating at left.
 l=426+294*open;r=708-238*open-449*released
 q=cavern(False,True)+floor_rock(714)
 q+=rect(51,253,543,442,'0d1f29')+miners(102,687,.66,1,.06*D.u)
 q+=grate(60,l,482,761,1.62)+g(beam(219,750,274,l,32),a=beamup)
 q+=rect(1036,112,426,579,'2a3844')+e(1233,530,347,520,'@ember',.48)
 q+=g(single_hand(1317,619,1.39,10,-1,0,'M',122)+lotus(1232,586,1.76),a=hand)
 q+=rect(1012,r-795,487,798,'@stone')+scratches(1024,r-772,417,693,63,512,'c7b8a3',.19)+seal(1256,r-217,1,.78)
 q+=rect(1021,r-57,471,53,'1a2a30')+rect(1023,r-10,479,7,'87877a')
 for xx in [22,552,968,1464]:
  q+=rect(xx,-70,67,797,'@rock')+rect(xx+10,-66,5,792,'8d9686',.55)
 q+=chain(338,-52,339,l-38,1.17,294*open)+chain(1242,-44,1242,r-316,1.1,-238*open-449*released)
 q+=chain(334,65,708,292,1.06,391*open)+chain(895,278,1242,63,1.07,391*open-380*released)
 q+=wheel(806,421,.99,-121*open,lock=axle)
 q+=stream(726,427,.23,'@deep',glow=1245)
 return q
def fork(a):
 t=D.t;T=D.T;u=D.u;s=D.s;z=D.z
 if a in ['wheel','reverse']:
  turn=a=='wheel';spin=z(.33,5.29) if turn else 1-z(3.04,6.44)
  reach=0 if turn else 1-z(1.61,2.74)
  change=0 if turn else z(2.11,3.64)
  q=forkset(spin)
  if turn:
   q+=person('C',972,771,1.33,-1,lean=2+13*spin,head=-13+31*z(4.21,5.36),h1=(53+28*spin,-192+41*spin),h2=(67,-215+43*spin),stance=1.35,wind=.41)
  else:
   x=980-350*change
   q+=person('C',x,769,1.47,1,lean=12+11*(1-spin),head=9-11*reach,h1=(61+71*reach,-169+50*reach+28*(1-spin)),h2=(72-93*reach,-195+16*(1-spin)),wind=.4,stance=1.67,walk=sin(pi*change),step=1.18*change)
  q+=mote(42)+forechain(1662,1.89,-1)+forechain(-142,2.07,1)
  if turn:return camera(q,1+.034*u)
  bump=sin(42*t)*13*z(6.33,6.44)*(1-z(6.44,7.11))
  return camera(q,1.14,840,466,0,bump)
 if a=='lightpath':
  v=z(2.9,5.43);q=cavern(False,True,.14)+floor_rock(711)+stream(756,281,.51,'@deep')
  q+=grate(32,407,877,717,1.92)+beam(651,412,702,782,26)
  for i in range(3):
   u0=clamp((t+i*1.45-.66)/8)
   q+=person('A' if i==1 else 'V',1084-1323*u0,742-35*u0,.94+.37*u0,-1,lean=44-29*z(4.7,7.5),walk=1,step=3.1*u0+i*.74,head=-15,wind=.73)
  q+=torrent(1104+729*v,639+136*v,1.09+v*.43,.21,-1)
  q+=g(poly((1490,422,1464,611,68,803,309,657),'@light')+line((1452,538,1152,631,694,744,90,767),'ffdd90',14,.73)+e(1142,605,346,241,'@halo'),a=v)
  q+=g(single_hand(1513,529,2.38,15,-1,.17,'M',191)+lotus(1352,552,2.46),-59*v,28*z(5.32,6.3))
  return camera(q+mote(56),1.07,770-26*u,461)
 if a=='ropepull':
  f=z(.35,4.13);brace=z(4.12,5.43)
  q=cavern(True)+grate(668,318,884,614,1.82)+floor_rock(763)
  q+=person('V',331,789,1.7,1,lean=-14,h1=(101,-148),h2=(62,-138),stance=1.74)
  q+=person('C',531,837,1.71,1,head=6,lean=-12,h1=(89,-179),h2=(45,-158),stance=1.7)
  q+=chain(-66,755,1375,245,1.31,-167*z(.14,3.2))+line((-81,784,1462,286),'b68550',12)
  q+=person('A',1388-410*f,754,1.64,-1,lean=52-49*f,head=12-23*f,h1=(76,-183-98*brace),h2=(32,-156-95*brace),walk=sin(pi*f),step=2*f,wind=.6,shadow=True)
  return camera(q,1.1,833-92*u,465)
 if a=='pin':
  wedge=z(.21,.76);dislodge=z(2.11,2.57);lift=z(4.03,6.94)
  q=forkset(0,1-dislodge,0,lift,wedge)
  q+=person('C',573,706,1.41,1,head=-6,h1=(84,-148),extra=jian(84,-148,1,39+117*dislodge))
  q+=halfpin(807+104*dislodge,421+413*z(2.43,3.4),.58,6+104*dislodge)
  q+=spray(894,749,t-3.23,23,153,206,'afdeef')+g(poly((1055,708,1481,703,1493,704-421*lift,1012,715-418*lift,391,779),'@light',.77)+e(1246,511,553,716,'@ember',.85),a=lift)
  return camera(q,1.46-.39*lift,831+64*lift,453)
 raise KeyError(a)

