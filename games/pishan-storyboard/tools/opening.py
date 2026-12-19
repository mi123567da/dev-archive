from objects import *
def portraits(a,r,d=1,env='yard',k=4.95,x=None,y=363,extra='',lean=0,smile=0,bg='',fg='',angle=0):
 t=D.t;u=D.u;s=D.s
 if not bg:
  if env=='house':bg=room()
  elif env=='tunnel' or env=='hall':bg=cavern(False,warm=.27)
  elif env=='rain' or env=='flood':bg=land('rain',r=0)+village(785,.9)
  elif env=='night':bg=land('night',949,236,70)+crag(1410,960,885,1358,'@rock')
  elif env=='peak':bg=gate()
  else:bg=land('air' if env=='summit' else 'cold',940 if d==1 else 553,304,117,False,110)
 if x is None:x=525 if d==1 else 1075
 return camera(bg+e(x,y+64,580,699,'@void',.37)+bust(r,x,y,k,d,head=angle,lean=lean,smile=smile,wind=.94 if env in ['summit','peak'] else .12,extra=extra)+fg+mote(19),1+.052*s(.08,.92),800,450)
def blade_pose(x,y,k,angle,lean=0,light=0,wind=1):
 # Two hands directly on haft. Tool and skeleton turn in same coordinate space.
 center=(67+35*sin(radians(angle)),-217-66*cos(radians(angle)))
 hx,hy=center;t=radians(angle)
 ex=sin(t)*24;ey=-cos(t)*24
 return person('C',x,y,k,1,lean=lean,head=-6-lean*.28,h1=(hx-ex,hy-ey),h2=(hx+ex,hy+ey),stance=1.93,wind=wind,extra=axe(hx,hy,1.09,angle,light),shadow=True)
