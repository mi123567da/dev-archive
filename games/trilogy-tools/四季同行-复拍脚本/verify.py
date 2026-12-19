from pathlib import Path
import sys,json,os,hashlib,subprocess as sp
from fractions import Fraction
os.environ['OPENBLAS_NUM_THREADS']='1'
os.environ['OMP_NUM_THREADS']='1'
import numpy as np
from PIL import Image
root=Path(__file__).resolve().parent
os.chdir(root)
for k in ('TMP','TEMP','TMPDIR'):os.environ[k]=str(root/'tmp')
def flags():return getattr(sp,'CREATE_NO_WINDOW',0)|getattr(sp,'BELOW_NORMAL_PRIORITY_CLASS',0)
def read(fn):return json.loads(Path(fn).read_text(encoding='utf8'))
def write(fn,data):Path(fn).write_text(json.dumps(data,indent=1,ensure_ascii=False),encoding='utf8')
def call(*cmd):return sp.check_output(cmd,creationflags=flags())
def sha(f):return hashlib.sha256(f.read_bytes()).hexdigest()
m=read('edit.json')
v=Path(m['filename'])
streams=json.loads(call('ffprobe','-v','error','-show_streams','-of','json',str(v)))['streams']
s,=streams
assert (s['codec_name'],s['width'],s['height'],s['pix_fmt'],s['r_frame_rate'],s['avg_frame_rate'],s['color_space'])==('h264',1280,720,'yuv420p','30/1','30/1','bt709')
assert int(s['nb_frames'])==m['total'] and abs(float(s['duration'])-m['total']/30)<.00001
packetinfo=json.loads(call('ffprobe','-v','error','-threads','1','-select_streams','v:0','-show_entries','packet=pts,duration,flags','-of','json',str(v)))['packets']
tb=Fraction(s['time_base'])
packets=sorted(packetinfo,key=lambda a:a['pts'])
assert len(packets)==m['total'] and all(p['pts']*tb==Fraction(i,30) and p['duration']*tb==Fraction(1,30) for i,p in enumerate(packets))
assert all('K' in packets[c['start']]['flags'] for c in m['timeline'])
out=Path('decoded')
out.mkdir(exist_ok=True)
samples={0,12,43,77,103,136,169,212,224,228,271,312,328,354,362,368,374,380,386,392,398,404,410,420,430,454,496,522,558,589,626,671,712,744,745,748,766,797,818,834,835,843,856,879,899}
for entry in m['timeline']:samples.update([entry['start'],entry['end']])
cmd=['ffmpeg','-nostdin','-v','error','-xerror','-threads','1','-i',str(v),'-map','0:v:0','-filter_threads','1','-pix_fmt','rgb24','-fps_mode','passthrough','-f','rawvideo','pipe:1']
dec=sp.Popen(cmd,stdout=sp.PIPE,creationflags=flags())
size=1280*720*3
prev=None;distances=[];means=[];std=[];pick=[]
for i in range(m['total']):
    raw=dec.stdout.read(size)
    assert len(raw)==size
    rgb=np.frombuffer(raw,dtype=np.uint8).reshape(720,1280,3)
    grid=rgb[::9,::11].astype(np.int16)
    means.append(float(grid.mean()));std.append(float(grid.std()))
    if prev is not None:distances.append(round(float(np.abs(grid-prev).mean()),4))
    prev=grid
    if i in samples:
        pic=out/f'{i:04d}.png'
        Image.frombytes('RGB',(1280,720),raw).save(pic,compress_level=1)
        scene=next(e for e in m['timeline'] if e['start']<=i<=e['end'])
        orig=np.asarray(Image.open(Path('frames')/scene['name']/f"{i-scene['start']+scene.get('preRoll',0):04d}.png").convert('RGB'))[::4,::4].astype(np.int16)
        mae=float(np.abs(rgb[::4,::4].astype(np.int16)-orig).mean())
        assert mae<9,(i,mae)
        pick.append({'index':i,'meanColorError':round(mae,3)})
