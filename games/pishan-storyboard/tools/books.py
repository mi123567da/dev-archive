from prints import *
def index(a,script=False):
 a.page('章目')
 a.top('十九章    /    15′24″','把这扇门再开一回','页码点按可跳转。时间从全片起算，分章文件用左列的章号。')
 ys=134
 for x,t in [(40,'章'),(89,'章名'),(282,'起点'),(371,'时长'),(459,'镜号'),(580,'页')]:a.text(x,ys,t,10,SUB)
 a.ln(39,ys+10,601,ys+10,LINE,.6)
 n=3
 for j,ch in enumerate(C):
  ss=[s for s in S if s['ch']==ch['ch']]
  y=166+j*33.7
  notable=j+1 in (2,5,10,17,19)
  a.text(40,y,f"{j+1:02d}",11,BRICK if notable else SUB,'b')
  a.text(89,y,ch['title'],13,BRICK if notable else INK,'b' if notable else 'm')
  a.text(282,y,dur(ch['start']),11,INK)
  a.text(371,y,str(ch['dur'])+' 秒',11,INK)
  a.text(459,y,ss[0]['id']+' – '+ss[-1]['id'],10,SUB)
  a.text(592,y,str(n),11,BRICK,'b','r')
  a.pdf.linkRect('',f'p{n}',(40,a.h-y-6,601,a.h-y+16),relative=0,thickness=0)
  a.ln(39,y+10,601,y+10,LINE,.5)
  n+=1 if script else len(ss)
 if script:
  a.text(40,823,'“你这一剑，收得住吗？”',19,BRICK,'k')
  a.text(580,823,'悟空    /    第一章',10,SUB,'m','r')
 else:
  a.text(40,818,'A   先拍    /    B   选拍    /    C   可沿用分镜或剪辑',11,BRICK,'b')
  a.text(40,839,'镜长按成片计算。片段超过平台上限时，拆成两段拍，或把静止与淡出留给剪辑。',10,SUB)
 a.foot('劈山     /     十九章     ·     一百二十六镜')
def script():
 a=Press(DOC/'劈山·电影剧本.pdf',640,908,'电影剧本')
 front(a,'GRIP','沉香 · 刘彦昌 · 三圣母','十 九 章    /    15′24″')
 index(a,True)
 mk=(DOC/'劈山·电影剧本.md').read_text(encoding='utf8')
 blocks=mk.split('\n## ')[1:]
 for ep,chunk in enumerate(blocks,1):
  ch=C[ep-1];ls=[r.strip() for r in chunk.splitlines()[1:] if r.strip() and r.strip()!='---']
  sets=[ls]
  if ep==19:
   ix=next(j for j,t in enumerate(ls)if t.startswith('杨戬转身'))
   sets=[ls[:ix],ls[ix:]]
  for seg,ls in enumerate(sets,1):
   title=f'{ep:02d}　'+ch['title']+('　下' if seg>1 else '　上' if len(sets)>1 else '')
   a.page(title,WHITE)
   a.text(43,33,'劈 山    /    电 影 剧 本',10,BRICK,'b')
   t1=ch['start'] if seg==1 else 869;t2=869 if ep==19 and seg==1 else ch['start']+ch['dur']
   a.text(597,33,timeplace(t1,t2-t1),10,SUB,'m','r')
   a.ln(43,44,597,44,LINE,.62)
   a.text(42,85,title,25,INK,'b')
   b=['YARD','DOOR','WEDGE','YANG','GATE','FLOOD','CHAMBER','QING','MAP','TURN','MEET','LIU','CLOSEMAP','CHANNEL','STORM','QINGEXIT','STRIKE','REPAIR','BLOCK' if seg==1 else 'PLATE'][ep-1]
   def arrange(z,gap):
    ops=[];y=0
    for j,t in enumerate(ls):
     if t.startswith('**'):
      _,key,s=t.split('**',2)
      if s.strip():
       y+=2;rows=lines(s.strip(),462,'s',z+.35)
       ops.append([58,y,key,z-.9,BRICK,'b',77])
       for i,row in enumerate(rows):ops.append([141,y+i*1.42*z,row,z+.35,INK,'s',463])
       y+=len(rows)*z*1.42+gap+1
      else:
       if j:y+=gap+5
       ops.append([52,y,key,z*.89,SUB,'b',523]);y+=z*1.5+gap+1.5
     elif t=='*剧终*':
      y+=12;ops.append([289,y,'剧　终',z,BRICK,'k',75]);y+=z*1.5
     else:
      rows=lines(t,536,'s',z)
      for i,row in enumerate(rows):ops.append([52,y+i*1.42*z,row,z,INK,'s',536])
      y+=len(rows)*z*1.42+gap
    return ops,y
   for z in [14,13.75,13.5,13.25,13,12.75,12.5,12.25,12,11.75,11.5,11.25,11,10.75,10.5]:
    gap=max(2.25,z-9.6)
    ops,height=arrange(z,gap)
    if height<739:break
   assert height<746,(title,height)
   if height<640:
    # Shorter chapters open on a pair of small, unlabelled stills.
    sc=[s for s in S if t1<=s['start']<t2]
    sh=min(143,(735-height-9));sw=sh*16/9
    a.pic(img(b),51,108,sw,sh);a.pic(img(sc[-1]['id']),51+sw+9,108,sw,sh)
    if sw<207:
     a.text(590,110+sh-20,ch['tag'],13,BRICK,'k','r',maxw=510-2*sw)
     a.text(590,110+sh-4,'本场构图',9,SUB,'m','r',maxw=510-2*sw)
    offset=108+sh+24
   else:offset=119
   for x,y,k,sz,c,f,lim in ops:
    if c==SUB:a.rect(x-10,y+offset-sz*.83,2.1,sz*.95,BRICK)
    a.text(x,y+offset,k,sz,c,f,maxw=lim)
   assert y+offset<=851,(ep,z,y+offset)
   a.foot('沉香劈山救母     /     '+('终章' if ep==19 else f'第 {ep:02d} 章')+'     ·     '+ch['title'])
 a.done()
