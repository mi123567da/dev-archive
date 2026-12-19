from pathlib import Path
import os,subprocess as sp,json,hashlib
root=Path(__file__).resolve().parent
os.chdir(root)
for k in ('TMP','TEMP','TMPDIR'):os.environ[k]=str(root/'tmp')
def read(p):return json.loads(Path(p).read_text(encoding='utf8'))
plan=read('replay/plan.json')
frames=[]
for scene in plan:
    folder=Path('frames')/scene['name']
    meta=read(folder/'meta.json')
    assert meta['scene']==scene and meta['frames']==scene['length']
    assert not meta['errors'] and meta['renderer']['artReady'] and meta['renderer']['loaded']==9
    assert meta['renderer']['art']['frames']==72 and meta['renderer']['art']['summons']==[288,192]
    for k in (1,):
        trial=read(Path('preview-'+str(k))/scene['name']/'meta.json')
        assert not trial['errors'] and trial['renderer']==meta['renderer']
        if scene['name']=='roster':assert len(trial['portraits'])==144
    # Wait six native frames for the single-player preset colours to settle.
    if scene['name']=='roster':
        assert len(meta['portraits'])==scene['length']==144
        scene['preRoll']=6
        scene['length']-=scene['preRoll']
    scene['start']=len(frames)
    frames.extend(folder/f"{n+scene.get('preRoll',0):04d}.png" for n in range(scene['length']))
    scene['end']=len(frames)-1
assert len(frames)==900
keys=','.join(str(s['start']/30) for s in plan)
digest=hashlib.sha256()
fn='四季同行-四季实战.mp4'
def flags():return getattr(sp,'CREATE_NO_WINDOW',0)|getattr(sp,'BELOW_NORMAL_PRIORITY_CLASS',0)
cmd=['ffmpeg','-nostdin','-y','-v','error','-xerror','-f','image2pipe','-framerate','30','-threads','1','-codec:v','png','-i','pipe:0','-map','0:v:0','-an','-sn','-dn','-filter_threads','1','-vf','scale=iw:ih:in_range=full:out_color_matrix=bt709:out_range=tv,format=yuv420p','-colorspace','bt709','-color_primaries','bt709','-color_trc','bt709','-fps_mode','passthrough','-c:v','libx264','-threads','2','-crf','15','-preset','veryfast','-g','60','-force_key_frames',keys,'-movflags','+faststart',fn]
proc=sp.Popen(cmd,stdin=sp.PIPE,creationflags=flags())
prev=None;repeat=[]
try:
    for i,file in enumerate(frames):
        png=file.read_bytes()
        assert png[:8]==b'\x89PNG\r\n\x1a\n' and png[16:24]==bytes.fromhex('00000500000002d0')
        digest.update(png)
        if prev==png:repeat.append(i)
        proc.stdin.write(png)
        prev=png
        if i%100==0:print(i,flush=True)
finally:
    proc.stdin.close()
    code=proc.wait()
assert code==0
assert all(f<plan[0]['length'] for f in repeat),'Repeated combat frames'
Path('edit.json').write_text(json.dumps(dict(filename=fn,fps=30,total=len(frames),timeline=plan,repeatedNativePNG=repeat,orderedFramesSHA256=digest.hexdigest()),indent=1,ensure_ascii=False),encoding='utf8')
print('saved',fn,'frames',len(frames),'identical menu frames',len(repeat))