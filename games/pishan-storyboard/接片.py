"""《劈山》离线接片。只读素材，输出新文件。Python 3.10+，FFmpeg、FFprobe。"""
from pathlib import Path
import argparse, subprocess as sp, json, shutil, sys, math, tempfile, time, os, datetime, re
HERE=Path(__file__).resolve().parent
CUT=HERE/'制作'
DATA=json.loads((CUT/'story.json').read_text(encoding='utf8'))
S=DATA['shots'];D={s['id']:s for s in S};C=DATA['chapters']
def tool(name,*args,where=None,read=False):
 cmd=[name]+[str(a) for a in args]
 return sp.run(cmd,check=True,cwd=where,stdin=sp.DEVNULL,stdout=sp.PIPE if read else sp.DEVNULL).stdout
def run(*args,where=None):tool('ffmpeg','-hide_banner','-v','error','-xerror','-nostdin','-n',*args,where=where)
def progress(args,where,dur):
 cmd=['ffmpeg','-hide_banner','-nostdin','-nostats','-loglevel','error','-xerror','-n','-progress','pipe:1']+list(map(str,args))
 with sp.Popen(cmd,cwd=where,stdin=sp.DEVNULL,stdout=sp.PIPE,text=True,encoding='ascii',errors='replace')as child:
  last=-1
  for line in child.stdout:
   if line.startswith('out_time_us='):
    try:x=min(100,int(line.split('=')[1])/10000/dur)
    except ValueError:continue
    flag=int(x//5)
    if flag>last:
     print('合成进度　'+str(flag*5)+'%',flush=True);last=flag
  status=child.wait()
  if status:raise sp.CalledProcessError(status,cmd)
def info(path):
 d=json.loads(tool('ffprobe','-v','error','-of','json','-show_streams','-show_format','-show_chapters',path,read=True).decode('utf8'))
 v=next((s for s in d['streams']if s['codec_type']=='video'),None)
 if not v:raise ValueError('没有画面　'+path.name)
 return d,v,float(v.get('duration',d['format'].get('duration',0)))
def check(condition,reason):
 if not condition:raise ValueError(reason)
def find(directory,useflow):
 picked={}
 if useflow:
  for k in ['0205','1903']:picked[k]=HERE/'试拍'/(k+'.mp4')
 if directory.is_dir():
  seen=set()
  for p in sorted(directory.iterdir()):
   if not p.is_file()or p.suffix.lower() not in {'.mp4','.mov','.webm','.mkv'}:continue
   k=p.stem.lower()
   check(k in D or k in ['1502a','1502b'],'文件名要用四位镜号　'+p.name)
   check(k not in seen,'同一镜有两份素材　'+k)
   seen.add(k);picked[k]=p
 check(('1502a'in picked)==('1502b'in picked),'1502a 和 1502b 应同时存在。')
 check('1502' not in picked or '1502a' not in picked,'1502 整镜和分拍版请只留一种。')
 return picked
def plan(opt):
 source=opt.source.resolve()
 picked=find(source,opt.flow)
 if opt.source!=HERE/'新镜头':check(opt.source.is_dir(),'素材目录不存在。')
 if opt.chapter is not None:check(1<=opt.chapter<=len(C),'章节范围为 1 至 19。')
 check(len(S)==126 and C[-1]['start']+C[-1]['dur']==924,'此工具供本片 126 镜原版时间轴使用。')
 check((HERE/'无字幕版.mp4').is_file(),'缺少无字幕版.mp4，请先完整解压。')
 check((HERE/'声音/全片.wav').is_file(),'缺少声音/全片.wav。')
 for name in ['ffmpeg','ffprobe']:check(shutil.which(name),'缺少 '+name+'，需要先将程序加入 PATH。')
 ch=[x for x in C if not opt.chapter or x['ch']==opt.chapter]
 loc={c['ch']for c in ch};start=ch[0]['start'];dur=sum(x['dur']for x in ch)
 orders=[]
 for j,s in enumerate(S):
  if s['ch'] not in loc:continue
  key=s['id'];clips=[('1502a',149),('1502b',91)]if key=='1502'and'1502a'in picked else[(key,24*s['dur'])]
  for k,n in clips:
   f=picked.get(k);hold=False;fade=False
   if f:
    m,v,d=info(f);check(int(v['width'])>0 and int(v['height'])>0,'素材没有可识别的尺寸　'+f.name)
    rot=next((int(t.get('rotation',0)) for t in v.get('side_data_list',[]) if 'rotation' in t),0)
    ratio=int(v['width'])/int(v['height'])
    if rot%180:ratio=1/ratio
    if abs(ratio-16/9)>.015:print('提示　'+k+' 不是 16∶9 横幅，自动留黑边以保留完整画面。')
    need=n/24
    if d+1/24<need:
     check(k in ('1914','1905')and d>=8-1/24,'素材短于镜长　'+k+'　需要 '+str(round(need,3))+' 秒')
     hold=True;fade=k=='1914'
    print(f'{k}　{f.name}　原长 {d:.3f} 秒，接入 {n} 帧'+('，末帧延长并淡黑'if fade else'，末帧留一拍'if hold else''))
   orders.append((j,k,n,f,hold,fade))
 check(sum(q[2]for q in orders)==dur*24,'镜头时长合计与章节不符。')
 return orders,start,dur,ch
def norm(src,dst,frames,hold,fade):
 filt='setpts=PTS-STARTPTS,fps=24:round=near,scale=1920:1080:force_original_aspect_ratio=decrease:force_divisible_by=2:flags=lanczos,pad=1920:1080:(ow-iw)/2:(oh-ih)/2:color=black,setsar=1,format=yuv420p'
 filt+=',tpad=stop_mode=clone:stop_duration='+('2.1' if hold else '0.08')
 if fade:filt+=',fade=t=out:st=8:d=1.92'
 run('-threads','3','-i',src,'-map','0:v:0','-an','-sn','-dn','-vf',filt,'-map_chapters','-1','-frames:v',frames,'-c:v','libx264','-threads','4','-crf','14','-preset','veryfast','-bf','0','-g','48','-video_track_timescale','24000',dst)
 m,v,d=info(dst)
 check(int(v['nb_frames'])==frames and float(v['start_time'])==0 and abs(d-frames/24)<.001,'转制结果时长异常　'+dst.name)
def work(opt):
 orders,start,dur,chapters=plan(opt)
 labels=[z[1]for z in orders if z[3]]
 print(f'本次 {len(labels)} 条新素材。输出 {dur} 秒，1920 × 1080，24 帧。',flush=True)
 if opt.check:
  print('检查完成。'+(''if labels else'这个范围还没有可替换的新素材。'))
  return
 if not labels and not opt.base:raise ValueError('没有找到本段的新镜头。试接两道门可用 --flow。要重出原版可用 --base。')
 stamp=datetime.datetime.now().strftime('%Y%m%d-%H%M%S-%f')
 folder=opt.output;folder.mkdir(exist_ok=True,parents=True)
 file=folder/('劈山-'+(f'第{opt.chapter:02d}章-'if opt.chapter else '')+stamp+'.mp4')
 with tempfile.TemporaryDirectory(prefix='接片-',dir=folder)as path:
  t=Path(path)
  # 保留无字幕原片的帧。每个剪点都是独立关键帧。
  print('正在按镜号拆取原画。',flush=True)
  run('-i',HERE/'无字幕版.mp4','-map','0:v:0','-c:v','copy','-map_chapters','-1','-an','-reset_timestamps','1','-segment_times',','.join(str(x['start'])for x in S[1:]),'-segment_format_options','video_track_timescale=24000','-f','segment',t/'%03d.mp4')
  check(len(list(t.glob('*.mp4')))==len(S),'原画剪点被改动，无法逐镜接片。')
  listing=['ffconcat version 1.0']
  for j,k,n,f,hold,fade in orders:
   if not f:name=f'{j:03d}.mp4'
   else:
    print('转换　'+k,flush=True)
    name='new'+k+'.mp4';norm(f,t/name,n,hold,fade)
   listing+=["file '"+name+"'",'duration '+format(n/24,'.9f')]
  (t/'seq.ffconcat').write_text('\n'.join(listing)+'\n',encoding='ascii')
  metadata=';FFMETADATA1\ntitle=劈山 · 接片\nartist=劈山 · 动态分镜\ncomment='+ (CUT/'致谢.txt').read_text(encoding='utf-8-sig').strip().replace('\n',' ')+'\n'
  for x in chapters:
   a=(x['start']-start)*1000;b=a+x['dur']*1000
   metadata+=f"[CHAPTER]\nTIMEBASE=1/1000\nSTART={a}\nEND={b}\ntitle={x['ch']:02d}　{x['title']}\n"
  (t/'chapters.ffmeta').write_text(metadata,encoding='utf8')
  key='全片'if not opt.chapter else f'{opt.chapter:02d}'
  has_sub=not opt.clean and (CUT/'字幕'/(key+'.ass')).stat().st_size>0
  if has_sub:shutil.copyfile(CUT/'字幕'/(key+'.ass'),t/'text.ass')
  # 统一了像素格式和分辨率。避免色彩标签改变时重建滤镜，丢掉剪点前的待输出帧。
  args=['-filter_complex_threads','2','-threads','4','-reinit_filter','0','-f','concat','-safe','1','-i','seq.ffconcat','-ss',start,'-t',dur,'-i',HERE/'声音/全片.wav','-i','chapters.ffmeta']
  part=t/'result.mp4'
  graph='[0:v]fps=24,setsar=1,format=yuv420p'
  if not opt.clean and not start:
   args+=['-loop','1','-t','6.61','-framerate','24','-i',CUT/'题字.png']
   graph+='[b];[3:v]format=rgba,fade=in:st=1.68:d=1.02:alpha=1,fade=out:st=5.24:d=1.05:alpha=1[logo];[b][logo]overlay=x=154:y=270:eof_action=pass,format=yuv420p'
  if has_sub:graph+=',ass=text.ass'
  args+=['-filter_complex',graph+'[r]','-map','[r]','-map','1:a:0','-map_chapters',2,'-map_metadata',2,'-c:v','libx264','-threads',6,'-crf','16.5','-profile:v','high','-g','96','-bf','3','-preset','veryfast','-colorspace','smpte170m','-color_trc','bt709','-color_primaries','bt709','-video_track_timescale','24000','-c:a','aac','-b:a','256k','-ar','48000','-metadata:s:a:0','language=zho','-t',dur,'-movflags','faststart',part]
  print('合成正片。画面按原长切回，使用本片连续混音。',flush=True)
  progress(args,t,dur)
  meta,v,d=info(part);aa=next(s for s in meta['streams']if s['codec_type']=='audio')
  print('画面',d,'秒',v['nb_frames'],'帧，声音',aa['duration'],'秒，章节',len(meta['chapters']),flush=True)
  check(abs(d-dur)<.001 and int(v['nb_frames'])==24*dur and abs(float(aa['duration'])-dur)<.001 and len(meta['chapters'])==len(chapters),'合成长度、声轨或章节不符。')
  check(all(float(x['start_time'])==0 for x in [v,aa]),'起点不一致。')
  check(not file.exists(),'输出文件同名，请重新运行。')
  part.rename(file)
 listing=['《劈山》接片记录','起点 '+str(start)+' 秒，时长 '+str(dur)+' 秒。','原声由本片混音接管。','']+[k+'　'+(f.name if f else'原画')+'　'+str(n)+' 帧'for j,k,n,f,hold,fade in orders]
 file.with_suffix('.txt').write_text('\n'.join(listing),encoding='utf-8-sig')
 print('完成　'+str(file))
if __name__=='__main__':
 cli=argparse.ArgumentParser(description=__doc__)
 cli.add_argument('--source',type=lambda x:Path(x).resolve(),default=HERE/'新镜头',help='新素材目录')
 cli.add_argument('--output',type=lambda x:Path(x).resolve(),default=HERE/'输出',help='输出目录')
 cli.add_argument('--flow',action='store_true',help='填入已经拍好的两道门。有同名自备素材时优先用自备素材。')
 cli.add_argument('--clean',action='store_true',help='移除片名和字幕')
 cli.add_argument('--chapter',type=int,help='只出指定章节')
 cli.add_argument('--check',action='store_true',help='检查素材，不渲染')
 cli.add_argument('--base',action='store_true',help='允许在没有替换素材时重出原版')
 try:work(cli.parse_args())
 except (ValueError,OSError,sp.CalledProcessError)as exc:print('未交片　'+str(exc),file=sys.stderr);sys.exit(1)

