"""Direct vector exposures -> resvg -> ffmpeg. Each shot is resumable."""
import sys,os,subprocess as sp,shutil,time,math,json,hashlib,threading,traceback
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
from ink import *
import argparse
def source(sh,t):
 D.set(sh,t)
 if D.a in ('bar','retreat','shadow','years','ack','shame','approach','block','brother','decree','account','tremble'):
  from doors import set_door,door_hand
  return door_hand() if D.a=='tremble' else set_door()
 from scenes import draw
 return draw()
def frame(sh,t):
 body=source(sh,t)
 if sh['act']=='push':body+=full('05090f',D.z(8.05,9.87))
 if sh['act']=='mount':body+=full('05090f',1-D.z(.03,1.26))
 return svg(body).replace('\n',' ')
def run(ident,w,fps,name='rushes',cpu=False):
 try:
  import psutil
  psutil.Process().nice(psutil.BELOW_NORMAL_PRIORITY_CLASS)
 except Exception:pass
 target=WD/name;target.mkdir(exist_ok=True)
 sh=next(q for q in SHOTS if ident in [q['id'],q['act']])
 k=sh['id']+'-'+sh['act'];final=target/(k+'.mp4');temp=target/(k+'.part.mp4')
 h=round(w*9/16)
 if final.is_file() and '--force' not in sys.argv:return
 nframes=sh['dur']*fps
 tools=['node',str(WD/('shoot.js' if '--resvg' in sys.argv else 'skia.js')),str(w)]
 mpv=os.getenv('PISHAN_NVENC_FFMPEG','')
 hw=bool(not cpu and mpv and Path(mpv).is_file())
 enc=[mpv if hw else 'ffmpeg','-loglevel','error','-nostdin','-y','-f','rawvideo','-pix_fmt','rgba','-s',f'{w}x{h}','-r',str(fps),'-i','pipe:0','-filter_threads','2','-vf','format=yuv420p','-an']
 if hw:enc+=['-c:v','h264_nvenc','-preset','p4','-rc','vbr','-cq','16','-b:v','0','-g',str(fps*2),'-bf','0']
 else:enc+=['-c:v','libx264','-threads','3','-preset','veryfast','-crf','15','-g',str(fps*2),'-bf','0']
 enc+=['-video_track_timescale','24000','-movflags','+faststart',str(temp)]
 start=time.time()
 with open(target/(k+'.log'),'w',encoding='utf8') as log:
  shot=sp.Popen(tools,stdout=sp.PIPE,stdin=sp.PIPE,stderr=log,bufsize=1024*4096,cwd=WD)
  vid=sp.Popen(enc,stdin=shot.stdout,stdout=sp.DEVNULL,stderr=log,cwd=WD)
  shot.stdout.close()
  try:
   for i in range(nframes):
    data=frame(sh,(i+.5)/fps).encode('utf8')+b'\n'
    shot.stdin.write(data)
    if (i+1)%fps==0:
     shot.stdin.flush()
     print(k,(i+1)//fps,'/',sh['dur'],'s',round(time.time()-start,2),file=log,flush=True)
   shot.stdin.close();ret=shot.wait(timeout=420);ret2=vid.wait(timeout=120)
   if ret or ret2:raise ValueError((ret,ret2))
  except BaseException as er:
   if shot.poll() is None:shot.terminate()
   if vid.poll() is None:vid.terminate()
   traceback.print_exc(file=log);raise
 o=json.loads(sp.check_output(['ffprobe','-v','error','-select_streams','v:0','-show_entries','stream=nb_frames,duration,width,height','-of','json',str(temp)],text=True))['streams'][0]
 assert int(o['nb_frames'])==nframes and abs(float(o['duration'])-sh['dur'])<.01 and o['width']==w and o['height']==h,(k,o)
 temp.replace(final)
 print(k,nframes,round(time.time()-start,1),'s',flush=True)
if __name__=='__main__':
 p=argparse.ArgumentParser();p.add_argument('ids',nargs='*');p.add_argument('-w',type=int,default=1920);p.add_argument('-r',type=int,default=12)
 p.add_argument('--resvg',action='store_true');p.add_argument('-o',default='rushes');p.add_argument('--cpu',action='store_true');p.add_argument('--force',action='store_true');p.add_argument('-j',type=int,default=1)
 a=p.parse_args()
 ids=[s['id'] for s in SHOTS if not a.ids or any(q in (s['act'],s['id'],str(s['ch'])) for q in a.ids)]
 if a.j==1:
  for ident in ids:run(ident,a.w,a.r,a.o,a.cpu)
 else:
  from concurrent.futures import ProcessPoolExecutor
  import itertools
  with ProcessPoolExecutor(a.j) as jobs:list(jobs.map(run,ids,itertools.repeat(a.w),itertools.repeat(a.r),itertools.repeat(a.o),itertools.repeat(a.cpu)))
