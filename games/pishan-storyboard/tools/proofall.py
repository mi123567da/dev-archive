from review import *
from render import frame
from actors import *
from PIL import Image,ImageDraw
import argparse,time,traceback,concurrent.futures
def showtask(params):
 ident,u,w=params;sh=next(q for q in SHOTS if q['id']==ident);D.set(sh,sh['dur']*u)
 try:
  x=frame(sh,sh['dur']*u)
  img=resvg_py.svg_to_bytes(svg_string=x,skip_system_fonts=True,width=w)
  return (ident+' / '+sh['act']+'  '+str(round(u,3)),img)
 except Exception as e:
  print(ident,sh['act'],e,flush=True);traceback.print_exc();return (ident+': ERROR',None)
if __name__=='__main__':
 p=argparse.ArgumentParser()
 p.add_argument('ids',nargs='*');p.add_argument('--out',default='t');p.add_argument('-w',type=int,default=352);p.add_argument('-j',type=int,default=3);p.add_argument('-c',type=int,default=4);p.add_argument('-u',type=float,nargs='*',default=[.5])
 a=p.parse_args()
 todo=[(sh['id'],u,a.w) for sh in SHOTS if not a.ids or sh['act'] in a.ids or sh['id'] in a.ids or str(sh['ch']) in a.ids for u in a.u]
 now=time.time()
 with concurrent.futures.ProcessPoolExecutor(max_workers=a.j) as pool:
  pics=[(lab,Image.open(io.BytesIO(data)).convert('RGB') if data else Image.new('RGB',(a.w,round(a.w*.5625)))) for lab,data in pool.map(showtask,todo)]
 sheet(pics,a.out+'.jpg',a.c,a.w)
 print('proof',a.out,len(pics),round(time.time()-now,2))