def boards():
 a=Press(DOC/'全片分镜册.pdf',640,908,'全片分镜册')
 front(a,'STRIKE','每镜一页  ·  机位 / 声音 / 参考图 / 提示词','126 镜    /    15′24″');index(a)
 for j,s in enumerate(S):
  i=s['id'];r=s['refs'][0];z=s['tier'];title=i+'    '+s['name'];isflow=i in ('1903','0205')
  a.page(f"{s['ch']:02d}　{s['chapter']}" if i.endswith('01') else title,WHITE,outline=i.endswith('01'))
  a.text(39,30,'劈山    /    '+f"{s['ch']:02d}　{s['chapter']}",10,BRICK,'b')
  a.text(601,30,f"{timeplace(s['start'],s['dur'])}    ·    {s['dur']} 秒",10,SUB,'m','r')
  a.ln(39,43,601,43,LINE,.65)
  a.text(38,76,title,22,INK,'b',maxw=428)
  a.text(600,73,'已试拍  /  '+('A02' if i=='0205' else 'B03') if isflow else {'A':'A    优先','B':'B    选拍','C':'C    可剪辑'}[z],11,BRICK if z=='A' else SUB,'b','r')
  a.text(40,99,s['lens'],11,SUB)
  a.pic(img(i),39,113,276);a.pic(img(r),325,113,276)
  a.text(39,285,'构图    /    '+i+'.svg',9.4,SUB)
  a.text(325,285,'参考    /    '+r+'    '+NAMES[r],9.4,SUB,maxw=276)
  y=313
  for tag,t in zip(('起','转','收'),s['beats']):
   a.text(39,y,tag,10,BRICK,'b')
   a.text(68,y,t,11.4,INK,'m',maxw=530);y+=20
  a.text(39,y,'声',10,BRICK,'b')
  a.text(68,y,s['sound'],10.9,INK,'m',maxw=526);y+=24
  a.ln(39,y-6,601,y-6,LINE,.6)
  a.text(39,y+16,'生成提示词',12,BRICK,'b')
  a.text(601,y+16,'  /  '.join(s['refs']),9.4,SUB,'b','r',maxw=410)
  y+=40
  for size in [11.2,11,10.8,10.6,10.4,10.2,10]:
   ln=lines(s['prompt'],557,'m',size)
   if len(ln)*size*1.51<=313:break
  gap=min(8,max(1,(726-y-len(ln)*size*1.51)/(len(s['prompt'].splitlines())-1)))
  for group in s['prompt'].splitlines():
   for k,row in enumerate(lines(group,557,'m',size)):
    a.text(40,y,row,size,INK if k or '｜' not in row else DEEP,'m',maxw=558);y+=size*1.51
   y+=gap
  assert y<758,(i,y)
  a.rect(39,758,562,91,PAPER)
  for k,t,yy in [('用图',s['refnote'],778),('取舍',s['why'],819)]:
   a.text(50,yy,k,10.3,BRICK,'b')
   a.para(90,yy,499,t,10.3,14.1,INK,'m',limit=2)
  a.foot('提示词可在离线导演手册复制     /     按镜号查找同名 TXT    ·    '+('两段入选门戏之一' if isflow else f'第 {j+1} 镜'))
 a.done()
