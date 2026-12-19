"""剪辑 A25 本轮实录。保留原速，双窗按同一时间轴切换，输出供课堂投影的 1080p 视频。"""
from pathlib import Path
import csv,hashlib,json,os,shutil,sys,subprocess,time
root=Path(__file__).resolve().parents[1]
source=root/'output/playwright/双窗'
temp=root/'临时'
result=root/'成片'
logdir=root/'运行记录/1218/A25'
result.mkdir(exist_ok=True)
os.chdir(temp)
fps=30
data=json.loads((source/'实测.json').read_text(encoding='utf-8'))
manifest=json.loads((logdir/'对时.json').read_text(encoding='utf-8'))
assert manifest['frames']==2369 and len(data['events'])>=29
assert data['events'][-2]['final']==[['00:26',102,'0 / 8']]*2
length=2369/fps
events=json.loads((source/'动作.json').read_text(encoding='utf-8'))
name='四季同行-2.1.0-本机整合版-双人实录'
movie=result/(name+'.mp4')
# Every cut switches between concurrent views, without a change of time.
shots=[(0,'T'),(3.25,'A'),(7.1,'B'),(9.9,'A'),(14.1,'B'),(17.65,'D'),(24.85,'A'),(27.75,'B'),(34.5,'D'),(38.7,'B'),(40.36,'D'),(43.35,'A'),(48.05,'B'),(51.53,'A'),(54.48,'D'),(57.0,'A'),(60.73,'B'),(63.55,'D'),(67.85,'A'),(70.12,'B'),(73.57,'D')]
chapters=[(0,'序','双人实录'),(3.25,'01','选择角色'),(9.9,'02','组队出发'),(22.9,'03','营地整备'),(34.5,'04','协作连招'),(43.35,'05','野外战斗'),(63.55,'06','休整结算')]
captions=[
(0,3.25,'四季同行 · 2.1.0 本机整合版 · 同机双窗实录'),
(3.25,7.10,'房主玩家甲选影猎，负责远程输出。'),
(7.10,9.90,'玩家乙选花医，为队友治疗。'),
(9.90,14.10,'选择「标准征途」，创建双人房间。'),
(14.10,17.65,'队友输入房间码，加入同一局。'),
(17.65,20.70,'两人分别点击「我准备好了」。'),
(20.70,22.95,'双方就绪，房主点击「出发」。'),
(22.95,25.35,'两人在中央营地会合，先备好装备。'),
(25.35,27.75,'玩家乙按 B 进商店，玩家甲这边同步暂停。'),
(27.75,30.10,'切到「夏区 · 寒潮」，找到花医的武器。'),
(30.10,34.50,'花 105 金买下向阳灵杖，关店后查看左上角。'),
(34.50,37.35,'两人一起按 W 离开营地，计时开始。'),
(37.35,40.36,'影猎按 G 标记集合点，花医按 Q 展开花庭。'),
(40.36,43.35,'影猎按 D + Q 穿过花庭，触发「花影回廊」。'),
(43.35,47.40,'花医给队友加护盾，两人按 E 一起进攻。'),
(47.40,51.53,'升级时战斗暂停，两人各选一张强化卡。'),
(51.53,54.48,'选好后，计时和战斗继续。'),
(54.48,57.00,'花医再开花庭，影猎接上影步。'),
(57.00,60.73,'按空格闪避，第二次升级时再选强化。'),
(60.73,63.55,'两人向右移动，继续清理敌群。'),
(63.55,67.85,'房主按 Esc 休整，双方计时停在 00:23。'),
(67.85,70.12,'点击「继续游戏」，两端恢复战斗。'),
(70.12,73.57,'队友打开菜单，主动结束演示局。'),
(73.57,78.9667,'两端结算一致，共击败 102 名敌人。')]
assert all(abs(x[1]-y[0])<.001 for x,y in zip(captions,captions[1:]))
def ac(t):
 hundredths=round(t*100)
 return f'{hundredths//360000}:{hundredths//6000%60:02d}:{hundredths//100%60:02d}.{hundredths%100:02d}'
