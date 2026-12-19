"""Compare the recorded HUD, field label, engine snapshots and decoded samples."""
from pathlib import Path
import os,json,sys,hashlib,math
os.environ['OPENBLAS_NUM_THREADS']='1'
os.environ['OMP_NUM_THREADS']='1'
from PIL import Image
import numpy as np
d=Path(sys.argv[1]).resolve(strict=True)
def read(p):return json.loads((d/p).read_bytes())
def sha(p):return hashlib.sha256((d/p).read_bytes()).hexdigest()
e=read('edit.json')
v=read('verified.json')
assert sha(e['filename'])==v['sha256']
assert sha('copy/app/public/app.js')==read('hashes.json')['public/app.js']
report={'movie':v['sha256'],'app':sha('copy/app/public/app.js'),'seasons':{},'moneyFrames':0,'fractionalFrames':0,'delayedUntilNextHud':0,'rescueFrames':0,'rescueChanges':[],'samples':[]}
def fmt(n):
 assert n*100>=0 and abs(n*100-round(n*100))<1e-5
 return ('%.2f'%n).rstrip('0').rstrip('.')
samples={p['index'] for p in v['spotChecks']}
for s in e['timeline'][1:]:
 name=s['name']
 rows=read('replay/'+name+'.json')
 recorded=read('frames/'+name+'/meta.json')['readings']
 assert len(recorded)==s['length']
 section={'frames':len(recorded),'changes':[],'hudUpdates':0,'maxFramesFromRefresh':0}
 report['seasons'][name]=section
 old=None;oldRescue=None;refresh=s['skip']-s['skip']%4
 for j,r in enumerate(recorded):
  t=j+s['skip'];i=j+s['start']
  p=rows[t]['state']['players'][0]
  if r['refresh']:
   refresh=t;section['hudUpdates']+=1
  age=t-refresh
  assert 0<=age<=3,(name,i,r,age)
  section['maxFramesFromRefresh']=max(section['maxFramesFromRefresh'],age)
  displayed=fmt(rows[refresh]['state']['players'][0]['gold'])
  assert r['gold']==displayed,(name,i,r,displayed)
  report['moneyFrames']+=1
  report['fractionalFrames']+=int('.' in displayed)
  report['delayedUntilNextHud']+=int(displayed!=fmt(p['gold']))
  if old!=displayed:
   section['changes'].append([i,displayed]);old=displayed
  if p['dead']:
   progress=math.floor(p['reviveProgress']);target=p['reviveRequired']
   assert r['hud']==f'救援 {progress} / {target}',(i,p,r)
   assert r['field']==f'{progress}/{target} · 难度{p["downCount"]}/10',(i,r)
   report['rescueFrames']+=1
   if oldRescue!=progress:
    report['rescueChanges'].append([i,progress,target]);oldRescue=progress
  else:
   assert r['field'] is None and '救援' not in r['hud']
   if r['refresh']:
    cap=math.floor(p['maxHp']+.5);hp=min(cap,max(0,math.floor(p['hp']+.5)))
    assert r['hud'].split(' · ')[0]==f'{hp} / {cap}',(i,r,p['hp'],p['maxHp'])
  if i==v['rescue']['reviveFrame']:assert r['hud']=='66 / 120'
  if i in samples:
   with Image.open(d/'decoded'/f'{i:04d}.png') as dec, Image.open(d/'frames'/name/f'{j:04d}.png') as src:
    def compare(box):
     a=np.asarray(dec.crop(box).convert('RGB'),dtype=np.float32)
     b=np.asarray(src.crop(box).convert('RGB'),dtype=np.float32)
     err=float(np.abs(a-b).mean())
     aa=a.mean(2);bb=b.mean(2)
     corr=float(((aa-aa.mean())*(bb-bb.mean())).mean()/aa.std()/bb.std())
     assert err<10 and corr>.93,(i,box,err,corr)
     return [round(err,3),round(corr,5)]
    row={'frame':i,'gold':r['gold'],'goldRGBAndLuma':compare((1105,29,1179,56)),'hpOrRescue':r['hud'],'hpRGBAndLuma':compare((10,9,251,53))}
    if p['dead']:row['world']=r['field'];row['fieldRGBAndLuma']=compare((475,215,805,363))
    report['samples'].append(row)
assert report['moneyFrames']==762 and report['fractionalFrames']>0 and report['rescueFrames']==90 and len(report['rescueChanges'])>3
assert len(report['samples'])>=24 and any('.' in item['gold'] for item in report['samples'])
print(json.dumps({k:v for k,v in report.items() if k!='samples'},ensure_ascii=False))
(d/'readings-verified.json').write_text(json.dumps(report,ensure_ascii=False,indent=1),encoding='utf8')
