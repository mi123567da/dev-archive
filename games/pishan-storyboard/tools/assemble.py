"""Conform the 19 chapters onto one continuous picture and one sample-accurate soundtrack."""
from ink import *
from pathlib import Path
import subprocess as sp,re,shutil,sys,hashlib,argparse,os,io,time,subprocess,concurrent.futures as cf
from PIL import Image,ImageFilter
A=WD/'edit';B=OUT/'分章';A.mkdir(exist_ok=True);B.mkdir(exist_ok=True)
MIX=WD/'混音'
AV='ffmpeg'
TITLE='劈山'
credit='中文合成对白 · 配乐《门里有灯》。古琴 GuqinSonGest / Han Han (2025) · 剪裁、调音、编配 · CC BY 4.0 https://creativecommons.org/licenses/by/4.0/ · https://doi.org/10.5281/zenodo.14962054 · 其余详见随片声音署名。'
def probe(f):
 return json.loads(sp.check_output(['ffprobe','-v','error','-show_streams','-show_format','-show_chapters','-of','json',str(f)],encoding='utf8'))
def cmd(line,log,overwrite=True):
 start=time.time()
 with (A/(log+'.log')).open('wb') as fp:
  base=[AV,'-nostdin','-loglevel','warning','-hide_banner','-y']
  result=sp.run([str(z) for z in base+line],stdout=sp.DEVNULL,stderr=fp,cwd=A)
 if result.returncode:
  print((A/(log+'.log')).read_text(encoding='utf8',errors='replace')[-1050:],flush=True);raise RuntimeError(log)
 print(log,round(time.time()-start,1),'s',flush=True)
def joinlist(inp,k):
 p=A/(k+'.ffconcat');p.write_text('ffconcat version 1.0\n'+''.join("file '"+str(Path(os.path.relpath(f,A)).as_posix())+"'\n" for f in inp),encoding='utf8');return p
def rush(sh):
 return WD/'rushes'/(sh['id']+'-'+sh['act']+'.mp4')
def header(title,chapters=None):
 s=';FFMETADATA1\ntitle='+title+'\nartist=劈山 · 动态分镜\ncomment='+credit+'\n'
 if chapters:
  for c in chapters:
   s+=f"[CHAPTER]\nTIMEBASE=1/1000\nSTART={c['start']*1000}\nEND={(c['start']+c['dur'])*1000}\ntitle={c['ch']:02d}　{c['title']}\n"
 return s
def logo():
 sys.path.insert(0,str(WD/'.deps'))
 import resvg_py
 f=WD/'导演台'/'build.py'
 txt=f.read_text(encoding='utf8')
 body='<svg xmlns="http://www.w3.org/2000/svg" '+txt.split('<svg id="inkTitle" ')[1].split('</svg>')[0]+'</svg>'
 body=body.replace('currentColor','#ffebc8')
 (A/'title.svg').write_text(body,encoding='utf8')
 src=resvg_py.svg_to_bytes(svg_string=body,skip_system_fonts=True,width=1278)
 picture=Image.open(io.BytesIO(src)).convert('RGBA')
 picture.thumbnail((474,258),Image.Resampling.LANCZOS)
 z=Image.new('RGBA',(554,320),(0,0,0,0))
 shade=Image.new('RGBA',picture.size,'#081019');shade.putalpha(picture.getchannel('A').point(lambda x:x*.53));z.alpha_composite(shade,(44,50));z=z.filter(ImageFilter.GaussianBlur(7));z.alpha_composite(picture,(42,44))
 z.save(A/'title.png')
def ar(t):
 cs=int(round(t*100));return f'{cs//360000:d}:{cs//6000%60:02d}:{cs//100%60:02d}.{cs%100:02d}'
def sr(t):
 t=t.replace(',','.');hh,mm,ss=t.split(':');return int(hh)*3600+int(mm)*60+float(ss)
def read_srt(p):
 txt=p.read_text(encoding='utf-8-sig').strip()
 if not txt:return []
 out=[]
 for b in re.split(r'\n\s*\n',txt):
  ll=b.splitlines();tt=ll[1].split(' --> ')
  out.append((sr(tt[0]),sr(tt[1]),ll[2:]))
 return out
def ass(lines,sz=57,padding=61):
 head=f"""[Script Info]
Title: 劈山
ScriptType: v4.00+
WrapStyle: 2
ScaledBorderAndShadow: yes
YCbCr Matrix: TV.601
PlayResX: 1920
PlayResY: 1080

[V4+ Styles]
Format: Name, Fontname, Fontsize, PrimaryColour, SecondaryColour, OutlineColour, BackColour, Bold, Italic, Underline, StrikeOut, ScaleX, ScaleY, Spacing, Angle, BorderStyle, Outline, Shadow, Alignment, MarginL, MarginR, MarginV, Encoding
Style: Talk,Microsoft YaHei,{sz},&H00EFFFFF,&H000000FF,&H40100D09,&H78080402,0,0,0,0,100,100,1.8,0,1,2.4,2.6,2,90,90,{padding},1

[Events]
Format: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text
"""
 for t0,t1,ll in lines:
  caption=''.join(ll) if sum(map(len,ll))<=21 else r'\N'.join(ll)
  head+='Dialogue: 0,'+ar(t0)+','+ar(t1)+r',Talk,,0,0,0,,{\fad(62,87)\blur0.38}'+caption+'\n'
 return head
