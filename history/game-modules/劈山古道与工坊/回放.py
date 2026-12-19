from pathlib import Path
import subprocess,json,sys,csv,os
R=Path(__file__).resolve().parent
sys.path.insert(0,str(R))
from 离屏 import render,W,isolate
def motion():
 isolate()
 for width,height in ((1280,720),(960,540)):
  render('res://lab/motion.gd','P20/实景'+str(width),size=f'{width}x{height}',limit=165)
  seq=W/'P20/连续'
  video=W/f'P20/滚动{width}.mp4'
  with (seq/f'{width}.csv').open(encoding='utf-8-sig',newline='') as f: rows=list(csv.reader(f))[1:]
  with (seq/'无头.csv').open(encoding='utf-8-sig',newline='') as f: check=list(csv.reader(f))[1:]
  assert len(rows)==len(check)==636
  assert all(a[:8]+a[10:11]+a[13:]==b[:8]+b[10:11]+b[13:] for a,b in zip(rows,check))
  assert len(list((seq/str(width)).glob('*.jpg')))==212
  subprocess.run(['ffmpeg','-loglevel','error','-nostdin','-y','-threads','2','-framerate','20','-i',str(seq/str(width)/'%04d.jpg'),'-frames:v','212','-vf','scale=in_range=full:out_range=tv:in_color_matrix=bt601:out_color_matrix=bt709','-c:v','libx264','-crf','17','-threads','3','-preset','veryfast','-pix_fmt','yuv420p','-movflags','+faststart',str(video)],check=True)
  info=json.loads(subprocess.check_output(['ffprobe','-v','error','-count_frames','-select_streams','v:0','-show_entries','stream=nb_read_frames,width,height,avg_frame_rate,duration','-of','json',str(video)]))['streams'][0]
  assert (info['width'],info['height'],int(info['nb_read_frames']))==(width,height,212) and abs(float(info['duration'])-10.6)<0.01
  print(video,info,flush=True)
  (W/f'P20/回读{width}.json').write_text(json.dumps(info,ensure_ascii=False,indent=1),encoding='utf8')
if __name__=='__main__': motion()
