"""只读原画的 alpha 和图集范围，输出 08 样本盘点及校验值。"""
from pathlib import Path
import json,re,hashlib,csv,os,sys
from PIL import Image
import numpy as np
root=Path(__file__).resolve().parents[1]
s=root/'源样'
A=s/'assets/hero_actions_v2'
out=root/'运行记录/1218'
def load(p):return json.loads(p.read_text('utf8'))
def csvout(p,lines):
 with p.open('w',encoding='utf-8-sig',newline='') as h:csv.writer(h).writerows(lines)
def sha(p):return hashlib.sha256(p.read_bytes()).hexdigest()
pg=load(A/'portrait_manifest.json')
D=load(A/'manifest.json')
V=load(A.parent/'hero_seedance/manifest.json')
jobs={'P02':['idle','walk','run'],'P03':['shoot','sword','axe','hurt'],'P18':['jump','wall','crawl']}
data={}
def inspect():
 for job,ks in jobs.items():
  rows=[['旧片段','帧序号0起','原画朝向','源画布','注册点X','着地参考Y','主手X','主手Y','副手X','副手Y','实像框α≥64(含终点)','最低实像Y','底部4行像素中位X','08相对资源','图集区域','资源SHA256']]
  for k in ks:
   data[k]=[]
   for i,row in enumerate(pg[k]):
    src=A/row['file']
    reg=None
    if src.suffix=='.tres':
     r=src.read_text('utf8')
     reg=list(map(int,re.search(r'Rect2\((.*?)\)',r)[1].split(',')))
     src=s/re.search(r'path="res://([^"]+)"',r)[1]
    im=Image.open(src)
    assert 'A' in im.getbands()
    a=np.asarray(im.getchannel('A'))
    if reg:
     x,y,w,h=reg;a=a[y:y+h,x:x+w]
    h,w=a.shape
    ys,xs=np.where(a>=64)
    box=[int(t) for t in (xs.min(),ys.min(),xs.max(),ys.max())]
    cx=round(float(np.median(xs[ys>=box[3]-3])),1)
    origin=(V if k in V['clips'] else D)['runtime_origin_px']
    rows.append([k,i,'左',f'{w}×{h}',origin[0],row['bottom'],*row['hands'][0],*row['hands'][1],str(box),box[3],cx,str(src.relative_to(s)),str(reg or ''),sha(src)])
    data[k].append(dict(path=src.relative_to(root).as_posix(),reg=reg,ox=origin[0],oy=origin[1],base=row['bottom'],hands=row['hands'],box=box,low=cx,size=w))
  csvout(out/job/'旧帧清单.csv',rows)
  print(job,len(rows)-1,'frames')
 (out/'实帧.json').write_text(json.dumps(data,ensure_ascii=False,indent=1),'utf8')
if __name__=='__main__':
 inspect()
 if '--first' in sys.argv:
  lines=[['编号','状态','证据','下一步']]
  for k,ks in jobs.items():
   lines.append([k,'已核旧帧及锚点，试演制作中',str(out/k/'旧帧清单.csv'),dict(P02='按位移实测走跑两轮，补站跑与转身检查',P03='核对触发和打断，实录动作回待机',P18='实测坡道、二跳、挂壁、落地和滑翔')[k]+'，新稿未签收'])
  csvout(root/'结果.tmp',lines);os.replace(root/'结果.tmp',root/'结果.csv')
