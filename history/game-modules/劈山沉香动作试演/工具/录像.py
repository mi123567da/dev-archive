"""把实测的每个物理步渲染到独立画布并逐帧喂给本机 ffmpeg。"""
from 本机浏览 import R,O,TMP,local
from pathlib import Path
from urllib.parse import unquote,urlsplit
from urllib.request import url2pathname
import subprocess,sys,os,json,csv,base64,time
def prepare(p):
 # 本机 file: 页面默认限制读回画布。仅将已载入的项目图像原样作为内存数据源送回渲染器。
 names=p.evaluate("assets.map(a=>a.src)")
 for i,name in enumerate(names):
  path=Path(url2pathname(urlsplit(name).path)).resolve()
  assert path.is_relative_to(R) and path.suffix=='.png'
  uri='data:image/png;base64,'+base64.b64encode(path.read_bytes()).decode('ascii')
  p.evaluate('async ([i,uri])=>{assets[i].src=uri;await assets[i].decode()}',[i,uri])
 p.evaluate("""()=>{window.reel=document.createElement('canvas');reel.width=1280;reel.height=720;
  window.grab=(k,start,end,speed,pins,follow)=>{const out=[];for(let i=start;i<end;i++){
   lab.render(reel,k,i,{film:true,speed,markers:pins,follow});out.push(reel.toDataURL('image/jpeg',.93).split(',')[1])
  }return out};
 }""")
 assert len(p.evaluate("grab('sample',0,1,.25,true,true)[0]"))>20000
def movie(p,job,spec,meta):
 stamp=time.monotonic()
 dst=O/job/'试演.mp4';tmp=TMP/(job+'.mp4')
 args=['ffmpeg','-nostdin','-y','-loglevel','error','-threads','2','-framerate','60','-f','image2pipe','-vcodec','mjpeg','-i','pipe:0','-an','-vf','scale=in_range=full:out_range=tv:out_color_matrix=bt709,format=yuv420p','-c:v','libx264','-colorspace','bt709','-color_primaries','bt709','-color_trc','bt709','-threads','2','-crf','17','-preset','veryfast','-g','60','-movflags','+faststart',str(tmp)]
 log=TMP/(job+'-ffmpeg.log')
 index=[['起始秒','止秒不含','首帧0起','末帧含','场次','中文名','来源','倍速','测点','跟随','物理步数']]
 count=0
 with log.open('wb') as h:
  proc=subprocess.Popen(args,stdin=subprocess.PIPE,stdout=subprocess.DEVNULL,stderr=h,creationflags=0x08000000)
  try:
   for k,hold,pins,follow in spec:
    n,title=meta[k];origin='主控 P02a' if k=='sample' else ('主控 P02L' if k=='sampleL' else '云开 08')
    index.append([round(count/60,4),round((count+n*hold)/60,4),count,count+n*hold-1,k,title,origin,1/hold,int(pins),int(follow),n])
    for t in range(0,n,5):
     batch=p.evaluate('v=>grab(...v)',[k,t,min(n,t+5),1/hold,pins,follow])
     for uri in batch:proc.stdin.write(base64.b64decode(uri)*hold);count+=hold
    print(job,k,count,'frames',round(time.monotonic()-stamp,1),'seconds',flush=True)
  finally:
   proc.stdin.close()
   code=proc.wait(timeout=100)
  assert not code,log
 result=json.loads(subprocess.check_output(['ffprobe','-v','error','-show_entries','stream=codec_name,width,height,nb_frames,r_frame_rate,duration','-of','json',str(tmp)]))['streams'][0]
 assert result['codec_name']=='h264' and result['r_frame_rate']=='60/1' and int(result['nb_frames'])==count and (result['width'],result['height'])==(1280,720)
 os.replace(tmp,dst)
 with (O/job/'录像索引.csv').open('w',encoding='utf-8-sig',newline='') as h:csv.writer(h).writerows(index)
 print(job,result,flush=True)
def main():
 with local(True) as p:
  prepare(p)
  meta=p.evaluate("Object.fromEntries(Object.entries(lab.scenes).map(([k,v])=>[k,[v.rows.length,v.title]]))")
  groups={
   'P02':[('sample',1,False,True),('sample',4,True,True),('sample',4,True,False),('sampleL',1,False,True),('sampleL',4,True,True),('sampleL',4,True,False),('run',1,False,True),('run',2,True,True),('runLeft',2,True,True),('walk',2,True,True),('idle',2,True,True),('turn',1,False,True),('turn',2,True,True)],
   'P03':[(k,r,r>1,True) for k in ['mapAxe','mapSword','mapShoot','mapHold','mapInterrupt','hurt','interact','axe','sword','shoot','interrupt','dash','airAxe','airSword'] for r in [1,3]],
   'P18':[(k,r,r>1,True) for k in ['slopeUp','slopeDown','double','wallKick','wallSlide','jump','light','heavy','glide','hook','spring','crawl'] for r in [1,2]]
  }
  for job in (sys.argv[1:] or groups):movie(p,job,groups[job],meta)
if __name__=='__main__': main()
