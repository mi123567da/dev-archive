"""离线复验。按原图快照核对像素产物。默认重跑逻辑和解码，不覆盖取景文件。"""
from pathlib import Path
import csv,json,subprocess,sys,os,hashlib,traceback,re,datetime
from html.parser import HTMLParser
root=Path(__file__).resolve().parent
sys.path.insert(0,str(root))
from 离屏 import isolate,W,G
from 还原 import verify,check,digest,backup
from 测绘 import table,main,write
isolate()
os.chdir(root)
console=Path(r'godot.exe')
out=W/'复验.log'
record=[]
def log(*args):
 line=' '.join(map(str,args)); print(line,flush=True);record.append(line)
def run(args,need=(),save=None,timeout=140):
 p=subprocess.run(args,cwd=root,stdout=subprocess.PIPE,stderr=subprocess.STDOUT,encoding='utf-8',errors='replace',timeout=timeout)
 line=p.stdout
 if save:write(W/save,line)
 check(p.returncode==0 and not any(v in line for v in ['WARNING:', 'ERROR:', 'SCRIPT ERROR','Leaked instance','FAIL:']) and all(t in line for t in need),line[-1800:])
 return line
def godot(name,script,match,limit):
 text=run([console,'--headless','--path',G,'--log-file',W/(name+'.log'),'--fixed-fps','60','--quit-after',str(limit),'--script','res://'+script],match,name+'-终端.log')
 log(name,text.strip().splitlines()[-1])
class Links(HTMLParser):
 def __init__(self):
  super().__init__();self.target=[];self.ids=set()
 def handle_starttag(self,tag,attrs):
  for name,value in attrs:
   if name in ('href','src','poster'): self.target.append(value)
   if name=='id': self.ids.add(value)
def audit():
 pages={}
 for page in (root/'看样.html',W/'P20/逐室接缝.html',W/'P06/结构图.html'):
  txt=page.read_text(encoding='utf-8')
  links=Links(); links.feed(txt);pages[page]=links
  for js in re.findall(r'<script>(.*?)</script>',txt,flags=re.S):
   subprocess.run(['node','--check','-'],input=js.encode('utf-8'),check=True)
 n=0
 for page,links in pages.items():
  for u in links.target:
   filename,mark,frag=u.partition('#')
   file=(page.parent/filename).resolve() if filename else page
   check(file.is_relative_to(root) and file.is_file(),str(file))
   if frag:check(frag in pages[file].ids,u)
   n+=1
 rows=table(root/'结果.csv')
 check([row['编号'] for row in rows]==['P06','P19','P20'] and list(rows[0])==['编号','状态','证据','下一步'],'结果格式')
 entries=[Path(x) for row in rows for x in row['证据'].split('|')]
 for x in entries:check(x.is_absolute() and '..' not in x.parts and x.resolve().is_relative_to(root) and x.is_file() and x.stat().st_size,str(x))
 log('HTML/JS_OK',n,'links, anchors and media | CSV_OK',len(entries),'paths')
