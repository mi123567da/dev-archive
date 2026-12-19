from pathlib import Path
import json, csv, re, sys, hashlib, shutil
from statistics import median
from PIL import Image
root = Path(__file__).resolve().parent.parent
local = root / '隔离工程'
out = root / '运行记录' / '1218-08' / 'P22'
source = Path(sys.argv[1]) if len(sys.argv)>1 else local
pick = set()
def asset(rel):
    p = source/rel
    assert p.is_file(), str(p)
    pick.add(p.relative_to(source))
    return p
def table(rel):
    return json.loads(asset('assets/'+rel).read_text(encoding='utf-8-sig'))
def rows(name,head,values):
    with (out/name).open('w',encoding='utf-8-sig',newline='') as f:
        dst=csv.writer(f)
        dst.writerow(head.split(','))
        dst.writerows(values)
portraits=table('hero_actions_v2/portrait_manifest.json')
basic=table('hero_seedance/manifest.json')
special=table('hero_actions_v2/manifest.json')
clips={**basic['clips'],**special['clips']}
assert set(portraits)==set(clips)
records=[]; overview=[]
for key,frames in portraits.items():
    assert len(frames)==len(clips[key]['frames'])
    heights=[]; widths=[]; errors=[]; hashes=set(); edges=[]
    for i,r in enumerate(frames):
        p=asset('assets/hero_actions_v2/'+r['file'])
        region=''
        if p.suffix=='.tres':
            t=p.read_text(encoding='utf-8')
            atlas=asset(re.search('path="res://(.*?)"',t)[1])
            x,y,w,h=map(int,re.search(r'Rect2\((.*?)\)',t)[1].split(','))
            region=f'{x} {y} {w} {h}'
            sheet=Image.open(atlas)
            assert x>=0 and y>=0 and x+w<=sheet.width and y+h<=sheet.height
            im=sheet.crop((x,y,x+w,y+h))
        else:
            im=Image.open(p)
        assert im.mode=='RGBA'
        mask=im.getchannel('A').point(lambda v:255 if v>18 else 0)
        l,t,rr,b=mask.getbbox()
        digest=hashlib.sha256(im.tobytes()).hexdigest()
        hashes.add(digest)
        heights.append(b-t); widths.append(rr-l)
        if min(l,t,im.width-rr,im.height-b)==0: edges.append(i)
        flight=16 if key=='run' and i in [7,15] else 0
        drift=b+flight-r['bottom']
        errors.append(abs(drift))
        assert len(r['hands'])==2 and all(mask.getpixel(tuple(map(int,pt))) for pt in r['hands'])
        records.append([key,i,r['file'],region,im.width,im.height,l,t,rr,b,b-t,r['bottom'],flight,drift,*r['hands'][0],*r['hands'][1],digest])
    overview.append([key,len(frames),len(hashes),im.width,im.height,min(heights),median(heights),max(heights),max(errors),' '.join(map(str,edges))])
rows('逐帧盘点.csv','动作,帧号,资源,图集区域,宽,高,左,顶,右,底,轮廓高,足底基线,腾空量,底差px,主手X,主手Y,辅手X,辅手Y,RGBA_SHA256',records)
rows('原始尺度.csv','动作,声明,不同像素帧,画布宽,画布高,最小轮廓高,中值轮廓高,最大轮廓高,底差上限px,触边帧',overview)
for rel in ['character/visual_v2/hero_actor_v2.gd','character/visual_v2/moon_rim.gdshader','tests/hero_actions_v2_test.gd','character/visual_v2/weapon_body_contract.md','LICENSE.txt']:
    asset(rel)
for rel in list(pick):
    if rel.suffix=='.png':
        asset(str(rel)+'.import')
digests=[]
for rel in sorted(pick):
    f=source/rel; dest=local/rel
    if source!=local:
        dest.parent.mkdir(parents=True,exist_ok=True)
        shutil.copyfile(f,dest)
    digest=hashlib.sha256(f.read_bytes()).hexdigest()
    assert hashlib.sha256(dest.read_bytes()).hexdigest()==digest
    digests.append([rel.as_posix(),digest])
if source!=local: rows('源件清单.csv','相对路径,SHA256',digests)
print(len(overview),len(records),len(pick))
