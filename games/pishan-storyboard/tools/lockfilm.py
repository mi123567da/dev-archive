"""Independent mix verification, commit with recoverable sources."""
from audiorev import *
from contextlib import ExitStack
NEW=WD/'精修'
tracks=['环境','动作','配乐','对白']
def audit(p):
 chk=jread(V/'通过.json')
 assert chk=={'video_same':True,'source_frames_verified':22176,'subtitles':116,'all':True}
 ftag=jread(V/'封装.json')
 for key,(a,*_) in work().items():
  assert sha(R/a.name)==ftag[key]['staged'] and sha(a)in(ftag[key]['original'],ftag[key]['staged'])
 assert sha(MASTER)==jread(V/'声音.json')['WAV']==sha(p/'全片.wav')
 assert sha(p/'无对白.wav')==sha(OLD/'无对白.wav')
 assert sha(p/'全片.srt')==sha(OLD/'全片.srt')==sha(OUT/'声音/全片.srt')
 base=0;special=[];background=0;peaks=[0]*4;err=0;errbg=0;total=0
 with ExitStack()as stack:
  def reader(path,form):
   a=stack.enter_context(sf.SoundFile(path))
   assert a.subtype==form and a.samplerate==48000 and a.frames==44352000 and a.channels==2
   return a
  a=reader(MASTER,'PCM_24');b=reader(p/'全片.wav','PCM_24');bg=reader(p/'无对白.wav','PCM_24');ebg=reader(OLD/'无对白.wav','PCM_24')
  objs=[reader(p/'分轨'/(k+'.wav'),'FLOAT')for k in tracks]
  for n in range(1,20):
   code=f'{n:02}';part=code+'.wav';srt=code+'.srt';name=TEST/(TESTS[code]+'-混.wav') if code in TESTS else OLD/'wav'/part
   assert sha(name)==sha(p/'wav'/part)
   assert sha(p/'字幕'/srt)==sha(OLD/'字幕'/srt)
   sh=STORY['chapters'][n-1]
   assert sh['start']*48000==base
   with sf.SoundFile(p/'wav'/part)as ch:
    assert ch.frames==sh['dur']*48000
    for x in ch.blocks(blocksize=240000,dtype='int32'):
     l=len(x);assert np.array_equal(x,b.read(l,dtype='int32')) and np.array_equal(x,a.read(l,dtype='int32'))
     y=bg.read(l,dtype='int32');assert np.array_equal(y,ebg.read(l,dtype='int32'))
     parts=[q.read(l,dtype='float64') for q in objs]
     assert all(np.isfinite(z).all() for z in parts)
     for i,u in enumerate(parts):peaks[i]=max(peaks[i],float(abs(u).max()))
     if n==17:assert np.count_nonzero(parts[3])==0
     y2=sum(parts[:3]);x2=y2+parts[3]
     err=max(err,float(abs(x2-x.astype('float64')/(2**31)).max()))
     errbg=max(errbg,float(abs(y2-y.astype('float64')/(2**31)).max()))
     base+=l
     if base>round((817+80.62)*48000):
      assert not parts[2][max(0,round(897.62*48000)-base+l):].any()
   if code in TESTS:special.append([part,sha(name)])
  assert base==44352000 and all(a.tell()==base for a in objs)
  assert err<=2/(2**23) and errbg<=2/(2**23) and all(0<v<1 for v in peaks)
 info={'source':p.name,'samples_per_channel':base,'max24lsb':round(err*8388608,8),'background_max24lsb':round(errbg*8388608,8),'peaks':dict(zip(tracks,peaks)),'chapters':19,'special':special,'all_subtitles_identical':True,'tracks':{k:sha(p/'分轨'/(k+'.wav'))for k in tracks}}
 print(info,flush=True)
 dump('声源核对-'+p.name+'.json',info)
 return ftag
def commit():
 expected=audit(NEW)
 backup=R/'初版';backup.mkdir(exist_ok=True)
 ready=[]
 for key,(f,*_)in work().items():
  e=expected[key];dest=backup/f.name;temp=f.with_suffix('.newmix.tmp')
  if not dest.exists():
   assert sha(f)==e['original']
   shutil.copyfile(f,dest)
  assert sha(dest)==e['original'] and sha(R/f.name)==e['staged']
  if sha(f)==e['staged']:continue
  assert sha(f)==e['original']
  shutil.copyfile(R/f.name,temp)
  assert sha(temp)==e['staged']
  ready.append((e,f,temp))
 for e,f,tmp in ready:
  assert sha(f)==e['original']
  tmp.replace(f)
 final={k:sha(f) for k,(f,*_)in work().items()}
 assert all(final[k]==e['staged']for k,e in expected.items())
 dump('发布复核.json',final)
 print('verified 4',json.dumps(final,ensure_ascii=False),flush=True)
if __name__=='__main__':
 if 'publish'in sys.argv:commit()
 else:audit(NEW if (NEW/'全片.wav').exists() else NEW/'工作/待核')