def verify_data():
 meta=json.loads((W/'实测.json').read_text(encoding='utf-8'))
 check((meta['platforms'],meta['b'],meta['errors'],meta['checks'],meta['gate']['mask_hits'],meta['margin'])==(104,41,0,310,0,68),'样本统计')
 files=[('P06/房间索引',17),('P06/台面边缘',104),('P06/门洞净宽',71),('P06/乙案物理',41),('P06/旧图脚点',44),('P19/站位实测',15),('P19/分层/取样',9),('P20/相邻查重',17),('P20/图层实测',17),('P20/双端/脚点',44)]
 for file,n in files:check(len(table(W/(file+'.csv')))==n,file)
 sides=table(W/'P20/双端/脚点.csv')
 a={(x['本室'],x['原图对室'],x['脚X'],x['脚Y'],x['站面']) for x in sides}
 b={(x['室ID'],x['入室来源'],x['脚X'],x['脚Y'],x['实际站面']) for x in table(W/'P06/旧图脚点.csv')}
 check(a==b and len(a)==44,'双端原图脚点')
 layers=table(W/'P19/分层/取样.csv')
 check(sum(int(d['角色实心像素']) for d in layers)==6618 and all(int(d['合成后异常像素'])==0 and int(d['轮廓底Y'])<575 and int(d['锤击数'])==(d['状态']=='strike') for d in layers),'分层')
 for path in ['基线取景','候选取景','P19/遮挡','P20/接缝取景','P20/实景1280','P20/实景960']:
  text=(W/(path+'.log')).read_text(encoding='utf-8')
  check('RENDER_OK' in text and 'ERROR:' not in text,path)
 log('DATA_OK 104 tops, 41 proposal positions, 44 end views, 9 masks / 6618 samples')
 for width,height in ((1280,720),(960,540)):
  v=W/f'P20/滚动{width}.mp4'
  trace=W/f'P20/连续/{width}.csv'
  check(trace.read_bytes()==(W/'P20/连续/无头.csv').read_bytes() and len(table(trace))==636,str(trace))
  info=json.loads(run(['ffprobe','-v','error','-count_frames','-select_streams','v:0','-show_entries','stream=nb_read_frames,width,height,avg_frame_rate,duration','-of','json',v]))['streams'][0]
  check((info['width'],info['height'],info['nb_read_frames'],info['avg_frame_rate'],float(info['duration']))==(width,height,'212','20/1',10.6),info)
  run(['ffmpeg','-v','error','-nostdin','-xerror','-threads','2','-i',v,'-f','null','-'])
  log('VIDEO_OK',width,height,'212 frames @ 20 fps | 636 steps same SHA-256')
 manifest=json.loads((W/'取景哈希.json').read_text(encoding='utf-8'))
 check(len(manifest)==528,len(manifest))
 for name,h in manifest.items():check((W/name).resolve().is_relative_to(W) and digest(W/name)==h,name)
 log('EVIDENCE_SHA_OK',len(manifest),'rendered images and videos')
def execute():
 log(datetime.datetime.now().astimezone().isoformat(timespec='seconds'),'| local checks')
 verify()
 log('BACKUP_OK 2729 files, SHA-256 + CRC')
 source=Path(r'inputs/game')
 manifest=json.loads((backup/'sha256.json').read_text(encoding='utf-8-sig'))
 diff=[]; count=0
 for name,h in manifest.items():
  if not name.startswith('game/'):continue
  path=source.parent/name
  check(path.resolve().is_relative_to(source) and digest(path)==h,'来源在备份后有变化 '+name)
  candidate=root/name
  if not candidate.is_file() or digest(candidate)!=h: diff.append(name)
  count+=1
 check(count==2729,'原件清单')
 log('SOURCE_OK',count,'original hashes. Changed in copy',len(diff),','.join(diff))
 main()
 for target,switch in [('fern',[]),('forge',['-Forge'])]:
  run(['pwsh','-NoProfile','-ExecutionPolicy','Bypass','-File',root/'试走.ps1','-Check',*switch],['TRAIL_READY '+target,'TRAIL_CLOSED'],'试走-'+target+'-终端.log')
  log('SMOKE_OK',target,'start / close')
 godot('快捷键','lab/keys.gd',['KEYS checks=24 failures=0'],1400)
 godot('实测','lab/check.gd',['LAB_COUNTS checks=310 failures=0'],1600)
 godot('P19/全章','tests/story_v2/chapter_playthrough_test.gd',['CHAPTER_PLAYTHROUGH_COUNTS checks=28 failures=0 walked=6441.5'],4200)
 godot('P20/轨迹','lab/motion.gd',['MOTION 无头 steps=636 frames=212 failures=0','MOTION_OK'],1800)
 verify_data()
 audit()
 log('ALL_OK')
if __name__=='__main__':
 try:execute()
 except BaseException:
  log(traceback.format_exc())
  raise
 finally:write(out,'\n'.join(record)+'\n')