def opening(a):
 t=D.t;T=D.T;u=D.u;s=D.s;z=D.z
 if a=='mount':
  sky=full('@eve')+sun(1121,286,115)+ridge(112,652,363,'@far1',1)+mist(453,.84)
  sky+=crag(363,904,778,762,'@far2',seed=57)+crag(814,888,622,596,'@far2',seed=33)+mist(566,1.25)
  sky+=crag(33,920,623,539,'@far3')+crag(1508,954,704,655,'@far3')+mist(704,1.4)+birds(1145,412,.85,5)
  sky+=village(838+36*(1-u),.86)+house(870,952,1.55)
  sky+=g(heat(919,718,1.4),132,45)+branch(-80,-42,1.08,1)+pine(1510,934,1.8,-1)
  if t>6:sky+=birds(703+231*z(6.3,8),764-178*z(6.3,8),.49,3)
  return camera(sky,1.08,800,420+58*u)
 if a=='practice':
  m=z(1.1,2.86);q=z(3.3,4.3)
  b=land('dawn',994,213,83)+wallstone(440,1.26)+floor_rock(709)+house(235,629,1.88)+well(1427,622,.68,.1)
  b+=stool(1067+76*m,763,1.55,-8*sin(pi*z(2.62,3.73)))+stool(443,741,1.7)
  b+=person('W',428,775,1.39,1,head=8-11*q,lean=11,h1=(56,-105),h2=(60,-145),carry='stick',shadow=True)
  angle=-49+m*152-40*q
  b+=person('C',940+58*m,776,1.48,-1,lean=-6+24*m-7*q,head=-8,h1=(53,-195-58*cos(radians(angle))),h2=(21,-160),extra=jian(53,-195-58*cos(radians(angle)),1,angle,True),stance=1.64,shadow=True)
  b+=branch(1660,-47,1.1,-1)+mote(43)
  return camera(b,1.08,834-67*u,447)
 if a in ['stool','mend']:
  q=s(.12,.6);m=s(.68,.9);repair=a=='mend'
  b=land('eve' if repair else 'cold',1139,265,121)+wallstone(352,2)+floor_rock(683)
  b+=well(1422,511,1.43,.02)+person('C',317-92*m,804,3.85,1,lean=4+4*q,stance=1.42)
  b+=stool(753+65*m,732,4.25,0,repair and u>.5)
  b+=single_hand(617+q*66-m*230,383+q*86-131*m,2.16,12,1,.45,'C')
  if repair:
   fit=z(2.7,3.17);sit=z(4.71,5.74)
   b+=beam(1006-117*fit,652,1116-213*fit,693,18)+mote(24,'f9d5ad',.5)
   finish=land('eve',1153,268,112)+wallstone(431,2)+floor_rock(726)+stool(669,752,2.21,0,True)+well(1355,635,.98,.03)
   finish+=person('C',644,779+73*sit,1.76,head=9,lean=11,smile=.42,stance=1.39,h1=(56,-97))
   finish+=p('M-34 773 Q778 743 1656 741 L1692 997 L-115 992Z','@stone')+branch(1600,0,.91,-1)
   b+=g(finish,a=z(4.05,4.56))
  return camera(b,1.045+.08*q,805,442)
 if a in ['well','welllight']:
  b=land('blue',1190,163,75)+village(554,.88,True)+wallstone(412,1.84)+floor_rock(750)
  if a=='well':
   b+=stool(288,628,1.79)+well(966,569,3.15,.07+.93*s(.18,.9))+branch(-64,0,.93)+mote(31)
   b+=e(818,671,231,91,'@haze',.22)
  else:
   b+=well(953,599,1.74,1)+person('C',476,775,1.88,1,lean=13+s(.52,.89)*17,head=16,h1=(99,-144),h2=(16,-109),shadow=True)
   b+=axe(622,576+188*s(.38,.63),1.5,108-25*s(.38,.63))+lotus(797,559,1.37,1)
   b+=curve('M567 486 Q710 586 855 559 T1013 561','b78b57',9)
  return camera(b,1+.09*u)
 if a=='lamp':
  q=s(.15,.44);m=s(.63,.95);f=clamp(q*(.97+.16*sin(t*19)))
  return room(True)+table(575)+e(521,547,637,591,'@ember',f)+lotus(532+154*m,647-180*m,5.52,f)+single_hand(1361-311*q,401+17*sin(t),3,9,-1,.36,'F',301)+single_hand(209+321*m,721-227*m,3.1,-2,1,.1,'C',278)
 if a in ['wall','question','warning']:
  q=s(.14,.42) if a=='wall' else 1;lm=1-s(.54,.86) if a=='warning' else 1
  b=land('night',651,196,52)+crag(1351,935,1068,1300,'@rock',d=-1)+mist(643,1.4,.5)+floor_rock(841,'@rock')
  if a=='question':
   q=s(.35,.76)
   b+=bust('C',571,379,5.6,1,head=-15-7*s(.15,.41)+6*q,smile=1-q,wind=.6,h1=(27,-136),h2=(38,-120))+ e(678,450,788,722,'@ember',.64*(1-q))+full('071629',.28*q)+single_hand(1413+148*q,202,3.05,1,-1,.1,'M')
   pinch=z(1.85,2.81)
   b+=single_hand(708,818,2.64,12,1,.45,'C',187)+single_hand(395+108*pinch,806,2.45,-10,1,.16+.8*pinch,'C',246)
  elif a=='warning':
   b+=g(bust('M',1076,326,5.4,-1,head=2+15*s(.1,.66),h1=(110-77*s(.3,.59),-178+33*s(.3,.58)),h2=(36,-123)),a=lm)
   b+=g(crack(773,892,-46,-195,s(.11,.41),5,'77aaaf',36),a=lm)+dot(467,614+139*s(.78,.947),7.5,'dfede2',s(.74,.84)*(1-s(.92,.99)))
   b+=e(942,433,644,739,'@ember',lm*.56)+full('0b1e2d',1-lm)+g(ripple(792,726,123,27),a=1-lm)
  else:
   m=s(.27,.79)
   b+=person('C',432,1038,2.58,1,lean=5,head=-10-14*m,h1=(65,-133),h2=(80,-150),wind=.55)
   b+=lotus(664,689,1.83,1)+e(698,664,506,536,'@ember',.38)
   b+=g(person('M',1119,863,2.56,-1,lean=6,head=5+8*m,h1=(60+84*m,-154-16*m),h2=(10,-143),wind=.42),a=q*.95)
   b+=e(1157,311,556,524,'@ember',q*.36)+crag(1396,1126,953,534,'@rock',-1,17)+mist(704,1.35,.51)+rect(0,570,1700,405,'@noir',.69)
  return camera(b+mote(23,'ffe0a6',.68,74),1+.092*s())
 if a=='swordtable':
  lay=z(.39,1.17);slide=s(.57,.83);reach=s(.19,.45);lift=s(.74,.95)
  q=room()+bust('F',1264,249+21*lay,3.84,-1,head=8+8*slide,h1=(27,-115))+bust('C',336,296+17*reach,3.52,1,head=14+4*reach-24*lift,h1=(17,-102))
  q+=table(558)+lotus(144,595,1.89)+heat(1403,516,1.02)
  q+=jian(1022-226*slide,635-87*(1-lay),3.56,-88-2.4*(1-lay),True)
  q+=single_hand(1220-226*slide+367*lift,642-87*(1-lay),2.83,5,-1,.67-.48*lift,'F',262)
  q+=single_hand(303+133*reach-33*lift,678,2.36,1,1,.13+.27*reach,'C',226)
  return camera(q,1.014+.04*lift,806,455)
 if a in ['mine','tag','askaxe']:
  b=land('cold',924,199,71,True)+crag(1246,941,1044,1466,'@rock')+p('M913 731 L916 397 Q920 196 1117 236 L1237 318 L1337 750Z','050d14')+beam(892,220,1322,329,34)+beam(946,713,931,259,29)+beam(1189,308,1284,732,28)+floor_rock(747)
  if a=='mine':
   b+=person('W',1043,732,1.37,-1,head=10-16*s(.24,.62),h1=(51,-128),carry='stick',shadow=True)
   b+=person('C',223+287*s(.01,.61),768,1.41,1,walk=.72*(1-s(.41,.63)),step=t,carry='sheathed',shadow=True)
   return camera(b+pine(1676,964,3.32,-1),1+.08*u)
  if a=='tag':
   k=s(.18,.58)
   b+=bust('W',476,372,4.04,1,head=-6+6*k,h1=(98,-202),wind=.95)+tag(938,524,2.61,20*sin(t*3)*(1-s(.8,.97)))+single_hand(1269-165*s(.47,.82),739,2.55,6,-1,.8,'C')
  else:b+=g(bust('C',618,356,4.27,1,head=11-23*s(.18,.62),wind=.75),-130*u)+e(1361,673,386,344,'@ember',s(.4,.9))
  return camera(b+mote(23),1+.06*u)
 if a in ['wedge','brace','hammerin','hold']:
  q=s(.36,.8);b=cavern()
  b+=poly((637,-20,1610,-20,1700,880,568,910,682,471,619,336),'@stone')+line((665,457,955,437,1294,409,1697,377),'070e17',34)
  for i in range(27):
   X=874+15*sin(i*6.5);Y=460+((T*351+i*127)%431)
   b+=line((X,Y,X-3,Y+18),'bcdfe9',2.6,.5)
  if a in ['wedge','hold','hammerin']:
   role='B' if a=='hammerin' else 'A'
   b+=person(role,348,847,2.3,1,head=4,h1=(80,-144),wind=.54)+lantern(529,610,1.67)+e(481,559,501,495,'@ember',.56)
  else:b+=person('C',351,793,1.8,1,head=-16,lean=11,h1=(96,-183),h2=(73,-99),stance=1.5)
  if a!='hold':b+=beam(446-102*(1-q)*(a=='brace'),790,815,203,46)
  shift=(-298*s(.61,.97) if a=='brace' else (-60*(1-q) if a=='hammerin' else 0))
  b+=g(poly((819,402,1234,418,1232,435,828,520),'@axe')+rect(791,393,117,127,'152731',r=7)+rect(797,398,104,115,'56646e',r=5)+e(842,467,17,19,'162e37')+''.join(line((830+8*i,459,821+12*i,425+4*abs(i-2)),'24383f',6) for i in range(5)),shift,0)
  if a=='hammerin':
   a1=sin(pi*z(2.57,3.83))+sin(pi*z(4.01,5.19));b+=g(rect(-210,-9,214,18,'@plank')+rect(-15,-55,72,98,'@metal'),480+254*a1,452,1,-24*(1-a1))
  if a=='hold':b+=torrent(807,848,.96,1)
  return camera(b,1.1+.08*u,826,449)
 if a=='forge':
  b=full('@darkroom')+e(1222,495,890,811,'@ember')+rect(934,14,668,776,'@rock')+p('M1045 700 L1055 458 Q1123 221 1350 269 Q1459 308 1488 492 L1529 716Z','8a3221')+dot(1299,541,392,'@halo')
  f=sin(pi*z(1.82,3.38))+sin(pi*z(3.98,5.62))
  b+=person('B',492,1077,3.46,1,lean=12,head=8,h1=(44,-200+60*f),h2=(80,-100))
  b+=p('M329 607 L1307 602 L1207 686 L959 696 L991 922 L619 946 L706 708 L491 701Z','@stone')+axe(642,618,1.58,83)+e(842,559,291,104,'@halo',.65+.28*f)
  b+=g(rect(-241,-9,238,18,'@plank')+rect(-49,-71,94,115,'@axe'),858,213+302*f,1,31*(1-f))
  b+=spray(872,590,(t-2.55)*1.4,44,448,693)+spray(861,590,(t-4.74)*1.58,51,429,682)
  return b+mote(52,'ffc25f',.71)
 if a=='test':
  q=z(.52,1.25)
  x=450-142*s(.53,.8);y=61+250*q-235*s(.53,.78)
  return cavern()+floor_rock(681)+person('A',1310,695,1.85,-1,head=13)+crag(645,905,650,464,'@stone',tree=False)+axe(x,y,2.78,52+43*q)+single_hand(x-92,y-19,2.35,7,1,.87,'C',241)+crack(762,465,-62,406,q,22,'132634')+g(stream(821,185,.33,'@deep'),a=s(.34,.89))
 if a in ['blade','marshal','parry','uncle','sluicewarn','edict','standgate','firstaxe','hear','groove']:
  return facegate(a)
 raise KeyError(a)