def sc(t):
 ms=round(t*1000)
 return f'00:{ms//60000:02d}:{ms//1000%60:02d},{ms%1000:03d}'
def material():
 sub=''.join(f'{i+1}\n{sc(x)} --> {sc(y)}\n{text}\n\n' for i,(x,y,text) in enumerate(captions))
 (result/'字幕源').mkdir(exist_ok=True)
 (result/'字幕源'/(name+'.srt')).write_text(sub,encoding='utf-8-sig')
 with (logdir/'镜头表.csv').open('w',encoding='utf-8-sig',newline='') as f:
  w=csv.writer(f);w.writerow(['起','止','镜头'])
  for idx,(x,mode) in enumerate(shots):
   end=shots[idx+1][0] if idx+1<len(shots) else length
   w.writerow([sc(x),sc(end),{'T':'实机选角画面叠片头','A':'房主全屏','B':'队友全屏','D':'双端并列，中心裁切'}[mode]])
header="""[Script Info]
ScriptType: v4.00+
PlayResX: 1920
PlayResY: 1080
ScaledBorderAndShadow: yes
WrapStyle: 2
YCbCr Matrix: TV.709
[V4+ Styles]
Format: Name, Fontname, Fontsize, PrimaryColour, SecondaryColour, OutlineColour, BackColour, Bold, Italic, Underline, StrikeOut, ScaleX, ScaleY, Spacing, Angle, BorderStyle, Outline, Shadow, Alignment, MarginL, MarginR, MarginV, Encoding
Style: Text,Microsoft YaHei,44,&H00F5F8FB,&H00FFFFFF,&H00000000,&H00000000,0,0,0,0,100,100,0,0,1,0,0,5,0,0,0,1
[Events]
Format: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text
"""
dialogs=[]
def dialogue(layer,a,b,body):
 dialogs.append(f'Dialogue: {layer},{ac(a)},{ac(b)},Text,,0,0,0,,{body}')
def colour(rgb):return '&H'+rgb[4:6]+rgb[2:4]+rgb[0:2]+'&'
gold='F3CB86';mint='96DEC5';white='F9F6EF';gray='B5C9C5';base='0C191C';line='36504F';ink='13272A'
def label(t0,t1,x,y,text,size=34,c=white,align=5,bold=False,font='Microsoft YaHei',track=0,extra='',layer=5):
 style=rf'\an{align}\pos({x},{y})\1c{colour(c)}\fn{font}\fs{size}\b{int(bold)}\fsp{track}'+extra
 dialogue(layer,t0,t1,'{'+style+'}'+text)
def vector(t0,t1,x,y,d,c,layer=3,extra=''):
 dialogue(layer,t0,t1,rf'{{\an7\pos({x},{y})\bord0\shad0\p1\1c{colour(c)}'+extra+'}'+d+r'{\p0}')
def rect(t0,t1,x,y,w,h,c,layer=3,extra=''):
 vector(t0,t1,x,y,f'm 0 0 l {w} 0 {w} {h} 0 {h} 0 0',c,layer,extra)
def side(t):
 return [m for at,m in shots if at<=t][-1]
