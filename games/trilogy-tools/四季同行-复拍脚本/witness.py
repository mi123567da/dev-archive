"""Compare the one preview and the final rendering, including card selection and first rendered frames."""
import os,json,sys,hashlib
from pathlib import Path
os.environ['OPENBLAS_NUM_THREADS']='1'
os.environ['OMP_NUM_THREADS']='1'
from PIL import Image
import numpy as np
work=Path(sys.argv[1]).resolve(strict=True)
trialonly='--preview' in sys.argv
def read(p):return json.loads(p.read_bytes())
def sha(p):return hashlib.sha256(p.read_bytes()).hexdigest()
def rgb(p):
 with Image.open(p) as im:
  assert im.size==(1280,720)
  return np.asarray(im.convert('RGB'),dtype=np.int16)
parts=['preview-1']
if not trialonly:parts.append('frames')
report={'sampleFrames':0,'rounds':parts,'maxError':0,'shots':[],'assets':{},'version':read(Path(__file__).resolve().parent/'141原件.json')['archive']}
roles=['shade','bloom','gale','blade']
baseline=read(work/'hashes.json')
for rel in ['summons.png','four-roads.webp','combat-atlas.png']+['roster/'+r+'.png' for r in roles]+['fields/r%dc%d.png'%(i,j) for i in range(3) for j in range(3)]:
 f='public/assets/'+rel
 h=sha(work/'copy/app'/f);assert h==baseline[f]
 report['assets'][rel]=h
for scene in read(work/'replay/plan.json'):
 name=scene['name']
 if name!='roster':
  facts=read(work/'replay'/(name+'-events.json'))
  assert facts[scene['skip']]['season']==('spring' if name=='blade' else name)
 src={}
 for part in parts:
  root=work/part/name
  row=read(root/'meta.json')
  assert row['scene']==scene and not row['errors']
  art=row['renderer']['art']
  assert art==dict(summons=[288,192],heroes=4,fieldPages=9,animations=16,frames=72,packed=20)
  if name=='roster':
   assert len(row['portraits'])==144
   for i,cards in enumerate(row['portraits']):
    expected='shade' if i<27 or i>=114 else 'bloom' if i<56 else 'gale' if i<85 else 'blade'
    assert [c['role'] for c in cards]==roles and [c['role'] for c in cards if c['selected']]==[expected]
    assert all(c['path']=='/assets/roster/'+c['role']+'.png' and c['rect'][2]>=60 and c['rect'][3]>=140 for c in cards)
  if name=='winter':assert dict(row['summons'])[0]&5==5
  for n in row['samples']:
   p=root/f'{n:04d}.png'
   raw=rgb(p)
   if n not in src:src[n]=raw
   diff=np.abs(raw-src[n])
   mae=round(float(diff.mean()),5)
   core=round(float(diff[115:550,250:1030].mean()),5)
   assert raw.std()>20 and mae<4 and core<4,(part,name,n,mae,core)
   sample={'pass':part,'name':name,'frame':n,'sha256':sha(p),'meanErrorAgainstFirst':mae,'centerMeanError':core}
   report['sampleFrames']+=1
   report['maxError']=max(report['maxError'],mae)
   report['shots'].append(sample)
   print(part,name,n,mae,core)
print('PASS',report['sampleFrames'],'frames, maximum RGB mean error',report['maxError'])
(work/('preview-only.json' if trialonly else 'preview-verified.json')).write_text(json.dumps(report,ensure_ascii=False,indent=1),encoding='utf8')