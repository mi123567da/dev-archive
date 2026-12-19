from under import *
def thumbprint(x,y,k=1,rot=0):
 q=e(0,0,23,36,'be4323',.82)
 for j in [8,13,17,21]:
  q+=curve('M'+pt(-j,j)+' C'+pt(-j,-1.8*j,.97*j,-1.32*j,j,j),'ffb576',1.85,.54)
 return g(q,x,y,k,rot)
def register(x,y,k=1,ang=0):
 q=rect(-306,-184,629,370,'@paper',r=6)+rect(-297,-171,2,327,'8e4a37')+rect(-281,-176,7,348,'864229')
 for i in range(12):
  xx=-226+85*(i%6);yy=-88+144*(i//6)
  q+=thumbprint(xx,yy,.95,(i%3)*9-11)
  q+=line((xx-16,yy+45,xx+20,yy+45),'755335',4,.87)+line((xx-5,yy+54,xx+16,yy+54),'6a4636',2,.84)
 q+=curve('M235 -156 L202 -133 L227 -119 L215 -71 L241 -32 L209 38 L224 136','395e68',5)+line((191,23,204,14,222,29),'1f5760',5)+dot(236,-151,8,'ad3927')
 return g(q,x,y,k,ang)
def glowhall(a=.28):
 return cavern(False,True,a)+floor_rock(741)+mote(44)
def torch_path(lit=True):
 q=land('night',594,222,79,bird=False)+village(706,1,lit)+mist(526,1,.56)
 return q+floor_rock(807)
def frost(x,y,k=1,a=1):
 q=poly((-76,-141,-24,174,55,217,21,-191),'@beam',.65)+line((0,-134,0,172),'c5c8a6',2)+dot(0,11,110,'@sun')
 return g(q,x,y,k,a=a)
def acts(a):
 t=D.t;T=D.T;u=D.u;s=D.s;z=D.z
 if a=='meet':
  coming=z(.12,1.85);wish=z(2.77,5.46);letgo=z(5.7,7.59)
  q=glowhall()
  q+=rect(87,41,79,707,'@rock')+rect(175,44,11,698,'e5c17c',.67)+rect(189,39,113,700,'@light',.49)+rect(209,0,22,735,'202837',.61)
  q+=person('C',211+271*coming+38*wish,747,1.94,head=4-9*coming+10*letgo,h1=(27+43*wish-46*letgo,-114-67*wish+79*letgo),h2=(35,-129),walk=sin(pi*coming),step=1.92*coming,shadow=True)
  q+=person('M',1085-39*wish,742,1.82,-1,lean=2+3*wish,head=-5+6*letgo,h1=(67,-148),h2=(46+49*wish-62*letgo,-111-74*wish+62*letgo),shadow=True,extra=lotus(76,-155,1.06))
  q+=e(811,495,514,416,'@ember',.35)+forechain(-105,1.26)
  return camera(q,1.01+.057*s(.18,.93),794,449)
 if a=='askdad':
  v=z(.57,1.78)-z(2.91,4.5)
  return portraits(a,'M',-1,'hall',5.48,1068,367,bg=glowhall(.31),angle=-8+9*v,fg=lotus(645,985,5.76)+rect(-80,0,527,984,'@fadeleft'))
 if a=='badcook':
  grin=z(3.48,5.84);f=z(5.3,7.53);q=glowhall(.57)
  q+=bust('C',423,331,4.43,head=11-16*z(1.44,2.77)+11*grin,smile=grin,close=5.31<t<5.61)
  q+=bust('M',1441-69*f,315,5.68,-1,head=-3+17*f,smile=f,close=6.44<t<7.02)
  q+=lotus(832,861,3.37)
  return camera(q,1.12,740+131*f,451)
 if a=='lastseal':
  v=z(.12,1.54);m=z(1.45,2.24);ret=z(2.14,3.88);passmap=z(4.69,5.85)
  q=glowhall(.24)+rect(274,89,178,651,'183241')+rect(301,86,117,659,'@light',.86)+rect(451,0,76,739,'@rock')+seal(512,143,1.06,light=m)
  q+=person('M',1022-252*v+125*ret,751,1.75,-1,head=-7+14*ret,h1=(86+31*v-71*ret,-193-30*v+88*ret),h2=(64,-139),walk=sin(pi*v),step=1.47*v,shadow=True)
  q+=person('C',1371-114*passmap,754,1.8,-1,head=5,h1=(71+35*passmap,-164),h2=(58,-152),shadow=True,extra=rolled(76+40*passmap,-176,.58,-13))
  q+=frost(537,415,1.76,1.6*sin(pi*z(1.23,3.7)))+lotus(668,708,1.72)
  return camera(q,1.03,810,455)
 if a=='redknot':
  v=z(1.24,2.66);fold=z(5.76,7.85);q=glowhall(.35)
  q+=g(bust('Q',1153,256,3.37,-1,head=6,smile=.3),a=.4*v*(1-fold))
  q+=paper(676,738,1.71-1.08*fold,9,fold=.8*fold)+single_hand(459-156*fold,546,2.95,-14,1,.33,'C',238)
  q+=single_hand(1029-117*v+300*fold,494-41*v,2.56,-6,-1,.16,'M',348)+cord(770-44*v,397+158*fold,2.5-1.3*fold,28-31*v)
  return q+e(704,440,493,362,'@ember',.49)
 if a=='register':
  open=z(.42,1.84);v=z(4.45,5.78);go=z(5.94,7.78)
  q=room()+bust('C',355-226*go,274,3.72,1,head=7-9*open)+bust('F',1251,267,3.69,-1,head=12+9*open-27*v)
  q+=table(694)+register(481+367*open,665,1.21,-6+9*open)
  q+=single_hand(666-481*go,596-68*go,2,-12,1,.52,'C',361)+single_hand(1118-382*v+171*go,569+97*go,2.43,5,-1,v,'F',185)
  return camera(q+lotus(1533,704,1.89),1.06,801,464)
 if a in ['firsthouse','knocking','truth','route']:return doors_of_village(a)
 return plan(a)
def doors_of_village(a):
 t=D.t;T=D.T;z=D.z;s=D.s
 if a in ['firsthouse','knocking']:
  knock=a=='knocking'
  f=z(3.2,5.56) if not knock else 1-z(0,1.78);turn=0 if knock else z(2.76,3.43)
  tap=(sum(sin(pi*z(x-.25,x+.25)) for x in [2.3,3.4]) if knock else z(.34,1.48)-z(2.02,2.93))
  v=z(4.4,5.94) if knock else 0
  q=torch_path()+yardwall(1178,743,1.21,v)+lantern(1504,201,1.53)
  if knock:q+=define('cutdoor',rect(1166-83*v,66,406*v,672,'000000'))+clip(person('L',1213,723,1.57,-1,lean=8,head=-3),'cutdoor')
  q+=person('F',793-584*f,792,1.98,1 if turn<.62 else -1,lean=4+6*sin(f*pi),head=8+14*turn-17*z(5.47,6.43),h1=(69+29*tap,-161-52*tap),h2=(-26,-129),extra=books(-26,-138,.224,-8),walk=.83*sin(pi*f),step=t*.87,shadow=True)
  q+=rect(1409,-27,299,980,'@faderight')+mote(21)
  return camera(q,1.058,827-67*f,440)
 if a=='truth':
  v=z(2.88,4.65);give=z(5.49,7.4)
  q=torch_path()+yardwall(1437,1127,2.03,.85)+bust('L',1254,362,3.94,-1,lean=5,head=-6+8*v)
  q+=bust('F',465,286,4.05,1,head=3+17*v,h1=(87,-156))
  q+=books(652+235*give,792-232*give,.79,-17+14*give)+rect(1431,-119,296,1247,'@plank')+line((1439,-51,1439,973),'c4ab6b',11)
  return camera(q+lotus(1525,761,2.16),1.04+.04*s(),802,433)
 if a=='route':
  # Table close-up gives way to neighbour opening the next door.
  v=z(.42,1.46);m=z(1.74,3.89);f=z(4.1,5.39)
  q=table(-190)+register(795,478,1.92,5)+single_hand(650+323*v,569,2.62,-19,1,0,'F',393)
  q+=single_hand(1513-611*m,323+77*m,2.95,-6,-1,0,'L',256)+e(824,388,381,441,'@ember',.34)
  v2=z(5.91,7.31);a2=torch_path()+yardwall(1101,771,1.28,v2)+define('cutdoor',rect(1088-86*v2,43,417*v2,724,'000000'))+clip(person('V',1114,758,1.67,-1),'cutdoor')
  a2+=person('F',82+630*z(3.86,6.84),787,1.92,1,walk=sin(pi*z(3.85,6.8)),step=t*.93,head=7-12*v2,h1=(60,-152-46*v2),extra=books(-25,-137,.229,-9),shadow=True)
  return camera(q+g(a2,a=f),1.055,807,434)
 raise KeyError(a)


def archive():
 return glowhall(.47)+table(629)+lotus(821,686,1.73)
def plan(a):
 t=D.t;s=D.s;T=D.T;z=D.z;u=D.u
 if a=='ledger':
  q=table(-176)+full('@wood',.59)+lotus(152,282,2.43)
  for i,at in enumerate([.5,1.6,2.6]):
   f=z(at-.52,at+.31)
   q+=books(1527+183*i-1020*f,416-689*(1-f),1.38,4-4*f,True)
   q+=seal(1466+183*i-1020*f,416-689*(1-f),.62)
  v=z(3.39,4.41)
  q+=single_hand(1021+595*z(4.61,6.46),202-116*z(4.61,6.46),2.96,-32,-1,.56,'Y',228)
  q+=g(paper(0,0,1.29,-11)+cord(287,-281,.87)+single_hand(-261,182,2.34,-18,1,.47,'C',199),-631+1470*v,997-512*v)
  return camera(q,1+.049*u)
 if a=='excuse':
  lay=z(.18,1.2);lower=z(3.29,6.17);q=glowhall(.24)+bust('Y',1103+59*lay,254+171*lower,4.29,-1,lean=3+4*lower,head=5+8*lower,close=3.47<t<4.18,h1=(58,-124))
  q+=spear(815+625*lay,492+102*lay,2.1,74-77*lay)
  q+=table(768)+single_hand(349,677,2.75,9,1,.19,'M',209)+e(373,659,27,13,'a86d47',.78)+lotus(732,742,2.24)
  return camera(q,1.03,786,458)
 if a in ['benevolence','closemap']:
  close=a=='closemap';offer=z(.32,1.6);shut=z(.14,1.52) if close else z(6.36,7.8)*.27
  q=glowhall(.41)
  if close:
   q+=bust('C',83,321,3.44,1,head=8,back=True)+bust('Y',1542,229,3.94,-1,head=13,back=True)
   q+=bust('M',821,311,3.82,-1,head=18-24*z(2,3.8),h1=(72,-156+26*shut),h2=(-65,-143))
  else:
   q+=bust('M',373,324,3.88,1,head=-6+11*z(6.3,7.8),h1=(92,-155))+bust('Y',1248,249,3.83,-1,head=14,h1=(94,-128))
  q+=table(681)
  q+=g(paper(0,0,1.14,0,fold=.96*shut),799,704,1,0,sy=.48-.26*shut)
  if close:
   v=z(6.43,7.58)
   q+=single_hand(493+183*shut-83*v,680-61*v,1.43,65,1,.35,'M',133)+single_hand(1107-185*shut+132*v,678-42*v,1.45,-69,-1,.45,'M',126)
   q+=lotus(450+106*z(1.8,3.4),707,2.58)
  else:q+=single_hand(1255-321*offer+262*shut,629,2.08,-23,-1,.1,'Y',198)+lotus(507,676,1.92)
  return camera(q,1.01+.083*s(),800,438)
 if a=='altarplan':
  f=z(3.87,7.02);release=z(.92,3.2)
  q=table(-221)+full('@wood',.55)+e(919,415,641,491,'@ember',.5)+paper(816,427,1.93,-1,red=0,fold=.82*f)
  mark=e(811,457,88,109,'583928',.36)+person('M',821,534,.55,-1)+lotus(756,517,.8)
  q+=g(mark,a=1-z(6.3,7.82))
  q+=single_hand(585-869*release,276-113*release,2.86,-4,1,.27,'C',314)+single_hand(1130+708*release,396-442*release,3.04,17,-1,.22,'Y',276)
  q+=single_hand(278+401*f,721-103*f,2.83,-51,1,.67,'M',251)+single_hand(1348-406*f,716-104*f,2.79,51,-1,.73,'M',264)
  return camera(q,1+.034*u)
 if a=='duty':
  v=z(.28,.79);rise=z(2.86,4.65);passmap=z(5,6.57)
  q=glowhall()+bust('M',369,359,3.19,head=-4,h1=(69+58*passmap,-176))+bust('Y',1169+134*rise,378-153*rise,3.46,-1,head=14-6*rise,h1=(105,-197+52*v))
  q+=table(674)+paper(859,788,1.12,2)+seal(829,575+149*v,.92)+rolled(643+293*passmap,582,1.17,-4)+lotus(292,739,1.91)
  return camera(q,1+.039*u)
 return work(a)
def gongbell(x,y,k=1,shake=0):
 g0=beam(-163,-124,-160,195,11)+beam(157,-124,155,194,11)+beam(-184,-116,186,-116,8)+line((-67,-112,-56,-61,51,-62,65,-112),'b28850',6)
 q=dot(0,0,95,'362921')+dot(0,-3,91,'@brass')+ring(0,0,86,'c19152',4)+ring(0,0,70,'f4c67a',1)+ring(0,0,52,'815637',3)+dot(0,0,32,'@brass')+ring(0,0,31,'ffcc7f',2)+curve('M-85 -9 Q-75 -77 -21 -81','ffefad',2)
 return g(g0+g(q,shake*2,11,1-shake*.017,shake,sy=1),x,y,k)
def mallet(x,y,k=1,rot=0):
 return g(rect(-121,-6,131,12,'@plank')+rect(-14,-28,43,58,'@metal',r=6)+rect(-6,-29,23,59,'ba8253',r=4)+line((-1,-29,0,29),'eed69e',2),x,y,k,rot)
def dressedrock(x,y,k=1,ang=0):
 q=poly((-106,-26,-77,-66,51,-70,83,-53,104,17,53,53,-63,51,-113,31),'@stone')+poly((-105,-26,-78,-66,51,-69,76,-47,48,-26,-84,-12),'819597')+line((-90,-12,51,-27,83,-52),'c9c69c',3,.61)+line((45,-25,71,34),'4b626b',3)
 return g(q,x,y,k,ang)
def work(a):
 t=D.t;s=D.s;T=D.T;z=D.z;u=D.u
 if a=='unseal':
  v=z(.45,3.6);wet=z(4.11,6.23)
  q=gate(breaks=.27+wet*.6)+person('Y',723,795,2.01,lean=2+14*wet,head=-6+12*wet,h1=(104,-168-31*v),h2=(76,-176-23*v),stance=1.7,wind=1.35)
  q+=seal(1099,399,1.57,1-v,light=sin(pi*v)) +dot(1001,396,348,'@halo',sin(pi*v))
  for j in range(2):
   q+=g(crack(1086,419,(-1)**j*362,278,1-v,12,'af4434',189+j))
  q+=spray(1029,418,(t-3.21)*.76,38,419,571,'e3c6a5')+g(torrent(1230,805,.6+.51*wet),a=wet)
  return camera(q+mote(107),1.25-.22*wet,907,451)
 if a=='arrowwork':
  fall=z(.6,2.19);come=z(2.2,5.37);q=cavern(False,True)+tunnelwall(584,1,1.31)
  for i in range(3):
   q+=arrow(331+i*289,477-i*95,1.05+i*.26,1,-11)+e(327+i*289,461-i*95,185,146,'@ember',.53*fall)
  q+=g(rect(-436,-320,869,657,'@rock')+scratches(-400,-290,800,578,45),615+166*fall,390+773*fall,1,22*fall)+spray(683,554,t-.85)
  q+=floor_rock(718)+person('A',1442-535*come,751,1.86,-1,head=-10+22*come,h1=(78,-201),walk=.78*sin(pi*come),step=1.76*come,extra=lantern(83,-176,.94))
  return camera(q+rect(0,-50,184,1088,'@fadeleft')+mote(43),1.09,834-58*come,435)
 if a=='bypass':
  dig=z(.34,1.94);pass1=z(2.04,4.17)
  q=land('eve',1254,289,98)+village(569,.93)+stream(610,389,.46)+floor_rock(724)
  q+=grate(-45,587,327,422,1.36,True)+beam(278,168,479,716,29)
  q+=p('M-120 903 L314 743 L653 707 Q1368 668 1459 467 L1496 473 Q1600 665 904 756 L386 922Z','453837')+curve('M61 907 Q697 767 967 711 Q1442 612 1481 477','be965f',11,.67)
  q+=person('C',543,772,1.44,head=7,lean=34-21*dig,h1=(75,-89-58*dig),h2=(105,-106-56*dig),stance=1.61)
  q+=person('V',926,707,1.39,-1,lean=6+12*pass1,h1=(106,-141))+person('B',1257,767,1.74,-1,h1=(75,-177),extra=hammerstaff(74,-177,1,65),wind=.57)
  q+=dressedrock(690+139*pass1,709-151*dig+39*pass1,.54,-17+40*dig)+mote(72)
  return camera(q,1+.056*(1-u),800,457)
 if a=='evacuate':
  walk=z(.05,6.89);pass1=z(3.5,4.64);up=z(4.51,6.2)
  q=land('eve',426,367,107)+village(651,.87,False)+mist(466,.97,.56)
  q+=p('M-120 814 L322 741 L518 721 L889 607 L1231 541 L1741 375 L1848 969 L-98 1011Z','@rock')
  for i in range(6):
   xx=1018+146*i+132*u;yy=852-xx*.25
   q+=person('V' if i%2 else 'L',xx,yy,.87-i*.043,walk=.68,step=.7*t+i)+lantern(xx+56,yy-96,.58)
  xx=314+351*walk;yy=826-95*walk
  q+=person('L',xx+111,yy-11,1.31,1,lean=9,walk=.42*sin(walk*pi),step=1.8*walk)
  q+=person('F',xx,yy+6,1.53,1,head=14-23*up,h1=(73,-173-86*up),h2=(57,-161),walk=.74*sin(walk*pi),step=1.8*walk,extra=lantern(85,-153-82*up,.78))
  q+=person('A',1431-493*z(1,4.7),583+100*z(1.2,4.7),1.19,-1,lean=13,h1=(91,-137),walk=.7*(1-pass1),step=.88*t)
  q+=g(e(0,0,61,76,'9b6b4c')+curve('M-61 -8 Q-12 11 60 -8','ccaf7b',6),xx+64+177*pass1,yy-203-38*pass1,.81)
  return camera(q+branch(1613,8,.74,-1,False)+mote(64),1.04,827,460)
 if a=='overnight':
  hold=z(2.84,5.59);q=glowhall(.26)+g(rect(-115,-329,223,369,'@stone')+rect(-191,-119,382,174,'@rock')+rect(-200,-146,406,51,'@stone')+seal(0,-234,.64),1118,659,1.4)
  q+=poly((719+451*u,0,886+422*u,0,828,699,77,717),'@beam',.6)+person('M',618,757,2.04,head=12-18*hold,h1=(62,-137-76*hold),h2=(83,-132-77*hold),wind=1.15,extra=lotus(75,-144-76*hold,1.38))
  q+=stream(760,299,.32,'@deep',glow=785)+torrent(583-475*hold,787,1.23)+torrent(905+595*hold,807,1.29)
  return camera(q+full('efc580',.12*u)+mist(628,.97,.31),1+.06*s())
 if a=='agreed':
  turn=z(5.68,7.66);q=weir(.31)+gongbell(752,471,1.34)
  q+=person('A',424,727,1.79,1,head=-5,h1=(71,-173),extra=mallet(119,-185,.67,-19))
  q+=person('C',1128+187*turn,767,1.93,-1 if turn<.5 else 1,back=turn>.5,head=13-23*z(3.4,4.55),h1=(53,-165),h2=(54,-143),extra=axe(61,-146,.9,89+19*turn),walk=sin(pi*turn),step=turn*1.3)
  return camera(q+mist(658,.72,.34),1.07,803,442)
 return peak(a)


def ridge_alter(rock=True):
 q=land('air',565,261,109,True,91)+crag(80,958,696,686,'@far3',seed=27)+mist(638,1.22,.55)
 if rock:
  q+=p('M965 -140 L1011 80 L958 272 L1047 366 L936 621 L967 806 L1836 815 L1758 -66Z','@stone')
  q+=p('M966 -93 L1036 131 L984 252 L1121 389 L1016 628 L1122 683 L1276 368 L1097 -81Z','75838a',.52)
  q+=p('M1205 -9 L1378 296 L1254 403 L1446 598 L1479 881 L1631 866 L1689 -40Z','142734',.54)
  q+=scratches(1058,24,601,662,84,65,'bdc2b3',.29)+crack(1194,-16,16,409,1,4,'1d3143')+seal(1212,377,1.37)
 return q+floor_rock(748)+mote(61)+p('M-20 757 L117 783 L226 778 L244 807 L463 831 L614 934 L-60 962Z','142538')
def top(brass=0):
 return ridge_alter()+wheel(950,513,.84,-20*brass)+chain(946,550,711,788,1.11,104*brass)
def dog(x,y,k=1,d=1,trot=0):
 q=curve('M-57 -62 Q-95 -77 -112 -116 Q-107 -124 -92 -104','14222c',11)
 for i in [-1,1]:
  for j in [-1,1]:
   xx=i*46;tx=xx+23*sin(trot*pi*2)*j*i;dy=max(0,cos(trot*pi*2)*j*i)*11
   q+=line((xx,-55,xx+9*i,-34,tx,-6-dy,tx+12,-6-dy),'0d1720',10)
 q+=p('M-73 -54 Q-77 -90 -25 -81 L24 -80 L55 -108 L62 -141 L76 -122 L94 -144 L93 -110 L113 -96 L96 -84 L82 -82 L66 -50 Q44 -29 8 -52 L-37 -39 Q-73 -21 -73 -54Z','1b2430')
 q+=line((-63,-72,-38,-79,10,-75,58,-109,64,-136),'697379',3,.9)+line((41,-95,72,-63),'b76439',6)+dot(87,-106,2.63,'dbbe72')+dot(111,-96,3.5,'060a10')
 return g(q,x,y,k*d,sy=k)
def hammerwedge(x,y,k=1):
 return g(beam(-130,38,259,38,23)+poly((-48,-58,193,3,220,40,-42,33),'@axe')+rect(-57,-61,75,99,'303c44',r=4)+rect(-55,-59,67,93,'71848d',r=4)+line((-51,-55,6,-55,9,31),'b8c1b7',2)+e(-27,-3,14,19,'202b31')+''.join(line((-37+6*i,-10,-47+10*i,-34+4*abs(i-2)),'263941',4.82) for i in range(5)),x,y,k)
def peak(a):
 t=D.t;T=D.T;u=D.u;s=D.s;z=D.z
 if a=='summit':
  rise=z(.23,3.63);q=top()
  q+=person('X',1279,781,1.72,-1,head=11-14*z(2.26,5.47),wind=1.92,shadow=True,h1=(68,-147),extra=cord(69,-157,.56))
  q+=person('C',151+309*rise,893-111*rise,1.54,1,head=15-26*s(.25,.59),wind=1.85,walk=sin(pi*rise),step=2.74*rise,shadow=True,h1=(54,-124),extra=jian(23,-124,1,-103,True))
  return camera(q+mist(763,1,.23),1.07-.056*u,790,455)
 if a=='would':
  v=z(2.36,5.41);q=ridge_alter(False)+crag(100,961,531,796,'@far2')+crag(1661,966,783,1174,'@rock')
  q+=bust('X',1074,347,5.17,-1,head=16-20*v,wind=1.7,h1=(66,-175-11*(1-v)),extra=redribbon(57,-175-11*(1-v),.77,-18))
  q+=e(831,682,507,174,'@ember',.18)+g(rain(61),a=.33*sin(pi*v))
  return camera(q+mote(42),1+.072*u,820,452)
 if a=='wouldnt':
  v=z(.68,2.73)
  bg=land('air',1014,266,109,True,88)+floor_rock(805)+person('X',1321,807,1.94,-1,head=2-5*z(4.02,4.7),wind=1.37)
  return portraits(a,'C',1,'summit',5.27,493,347,angle=21-23*v,bg=bg,fg=tag(857,576,3.66,17*sin(T*2)))
 if a=='afterwards':
  q=ridge_alter(False)+beam(-104,456,1702,515,91)+beam(123,160,96,878,43)
  for i in range(6):
   x=213+i*245;yy=410+i*9
   q+=halfpin(x,yy,1.31,11+3*sin(11*i))+dot(x+33,yy+118,6,'b8904f')
  v=z(1.81,4.38);hand=z(4.76,6.56);q+=tag(1197,425-173*(1-v),3.5,(24-10*hand)*sin((t-4.21)*5))
  q+=single_hand(932+134*v-591*hand,413-177*(1-v),2.61,4,1,.56,'C',368)
  return camera(q,1.4,573+436*z(.08,4.89),382+78*v)
 if a=='reengage':
  pull=z(3.09,5.28)
  q=ridge_alter(False)+bust('X',1152,285,4.71,-1,head=10+6*pull,wind=2.16,h1=(87,-194+44*pull))
  q+=chain(-33,392+211*(1-pull),529,657,1.57,196*pull)+wheel(662,714,1.74,38*pull)+lever(688,662,1.32,32-89*pull,pull*.47)
  q+=single_hand(919-302*pull,392+96*pull,2.21,2,-1,.86,'X',169)+tag(279,326,2.06,18*sin(T*4))
  return camera(q+mote(47),1+.047*u)
 if a in ['fault','cut']:
  fault=a=='fault'
  v=z(.19,2.5) if fault else 1;drop=0 if fault else z(2.55,3.12);loose=0 if fault else z(3.21,4.59)
  q=top(v)
  q+=dressedrock(1242,656,1.84)+hammerwedge(1221,662,1.26)+arrow(1065,597,1.4)+arrow(1305,551,.95,1,196)
  q+=person('C',486,781,1.89,1,lean=11+12*drop,head=9,stance=1.72,wind=1.66,h1=(72,-177+21*drop),h2=(49,-144+18*drop),extra=jian(72,-177+21*drop,.965,101-68*v+58*drop+19*loose))
  q+=chain(690,716,917,583+189*loose,1.41,227*loose)+chain(918,583+190*loose,1152,652,1.42,-192*v)
  q+=pinhole(917,583+181*loose,.68)+spray(908,583,(t-3.06)*1.3 if not fault else -1,42,244,414)
  if fault:q+=blade_glint(1193,667,sin(pi*z(3.2,5.44)),1.27)
  q+=stream(829,152,.69,'@deep')
  return camera(q,1.15 if fault else 1.18,873+29*v,494)
 if a in ['free','enough']:
  free=a=='free';stop=0 if free else z(0,1.47);go=0 if free else z(5.14,7.97)
  v=z(.37,7.62) if free else 1;xx=1314-652*v-145*stop-663*go
  q=ridge_alter(False)+stream(713,309,.13,'@deep',glow=816)+floor_rock(827)+arrow(693,788,1.43,1,3)
  if not free:q+=person('X',1131,786,2.23,-1,lean=9*z(.81,2.47),head=9-13*z(1.42,3.74),h1=(45+92*z(1,2.73),-152-54*z(1,2.73)),wind=2,extra=cord(84,-181,.57,-13))
  q+=e(xx,431,312,457,'@haze',.42)+person('Q',xx,786,1.76 if free else 2.03,-1,head=6+17*sin(pi*v)-9*go,lean=20*sin(pi*v) if free else 6,walk=(sin(pi*v) if free else sin(pi*stop)+sin(pi*go)),step=.78*t,wind=1.43,h1=(51,-127),extra=redribbon(48,-124,.7),a=.81-.73*go)
  q+=mote(105,'fff7d3',.81,773,142,104,1221,810)+mist(611,.87,.57)+e(xx+44,513,196,390,'@sun',.15)
  return camera(q,1.07 if free else 1.1,866-131*go,459)
 if a=='risk':
  fall=z(.05,2.33);v=z(4.4,5.64);q=ridge_alter()+wheel(890,499,1.14,553*z(.01,5.61))
  q+=person('X',1231,733+223*fall,1.97,-1,lean=14*fall,head=-28*fall,h1=(85,-182-63*fall),wind=1.15)
  q+=person('C',377+148*v,769,1.92,1,head=9+8*v,h1=(61+41*v,-124-27*v),wind=1.71)
  q+=stream(793,139,.18,'@deep')
  return camera(q,1.074,818,438)
 if a=='custody':
  v=z(.12,2.96);leave=z(4.63,7)
  q=top()+person('C',378,782,1.48,1,head=-6,wind=1.68,shadow=True)
  q+=person('X',1138+629*leave,792+78*(1-v)+69*leave,1.58,-1 if leave<.5 else 1,head=17,lean=9,walk=.79*sin(pi*leave),step=1.7*leave,wind=.78)
  q+=person('Y',1699-383*v+601*leave,744+91*leave,1.95,-1,head=8+6*v,walk=.78*(sin(pi*v)+sin(pi*leave)),step=t,h1=(82,-152),extra=books(54,-127,.172,-6),wind=1.26)
  q+=dog(1560-322*v+595*leave,811,1.33,-1,t)+mote(99)
  return camera(q,1.046,823,454)
 raise KeyError(a)

