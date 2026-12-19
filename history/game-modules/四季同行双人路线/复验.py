from pathlib import Path
import sys,zipfile,hashlib,json,subprocess,csv,os
root=Path(__file__).resolve().parent
src=Path(r'inputs/四季同行-2.1.0-双版本与源码.zip')
review=Path(r'inputs/6处复测.csv')
with zipfile.ZipFile(src) as f:
    files={}; hashes={}
    for key in ['public/world.js','public/collision.js','game.js','pets.js','campaign.js','content.js']:
        names=[n for n in f.namelist() if n.endswith('/source/app/'+key)]
        assert len(names)==1
        data=f.read(names[0]);files[key]=data.decode('utf-8-sig');hashes[key]=hashlib.sha256(data).hexdigest()
with review.open(encoding='utf-8-sig') as f:
    points=[list(map(int,row['世界坐标'].split(','))) for row in csv.DictReader(f)]
assert len(points)==6
out=subprocess.run(['node','--experimental-vm-modules','--no-warnings','测路.cjs'],cwd=root,input=json.dumps(dict(files=files,points=points,hashes=hashes)).encode(),stdout=subprocess.PIPE,check=True)
d=json.loads(out.stdout)
for t in d['runs']:
    print(t['kind'],t['mode'],t['down'],t['length'],t['rescue'],t['finish'])
print('Checkpoints',len(d['samples']),'runs',len(d['runs']),'engine',d['checks'])
if '--walk' in sys.argv:
    js=(root/'测路.cjs').read_text(encoding='utf-8-sig').split('process.stdout.write(JSON.stringify')[0]
    js+="process.stdout.write(JSON.stringify(require('./双人步进.cjs')({runs,samples,w,c,g,ca,make,xy,dist,step,round,size,pt,obs})));})().catch(e=>{console.error(e);process.exitCode=1})"
    result=subprocess.run(['node','--experimental-vm-modules','--no-warnings','-e',js],cwd=root,input=json.dumps(dict(files=files,points=points,hashes=hashes)).encode(),stdout=subprocess.PIPE,check=True)
    more=json.loads(result.stdout)
    for k in more:
        if isinstance(more[k],list): print(k,len(more[k]))
    if '--build' in sys.argv or not (root/'双人步进.json').exists():
        (root/'双人步进.json').write_text(json.dumps(more,ensure_ascii=False,indent=1),encoding='utf-8')
    else:
        assert more==json.loads((root/'双人步进.json').read_text(encoding='utf-8'))
if '--build' in sys.argv:
    template=(root/'推演模板.html').read_text(encoding='utf-8-sig')
    assert template.count('@@DATA@@')==1
    assert '--walk' in sys.argv, 'build requires --walk'
    html=template.replace('@@DATA@@',json.dumps({**d,'walk':{'late':more['late'],'replays':more['replays']}},ensure_ascii=False,separators=(',',':')))
    (root/'双人路线.html').write_text(html,encoding='utf-8')
    (root/'实码复验.json').write_text(json.dumps(d,ensure_ascii=False,indent=1),encoding='utf-8')
elif (root/'实码复验.json').exists():
    assert d==json.loads((root/'实码复验.json').read_text(encoding='utf-8'))
    print('MATCH')