def draw():
 # Title overlays the right side of the moving selection screen.
 z=3.25
 rect(0,z,1214,0,706,1080,base)
 rect(0,z,1214,0,2,1080,gold)
 rect(0,z,1280,274,72,3,gold)
 label(0,z,1280,238,'游 戏 策 划 课 程    /    实 机 演 示',30,mint,4,False,extra=r'\fad(280,130)')
 label(0,z,1265,399,'四季同行',146,gold,4,True,'KaiTi',5,r'\fad(360,140)')
 label(.16,z,1280,534,'影猎与花医的双人协作',46,white,4,True,extra=r'\fad(260,140)')
 rect(0,z,1280,608,518,1,line)
 label(.30,z,1280,683,'2.1.0   ·   本机整合版',34,white,4,False,extra=r'\fad(200,120)')
 label(.38,z,1280,749,'同机双窗实录     /     标准征途',32,gray,4,False,extra=r'\fad(200,120)')
 label(.46,z,1280,818,'2026 年 12 月 18 日',30,gray,4,False,extra=r'\fad(200,120)')
 # Frame, running progress line, chapter, point of view.
 rect(z,length,0,66,1920,2,line)
 rect(z,length,0,968,1920,2,line)
 rect(z,length,0,1074,1920,6,line)
 dialogue(4,z,length,rf'{{\an7\move(-1841,1074,0,1074)\bord0\p1\1c{colour(gold)}}}m 0 0 l 1920 0 1920 6 0 6 0 0{{\p0}}')
 for i,(a,k,title) in enumerate(chapters[1:],1):
  b=chapters[i+1][0] if i+1<len(chapters) else length
  label(a,b,48,1019,k,34,gold,4,True,'Microsoft YaHei',1)
  rect(a,b,109,1002,2,33,line)
  label(a,b,137,1019,title,32,gray,4,False)
 for a,b,text in captions[1:]:
  label(a,b,960,1018,text,48,white,5,True,extra=r'\fad(75,65)')
 for i,(a,mode) in enumerate(shots[1:],1):
  b=shots[i+1][0] if i+1<len(shots) else length
  if mode=='D':
   rect(a,b,954,68,12,900,base,4)
   for x,c,m,n in [(45,gold,'房主','玩家甲  ·  影猎'),(1008,mint,'队友','玩家乙  ·  花医')]:
    rect(a,b,x,18,5,31,c)
    label(a,b,x+24,33,m,32,c,4,True)
    label(a,b,x+122,33,n,31,white,4)
   label(a,b,1876,33,'同机双窗',27,gray,6)
  else:
   label(a,b,43,33,'四季同行',36,gold,4,True,'KaiTi',4)
   rect(a,b,226,21,2,24,line)
   label(a,b,253,34,'2.1.0   本机整合版',27,gray,4)
   left=mode=='A'
   label(a,b,1872,33,'房主视角     玩家甲  ·  影猎' if left else '队友视角     玩家乙  ·  花医',32,gold if left else mint,6,True)
   for x in [78,1842]:
    rect(a,b,x,252,1,221,line)
    vector(a,b,x-5,510,'m 5 0 l 10 9 5 18 0 9 5 0',gold if left else mint)
    rect(a,b,x,564,1,221,line)
 # Mark the recorded pointer clicks only. Keyboard cues follow the actual press timestamps.
 for e in events:
  t,seat,action=e[:3]
  mode=side(t)
  c=gold if seat=='A' else mint
  if action=='click' and mode in (seat,'D'):
   x,y=e[3:5]
   x+=160 if mode!='D' else (-324 if seat=='A' else 642)
   y+=68
   stop=min([t+.48]+[a for a,_ in shots if a>t])
   vector(t-.045,stop,x-21,y-21,'m 21 0 b 33 0 42 9 42 21 42 33 33 42 21 42 9 42 0 33 0 21 0 9 9 0 21 0',c,8,rf'\1a&HFF&\bord3\3c{colour(c)}\fad(0,330)')
 for t,end,s in [(14.7,16.8,'输入房间码'),(25.25,27.4,'B'),(32.49,33.94,'Esc'),(34.63,37.29,'W'),(37.57,38.91,'G'),(39,40.45,'花医  Q'),(40.60,42.72,'影猎  D + Q'),(43.53,44.78,'R  /  E'),(44.79,46.44,'W + 空格'),(51.18,52.45,'1'),(54.53,56.08,'Q'),(56.84,58.44,'A + 空格'),(60.41,61.4,'1'),(63.56,65.18,'Esc')]:
  label(t,end,1866,1019,s,34,gold,6,True,extra=r'\fad(40,120)')
 label(73.57,length,1870,1019,'主动结束   ·   首领 0/8',29,gold,6,True)
 script=header+'\n'.join(dialogs)+'\n'
 Path('captions.ass').write_text(script,encoding='utf-8-sig')
 (logdir/'画面字幕.ass').write_text(script,encoding='utf-8-sig')
