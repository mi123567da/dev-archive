"""Validate blade poses against the action clock and the reference simulation."""
import os,sys,json,math,hashlib
from pathlib import Path
os.environ['OPENBLAS_NUM_THREADS']='1'
os.environ['OMP_NUM_THREADS']='1'
import numpy as np
from PIL import Image
d=Path(sys.argv[1]).resolve(strict=True)
preview='--preview' in sys.argv
def read(p):return json.loads((d/p).read_bytes())
ref=read('replay/blade-proof.json')
assert ref['digest']=='ddc9491d9a376b4b82b8148c4eba25e511c61ce45d43f71671176587f5195ff9'
assert ref['switches']==7 and ref['seed']==2 and len(ref['selected'])==9
shots=read(('preview-1' if preview else 'frames')+'/blade/meta.json')
s=shots['scene']
rows=shots['detail']
assert len(rows)==(99 if preview else 102)
assert not shots['errors'] and shots['renderer']['postfx']==False
assert all(row['warning'] and row['shotClear'] and row['danger']>0 for row in rows[:99])
labels=sorted(set(row['warning'].split()[0] for row in rows if row['warning']))
assert {'冲锋','爆裂','扑击'}<=set(labels)
report={'seed':ref['seed'],'referenceDigest':ref['digest'],'frames':len(rows),'moves':[],'labels':labels,'countdownFrames':sum(bool(r['warning']) for r in rows),'occupied':sum(r['shotClear']==False for r in rows)}
if not preview:
 edit=read('edit.json')
 clip=next(v for v in edit['timeline'] if v['name']=='blade')
 assert clip['start']==312 and clip['end']==413
 report['sha256']=hashlib.sha256((d/edit['filename']).read_bytes()).hexdigest()
 assert report['sha256']==read('verified.json')['sha256']
for a in ref['selected']:
 start=a['n']-s['tickStart'];assert 0<=start<len(rows)
 seq=rows[start:start+6]
 assert len(seq)==(3 if preview and a['serial']==191 else 6)
 assert all(q['serial']==a['serial'] and abs(q['angle']-a['dir'])<=.001 for q in seq)
 assert [q['slash'][0] for q in seq]==['attack%d.png'%j for j in (0,1,2,2,2,3)[:len(seq)]]
 face=1 if math.cos(a['dir'])>0 else -1
 assert all(q['slash'][1]==face for q in seq)
 idx=312+start+2
 row={'attack':a['serial'],'engineStep':a['n'],'time':a['sec'],'angle':a['dir'],'face':face,'strike':idx,'poses':[q['slash'][0] for q in seq],'warningAtStrike':seq[2]['warning'],'damageDelta':a['delta']}
 if not preview:
  with Image.open(d/'decoded'/f'{idx:04d}.png') as dec,Image.open(d/'frames/blade'/f'{start+2:04d}.png') as orig:
   def rgb(img):return np.asarray(img.crop((397,142,883,510)).convert('RGB')).astype(np.int16)
   mae=float(np.abs(rgb(dec)-rgb(orig)).mean())
   assert mae<10
   row['actionAreaMAE']=round(mae,4)
 report['moves'].append(row)
report['turns']=sum(a['face']!=b['face'] for a,b in zip(report['moves'],report['moves'][1:]))
assert report['turns']==7
print('PASS',len(report['moves']),'blade strikes',report['turns'],'turns',report['countdownFrames'],'timers',report['occupied'],'occupied')
(d/('blade-preview.json' if preview else 'blade-verified.json')).write_bytes(json.dumps(report,ensure_ascii=False,indent=1).encode())