def good(f,dur,fps=24,ac=True,w=1920):
 result=probe(f)
 v=next(x for x in result['streams'] if x['codec_type']=='video')
 assert (int(v['nb_frames'])==int(fps*dur) and abs(float(v['duration'])-dur)<.002 and v['width']==w and v['height']==int(w*9/16)),(str(f),v['nb_frames'],dur)
 if ac:
  a=next(x for x in result['streams'] if x['codec_type']=='audio')
  assert abs(float(a['duration'])-dur)<.025 and a['channels']==2 and int(a['sample_rate'])==48000,(str(f),a['duration'],dur)
 return result
def vidopts():
 return ['-c:v','libx264','-pix_fmt','yuv420p','-preset','medium','-threads','6','-crf','16.5','-profile:v','high','-g','96','-keyint_min','24','-bf','3','-video_track_timescale','24000','-colorspace','smpte170m','-color_trc','bt709','-color_primaries','bt709']
def soundopts():
 return ['-c:a','aac','-b:a','256k','-ar','48000','-ac','2','-metadata:s:a:0','language=zho']
def write_chapter(c):
 n=c['ch'];k=f'{n:02d}';dur=c['dur'];label='ch'+k;dst=B/(k+'.mp4');tmp=A/(k+'.partial.mp4')
 clips=[rush(s) for s in SHOTS if s['ch']==n]
 lst=joinlist(clips,label)
 sub=read_srt(MIX/'字幕'/(k+'.srt'))
 subfile=A/(k+'.ass');subfile.write_text(ass(sub),encoding='utf-8-sig')
 inp=['-filter_complex_threads','2','-threads','3','-f','concat','-safe','0','-i',lst,'-i',MIX/'wav'/(k+'.wav')]
 if n==1:
  logo()
  inp+=['-loop','1','-t','6.61','-framerate','24','-i','title.png']
  graph='[0:v]fps=24[base];[2:v]format=rgba,fade=in:st=1.68:d=1.02:alpha=1,fade=out:st=5.24:d=1.05:alpha=1[t];[base][t]overlay=x=154:y=270:eof_action=pass,format=yuv420p'
 else:graph='[0:v]fps=24,format=yuv420p'
 if sub:graph+=',ass='+subfile.name
 graph+='[out]'
 line=inp+['-filter_complex',graph,'-map','[out]','-map','1:a:0','-map_metadata','-1','-metadata','title=劈山 · '+k+'　'+c['title'],'-metadata','comment='+credit,'-t',str(dur)]+vidopts()+soundopts()+['-movflags','+faststart',tmp]
 cmd(line,label);good(tmp,dur);tmp.replace(dst)
def master(clean=False):
 dur=STORY['duration']
 if clean:
  name='净画';files=[rush(s) for s in SHOTS];dst=A/'净画.mp4'
 else:
  name='master';files=[B/(f"{c['ch']:02d}.mp4") for c in STORY['chapters']];dst=OUT/'劈山.mp4'
 if not clean:
  # Strip primed AAC from chapter inputs before concat computes each stream epoch.
  def bare(p):
   dest=A/('v'+p.name);cmd(['-i',p,'-map','0:v:0','-c:v','copy','-an','-map_chapters','-1','-video_track_timescale','24000',dest],'v'+p.stem)
   return dest
  with cf.ThreadPoolExecutor(2) as jobs:files=list(jobs.map(bare,files))
 lst=joinlist(files,name)
 meta=A/(name+'.ffmeta');meta.write_text(header('劈山' if not clean else '劈山　无字画面',STORY['chapters']),encoding='utf8')
 tmp=A/(name+'.partial.mp4')
 ins=['-f','concat','-safe','0','-i',lst,'-i',MIX/'全片.wav','-i',meta,'-map','0:v:0','-map','1:a:0','-map_metadata','2','-map_chapters','2','-c:v','copy','-video_track_timescale','24000']
 cmd(ins+soundopts()+['-movflags','+faststart',tmp],name)
 info=good(tmp,dur,12 if clean else 24)
 assert all(float(s['start_time'])==0.0 for s in info['streams']) and float(info['format']['duration'])==dur
 assert len(info['chapters'])==19 and all(abs(float(d['start_time'])-c['start'])<.005 for d,c in zip(info['chapters'],STORY['chapters']))
 tmp.replace(dst)
if __name__=='__main__':
 parser=argparse.ArgumentParser();parser.add_argument('num',type=int,nargs='*');parser.add_argument('--master',action='store_true');parser.add_argument('--clean',action='store_true');parser.add_argument('-j',type=int,default=2)
 args=parser.parse_args()
 try:
  import psutil
  psutil.Process().nice(psutil.BELOW_NORMAL_PRIORITY_CLASS)
 except Exception:pass
 if args.num:
  with cf.ThreadPoolExecutor(args.j) as ex:list(ex.map(write_chapter,[c for c in STORY['chapters'] if c['ch'] in args.num or 0 in args.num]))
 if args.master:master()
 if args.clean:master(True)