def catalog():
 a=Press(DOC/'参考图联系表.pdf',640,908,'参考图联系表')
 front(a,'BLOCK','原图文件名 / 用图镜号 / 人物与动作','52 张    /    横幅')
 groups=[
 ('家门 · 退','亮处给出路，暗处留住父亲。','YARD WELL LAMP GRIP DOOR RETREAT'),
 ('山门 · 刀','先看刀尖，后看执刀的人。','BLADE POWER YANG GATE WEDGE FLOOD'),
 ('面孔 · 山上山下','人物用作脸形、衣料与轮廓参考。','CHEN LIU MU WU GONG AH'),
 ('井下 · 一盏灯','用灯的方向判断，谁在替谁承压。','XUAN RESCUE QING MAP CHAMBER TURN'),
 ('合图 · 疏水','由母亲合上那张图，准备让两条旧河重新接水。','MOTHERLAMP MEET CLOSEMAP CHANNEL STORM QINGEXIT'),
 ('峰顶 · 等锣','先确定人和印的距离，再举斧。','FAREWELL SUMMIT AXE CHIME STRIKE HIT'),
 ('归来 · 拦','木槛仍是原来的高度。','OPEN EXIT REPAIR EMPTY ADVANCE BLOCK'),
 ('家门 · 守','右掌抵框，布鞋守内，铁靴留外。','THREE HAND FEET CALL DINNER PLATE'),
 ('一句话 · 两次问','留出他低头的时间，也给她认出袖口的时间。','ROCK WAIT SONMEAL MUMEAL')]
 assert set(k for _,_,arr in groups for k in arr.split())==set(NAMES)
 for j,(title,sub,kk) in enumerate(groups):
  a.page(title,WHITE);a.top(f'{j+1:02d}     /     09',title,sub)
  for n,k in enumerate(kk.split()):
   x=39+n%2*287;y=125+n//2*239;use=[s['id']for s in S if k in s['refs']]
   a.pic(img(k),x,y,275)
   a.text(x,y+174,k,11,BRICK,'b');a.text(x+275,y+174,NAMES[k],10.5,INK,'m','r')
   ex=use if len(use)<=18 else use[:15]
   s='  '.join(ex)+('  等 '+str(len(use))+' 镜' if len(ex)<len(use) else '')
   a.para(x,y+193,275,s or '场景备选',9.6,13.2,SUB,limit=3)
  if j==8:
   a.ln(39,633,601,633,LINE,.65)
   a.text(39,682,'“娘，我小时候……”',20,BRICK,'k')
   a.text(39,727,'“你抱过我吗？”',20,INK,'k')
   a.text(39,792,'同一只手先抓紧衣袖，最后才松开。',11,SUB)
  a.foot('参考图 / 英文编号.png     ·     下列镜号为用图位置，完整顺序见导演手册     ·     摄影感画面由 AI 生成')
 a.done()
if __name__=='__main__':
 for f in (script,boards,catalog):
  if f.__name__ in sys.argv or len(sys.argv)==1:f()