def facegate(a):
 t=D.t;u=D.u;s=D.s;z=D.z
 b=gate(breaks=z(2.94,4.53) if a=='firstaxe' else (1 if a in ['hear','groove'] else 0))
 if a=='blade':
  q=z(1.46,2.22);up=z(2.55,5.72)
  b+=person('C',373,880,1.58,1,back=True,head=-11,wind=1.25)+person('Y',1114,876,2.58,-1,head=13,wind=2.4,h1=(65,-139))
  b+=spear(932,499,2.63,-103-15.7*q+52.7*up)
  b+=spray(323,830,(t-2.15)*1.7,21,205,323,'bce1d5')
  return camera(b+rain(83),1.52-.47*up,838-52*up,612-172*up)
 if a=='hear':
  f=z(3.5,4.55);out=z(4.36,6.05)
  b+=torrent(1103,891,1.18)+axe(953,547,1.41,54+3.2*cos(t*24)*exp(-1.8*t)+10*f)
  b+=person('C',636-715*out,993-154*out,2.74,1 if not f>.75 else -1,head=2+24*z(.53,2.7)-9*f,h1=(105-75*f,-169+50*f),h2=(76-51*f,-161+38*f),wind=1.3,walk=sin(pi*out),step=1.34*t,lean=6*f)
  return camera(b+rain(118),1.4-.36*D.s(.37,.89),769,355+94*D.s(.37,.89))
 if a in ['marshal','uncle']:
  c=a=='marshal';x=1064 if c else 533
  return portraits(a,'Y' if c else 'C',-1 if c else 1,'peak',4.93,x,383,bg=b,angle=(9-5*s(.63,.89) if c else (-14 if a=='uncle' else 6+11*s(.1,.64))),fg=rain(95)+ (spear(1332,641,3.74,7) if c else ''))
 if a in ['sluicewarn','parry']:
  f=z(.52,2.3) if a=='parry' else 0;q=z(2.53,5.5) if a=='parry' else 0
  b+=person('C',447+227*f+312*q,804,1.64,1,head=-13,stance=1.51,lean=9*f,h1=(73,-144-35*f),extra=axe(73,-144-35*f,1.2,46-23*f+38*q),wind=1)
  b+=person('Y',1041+109*f+87*q,772,2.13,-1,head=12,lean=-7*f,h1=(65,-159),extra=spear(65,-159,1.23,63-27*f+38*q),wind=1.5)
  b+=spray(847,368,(t-2.12)*2,18,282,318)
  if q:b+=books(1210,366+353*q,.64,72*q)
  return camera(b+rain(65),1.04+.075*s())
 if a=='edict':
  return b+full('07121d',.69)+books(733,457,2.19,-14,True)+paper(830,426,1.41,9,fold=1-s(.05,.37))+single_hand(1247-49*s(),458,3,11,-1,.44,'Y')+single_hand(375,584,2.81,-13,1,.2,'C')+rain(48)
 if a=='groove':
  b+=poly((989,515,1173,490,1351,1230,445,1221),'@deep')+torrent(1020,613+337*s(),1.32)
  return camera(b+rain(),1.87,1019,526+131*s())
 if a=='firstaxe':
  angle=key(t,(0,58),(1.65,-69),(2.12,-66),(2.9,37),(3.13,34.7),(3.32,37),(6,37))
  lean=key(t,(0,8),(1.7,-11),(2.91,19),(3.6,18.5),(6,18.5))
  b+=blade_pose(659,797,1.56,angle,lean,.01)
  b+=spray(1098,412,(t-2.89)*1.12,38,528,670,'d3c5a5')
  j=17*max(0,1-(t-2.9)*1.2)*sin(37*t) if t>=2.9 else 0
  return camera(b+rain(),1.04,800,446,j,j*.57)
 return camera(b+person('C',479,793,1.76,1,lean=6*s(),head=-10+14*s(),h1=(57,-124),h2=(49,-118),stance=1.61,extra=axe(57,-124,1.02,121-66*s(.53,.98)),wind=1.5,shadow=True)+rain(62),1.04+.05*u)

