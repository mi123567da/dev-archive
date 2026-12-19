"""Prepare a lossless picture refresh of exactly two sections; verify the reference AAC stream."""
from assemble import *
import watch as Q
import soundfile as sf
import numpy as np
import wave
OLD=WD/'混音';TEST=WD/'听辨/备选/实测';R=WD/'声画交片';R.mkdir(exist_ok=True)
MASTER=R/'全片.wav';CHS=['06','14'];V=R/'核查';V.mkdir(exist_ok=True)
TESTS={'06':'06-丙','14':'14-乙'}
def sha(p):
 with p.open('rb')as f:return hashlib.file_digest(f,'sha256').hexdigest()
def h(p,kind='a'):
 return sp.check_output(['ffmpeg','-nostdin','-loglevel','error','-xerror','-i',str(p),'-map','0:'+kind+':0','-c','copy','-f','hash','-hash','sha256','-'],encoding='utf8').strip().split('=')[-1]
def jread(p):return json.loads(p.read_text(encoding='utf-8-sig'))
def dump(n,x):(V/n).write_text(json.dumps(x,indent=1,ensure_ascii=False),encoding='utf8')
def sound():
 sources=[(OLD/'wav'/f'{n:02d}.wav') for n in range(1,20)]
 runs={}
 for k in CHS:
  ch=int(k);info=STORY['chapters'][ch-1];s=TEST/(TESTS[k]+'-混.wav')
  u,fs=sf.read(s,dtype='int32');base,fs0=sf.read(sources[ch-1],dtype='int32');assert u.shape==base.shape==(int(info['dur']*48000),2)and fs==fs0==48000
  ids=np.where(np.any(u!=base,axis=1))[0]
  a0=ids[0]/48000+info['start'];a1=ids[-1]/48000+info['start']
  speak=next(l for l in jread(WD/'人声/lines.json') if l['id']==('0604' if ch==6 else '1404')and l['role']==('沉香'if ch==6 else'公冶衡'))
  lo=speak['start'];hi=speak['end']+.30
  delta=np.abs(u.astype('int64')-base).max(axis=1)/(2**31)
  changedDry=sf.read(WD/'听辨/备选/wav'/(k+'.wav'),dtype='int32')[0]!=sf.read(WD/'人声/wav'/(k+'.wav'),dtype='int32')[0]
  windows=[(1206004,1212475)] if ch==6 else [(990019,993744),(1002343,1004736)]
  assert changedDry.sum()==(6468 if ch==6 else 3723+2393)
  for i,j in windows:changedDry[i:j]=False
  assert not changedDry.any()
  late=.30 if ch==6 else .36
  above=np.flatnonzero(delta>1e-3)
  assert above.min()/48000+info['start']>=lo and above.max()/48000+info['start']<lo+late
  assert max(delta[round((speak['end']-info['start'])*48000):])<=1/8388608
  print(k,len(ids),a0,a1,flush=True)
  assert lo<=a0<a1<hi
  runs[k]=[len(ids),a0,a1]
  sources[ch-1]=s
 expected=jread(TEST/'连续-候乙.json')['chapters']
 for f in sources:assert sha(f)==expected[f.name],f
 with sf.SoundFile(MASTER,mode='w',samplerate=48000,channels=2,subtype='PCM_24')as o:
  for f in sources:
   for block in sf.blocks(f,blocksize=96000,dtype='int32'):o.write(block)
 assert sf.info(MASTER).frames==924*48000
 dump('声音.json',{'WAV':sha(MASTER),'diff':runs})
 shutil.copyfile(OLD/'全片.srt',R/'全片.srt')
 return sources
def work():
 files={}
 for k in CHS:files[k]=(B/(k+'.mp4'),TEST/(TESTS[k]+'.m4a'),STORY['chapters'][int(k)-1]['dur'],24)
 for f in [OUT/'劈山.mp4',A/'净画.mp4']:files[f.stem]=(f,TEST/'连续-候乙.m4a',924,24 if f.stem=='劈山'else 12)
 return files
def source_digest(p):
 x=probe(p)
 f=next(s for s in x['streams'] if s['codec_type']=='video')
 return f['nb_frames'],f['width'],f['height'],f['r_frame_rate'],x['format']['tags']['comment'],[(c['start_time'],c['end_time'],c['tags']['title']) for c in x['chapters']]
def prepare(k):
 f,ax,d,fps=work()[k];out=R/f.name
 cmd(['-i',f,'-i',ax,'-map','0:v:0','-map','1:a:0','-c','copy','-map_chapters','0','-map_metadata','0','-metadata:s:a:0','language=zho','-video_track_timescale','24000','-movflags','+faststart',out],'staged_'+k)
 a=source_digest(f);b=source_digest(out);assert a==b
 info=good(out,d,fps);assert float(info['format']['duration'])==d and all(float(q['start_time'])==0 for q in info['streams'])
 ah=h(out);vh=h(out,'v')
 assert vh==h(f,'v') and ah==h(ax)
 x={'v':vh,'a':ah,'original':sha(f),'staged':sha(out)}
 print(k,d,fps,'video unchanged, AAC matched',flush=True)
 return k,x
def stage():
 sound()
 with cf.ThreadPoolExecutor(3)as e:record=dict(e.map(prepare,work()))
 dump('封装.json',record)
def check():
 Q.V=V;Q.MIX=R;Q.OUT=R
 (R/'构图').mkdir(exist_ok=True)
 for q in (OUT/'构图').glob('*.jpg'):shutil.copyfile(q,R/'构图'/q.name)
 def second():
  for k in CHS+['净画']:
   f,ax,d,fps=work()[k];out=R/f.name
   v=Q.video(out,d,fps=fps,compare=k=='净画',clean=k=='净画')
   dump(k+'影像.json',v)
 with cf.ThreadPoolExecutor(2)as e:
  task=e.submit(second);m=Q.checkmaster();task.result()
 assert min(v['corr']for v in m['align'])>.99 and all(v['delay']==0 for v in m['align'])
 assert len(m['captions'])==116 and min(r[2]for r in m['captions'])>400
 assert len(m['snapshots'])==126 and max(r[2]for r in m['snapshots'])<4
 prev=jread(WD/'screening/film.json')
 if '20' in prev['chapters']:assert prev['chapters'].pop('20')==hashlib.sha256(b'').hexdigest()
 for x in ('chapters','snapshots','captions','decoded_frames','bad_pts','decoded_audio_samples'):assert m[x]==prev[x]
 print(m['levels'][:314])
 dump('通过.json',{'video_same':True,'source_frames_verified':jread(WD/'screening/decoded.json')['size'],'subtitles':116,'all':True})
if __name__=='__main__':
 if 'check' not in sys.argv:stage()
 check()