assert not dec.stdout.read(1)
assert dec.wait()==0
assert min(means)>10 and min(std)>10
assert all(d>0 for d in distances[m['timeline'][1]['start']-1:])
report=dict(filename=str(v),sha256=sha(v),bytes=v.stat().st_size,streams=len(streams),codec=s['codec_name'],resolution='1280x720',format=s['pix_fmt'],seconds=float(s['duration']),decoded=m['total'],fps=s['avg_frame_rate'],constantPts=True,cutOnKeyFrame=True,decodeExit=dec.returncode,blackFrames=0,brightnessRange=[round(min(means),2),round(max(means),2)],nativeIdenticalFrames=m['repeatedNativePNG'],decodedIdenticalInCombat=0,spotChecks=pick)
roster=read('frames/roster/meta.json')
head=m['timeline'][0]
assert head['name']=='roster' and head['preRoll']==6 and head['length']==138
assert len(roster['portraits'])==144
roles=['shade','bloom','gale','blade']
for n,cards in enumerate(roster['portraits']):
    assert [r['role'] for r in cards]==roles
    who='shade' if n<27 or n>=114 else 'bloom' if n<56 else 'gale' if n<85 else 'blade'
    assert [r['role'] for r in cards if r['selected']]==[who]
    assert all(r['path']=='/assets/roster/'+r['role']+'.png' and r['rect'][2]>60 and r['rect'][3]>140 for r in cards)
report['roster']={'checkedRawFrames':len(roster['portraits']),'usedFrames':head['length'],'switchedAt':[{ 'frame':max(0,k['f']-head['preRoll']),'hero':k['hero']} for k in roster['switches']], 'portraits':{role:read('hashes.json')['public/assets/roster/'+role+'.png'] for role in roles}}
for scene in m['timeline'][1:]:
    name=scene['name']
    rows=read('replay/'+name+'-events.json')[scene['skip']:scene['skip']+scene['length']]
    assert len(rows)==scene['length']
    assert all(not r['choices'] for r in rows)
    report[name]=dict(seed=scene['seed'],hero=scene['hero'],ally=scene['ally'],movement=sum(r['move'] for r in rows),down=sum(r['dead'] for r in rows),comboFrames=sum(bool(r['combo']) for r in rows),combos=sorted(set(c for r in rows for c in r['combo'])),kills=rows[-1]['kills'],season=sorted(set(r['season'] for r in rows)))
    if name=='winter':
        lo=next(i for i,r in enumerate(rows) if r['dead'])
        hi=next(i for i,r in enumerate(rows) if i>lo and not r['dead'])
        report['rescue']={'downFrame':scene['start']+lo,'reviveFrame':scene['start']+hi,'reviveHP':rows[hi]['hp'],'bestBeforeRevive':max(r['rescue'] for r in rows),'visibleAllyFrames':sum(abs(r['bloomX'])<370 and abs(r['bloomY'])<168 for r in rows[lo:hi])}
        assert report['rescue']['visibleAllyFrames']>=.9*(hi-lo)
        assert rows[hi]['hp']>0 and len(set(r['rescue'] for r in rows[lo:hi]))>3
for f,h in read('hashes.json').items():assert sha(root/'copy/app'/f)==h,f
report['preflights']=1
report['art']={}
for entry in m['timeline']:
 name=entry['name']
 row=read(Path('frames')/name/'meta.json')
 proof=row['renderer']['art']
 assert proof['fieldPages']==9 and proof['summons']==[288,192] and proof['frames']==72
 masks=dict(row.get('summons',[]))
 assert not row['errors']
 report['art'][name]=dict(proof,framesWithSummon=len(masks),cells=[sum(bool(x&(1<<i)) for x in masks.values()) for i in range(6)])
 for k in (1,):
  check=read(Path('preview-'+str(k))/name/'meta.json')
  assert check['renderer']==row['renderer'] and not check['errors']
  if name=='roster':assert len(check['portraits'])==144 and check['frames']==5
  else:assert check['frames']==len(check['samples'])
assert any(item['framesWithSummon'] for item in report['art'].values())
write('verified.json',report)
write('differences.json',distances)
print(json.dumps({k:v for k,v in report.items() if k!='spotChecks'},ensure_ascii=False))
for sheet in range(2):
    start,end=[(0,15),(15,30)][sheet]
    call('ffmpeg','-nostdin','-y','-v','error','-threads','1','-i',str(v),'-filter_threads','1','-vf',f"select='between(n,{start*30},{end*30-1})*eq(mod(n,30),12)',scale=432:243,tile=3x5:nb_frames=15",'-frames:v','1','-threads','1',str(out/f'overview{sheet}.png'))