def render():
 def when(which):
  times=[]
  for i,(a,m) in enumerate(shots):
   if m!=which:continue
   b=shots[i+1][0] if i+1<len(shots) else length
   times.append(f'gte(t,{a})*lt(t,{b})')
  return '+'.join(times)
 norm='scale=1600:900:in_range=pc:out_range=tv:in_color_matrix=bt601:out_color_matrix=bt709,format=yuv420p,setsar=1'
 graph=f"""[0:v]{norm},split=3[aw][ac][intro];
[1:v]{norm},split=2[bw][bc];
[intro]crop=1090:900:0:0[portraits];
[aw]pad=1920:1080:160:68:color=0x{base}[bg];
[bg][portraits]overlay=124:68:enable='lt(t,3.25)':shortest=1[board];
[board][bw]overlay=160:68:enable='{when('B')}':shortest=1[one];
[ac]crop=954:900:324:0, pad=966:900:0:0:color=0x{base}[left];
[bc]crop=954:900:324:0[right];
[left][right]hstack=inputs=2[pair];
[one][pair]overlay=0:68:enable='{when('D')}':shortest=1,ass=filename=captions.ass,fade=in:st=0:d=0.25,fade=out:st=78.37:d=.58[video];
[2:a]aresample=48000,volume=-4.8dB,asplit=2[t1][t2];
[t1]atrim=0:36.2,asetpts=PTS-STARTPTS,afade=t=in:st=0:d=.65[open];
[3:a]aresample=48000,volume=-9dB,atrim=0:38.8,asetpts=PTS-STARTPTS[combat];
[t2]atrim=37:46,asetpts=PTS-STARTPTS[outro];
[open][combat]acrossfade=d=1.8:c1=qsin:c2=qsin[duet];
[duet][outro]acrossfade=d=1.35:c1=qsin:c2=qsin,atrim=duration={length:.6f},afade=t=out:st=77.2:d=1.7[audio]""".replace('d=.58','d=0.58').replace('d=.65','d=0.65')
 (logdir/'合成滤镜.txt').write_text(graph,encoding='utf-8')
 audio=root/'演示版/source/app/public/music'
 cmd=['ffmpeg','-hide_banner','-nostdin','-loglevel','info','-nostats','-y','-filter_complex_threads','4']
 for s in 'AB':cmd+=['-threads','3','-framerate','30','-f','mjpeg','-i',s+'30.mjpg']
 cmd+=['-i',str(audio/'town.mp3'),'-i',str(audio/'battle.ogg'),'-filter_complex',graph,'-map','[video]','-map','[audio]','-map_metadata','-1','-t',str(length),'-c:v','libx264','-preset','veryfast','-threads','8','-crf','16','-g','60','-pix_fmt','yuv420p','-profile:v','high','-level','4.1','-color_primaries','bt709','-color_trc','bt709','-colorspace','bt709','-c:a','aac','-b:a','192k','-ar','48000','-metadata','title=四季同行 · 2.1.0 本机整合版 · 双人实录','-metadata','comment=2026-12-18 / 同机双窗标准局 / Town Theme RPG by cynicmusic / Fairy Battles by MintoDog','-metadata:s:a:0','language=zho','-movflags','+faststart','final.mp4']
 with (logdir/'合成.log').open('wb') as f:
  p=subprocess.run(cmd,stdout=f,stderr=f)
 if p.returncode:
  print((logdir/'合成.log').read_text(encoding='utf-8',errors='replace')[-1500:])
  raise SystemExit(p.returncode)
 if movie.exists():
  bk=root/'备份-修改前'/time.strftime('成片-%H%M%S')
  bk.mkdir();shutil.copy2(movie,bk/movie.name)
  (bk/'SHA256.txt').write_text(hashlib.sha256(movie.read_bytes()).hexdigest()+'  '+movie.name,encoding='utf8')
 Path('final.mp4').replace(movie)
 print(movie, movie.stat().st_size,'bytes')
if __name__=='__main__':
 material()
 draw()
 render()
