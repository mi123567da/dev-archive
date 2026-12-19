import os,sys,time,math,json,base64,statistics,subprocess
from pathlib import Path
from playwright.sync_api import sync_playwright
root=Path(__file__).resolve().parent
v=sys.argv[1]
g={'before':root.parent/'云钟山境-高模','after':root}[v]
out=root/'复验'/'连续画面';out.mkdir(exist_ok=True)
fps=20
def point(t):
 if t<3.4:
  a=t/3.4;return [1.7-3.4*a,53-3.3*a,-.093+.17*a,.142+.021*a]
 if t<6.8:
  a=(t-3.4)/3.4
  x=-2.34-2.85*a;z=46.4-1.6*a
  return [x,z,math.atan2(x+4.7,z-41),.198-.08*a]
 if t<10:
  a=(t-6.8)/3.2;return [1.5-2.9*a,-29.1-4.6*a,math.atan2(1.5-2.9*a,11.5-4.6*a),.233+.15*a]
 a=(t-10)/5;return [-4+8*a,-63-2*a,math.atan2(-4+8*a,83),.351+.134*a]
errors=[];net=[];info=[]
with sync_playwright() as browser:
 b=browser.chromium.launch(channel='msedge',headless=True,args=['--disable-background-networking','--disable-sync','--disable-component-update','--enable-webgl','--enable-unsafe-swiftshader','--ignore-gpu-blocklist','--no-first-run'])
 p=b.new_page(viewport={'width':940,'height':570},offline=True,device_scale_factor=1)
 p.on('pageerror',lambda e:errors.append(str(e)[:240]))
 p.on('console',lambda m:errors.append(m.text[:240]) if m.type=='error' else None)
 p.on('request',lambda r:net.append(r.url[:16]) if r.url.startswith('http') else None)
 begin=time.monotonic()
 p.goto((g/'双击游玩.html').as_uri()+'#check',wait_until='domcontentloaded')
 p.wait_for_function('!!window.demo',timeout=135000)
 p.locator('#start').click(timeout=60000)
 p.locator('#pause').click();p.locator('#quality').click();p.locator('#resume').click()
 p.keyboard.press('p');p.evaluate('demo.tick(30,1/60,false)')
 assert p.evaluate("document.querySelector('#view').width===658 && document.querySelector('#view').height===399")
 print(v,'ready',round(time.monotonic()-begin,2),flush=True)
 ctx=p.evaluate('''()=>{const gl=document.querySelector('#view').getContext('webgl2');const e=gl.getExtension('WEBGL_debug_renderer_info');return e?gl.getParameter(e.UNMASKED_RENDERER_WEBGL):'WebGL2'}''')
 proc=subprocess.Popen(['ffmpeg','-hide_banner','-loglevel','error','-y','-threads','1','-f','image2pipe','-framerate',str(fps),'-vcodec','mjpeg','-i','pipe:0','-an','-c:v','libx264','-vf','pad=658:400:0:0:color=0x102221','-threads','2','-preset','veryfast','-pix_fmt','yuv420p','-crf','14','-movflags','+faststart',str(out/(v+'.mp4'))],stdin=subprocess.PIPE)
 try:
  for j in range(fps*15):
   if j==229:p.keyboard.press('n')
   a=point(j/fps);begin1=time.monotonic()
   data=p.evaluate("""([pos,dt])=>{
    demo.tick(2,(dt-.01)/2,false);demo.place(...pos);
    const s=demo.read(),canvas=document.querySelector('#view');return [s.tri,s.draw,s.night,canvas.toDataURL('image/jpeg',.943).split(',')[1]]
   }""",[a,1/fps])
   tr,draw,night,enc=data;bb=base64.b64decode(enc)
   assert len(bb)>6000 and night==(j>=229),(j,len(bb),night,errors)
   if j in [0,50,100,155,202,260,299] : (out/(v+str(j)+'.jpg')).write_bytes(bb)
   info.append([j,tr,draw,round((time.monotonic()-begin1)*1000,2)])
   proc.stdin.write(bb)
   if j%100==0: print(j,tr,draw,round(time.monotonic()-begin,2),flush=True)
 finally:
  proc.stdin.close();code=proc.wait(timeout=50)
 b.close()
assert not errors and not net and not code,(errors,net,code)
report=dict(renderer=ctx,frames=len(info),fps_export=fps,resolution='658×399',avg_triangles=round(statistics.mean(q[1] for q in info)),avg_draws=round(statistics.mean(q[2] for q in info)),median_capture_ms=round(statistics.median(q[3] for q in info),1),elapsed=round(time.monotonic()-begin,2),errors=errors,http=net)
(out/(v+'.json')).write_text(json.dumps(dict(summary=report,samples=info),ensure_ascii=False),'utf8')
print(report,flush=True)
if v=='after':
 before=json.loads((out/'before.json').read_text('utf8'))['summary']
 assert before['frames']==len(info)==300 and before['renderer']==ctx
 font="fontfile='C\\:/Windows/Fonts/msyh.ttc'"
 def title(txt,x,y,size,tone):
  return f"drawtext={font}:text='{txt}':x={x}:y={y}:fontsize={size}:fontcolor={tone}"
 fx=("[0:v][1:v]hstack=inputs=2,pad=1348:526:16:70:color=0x102221,drawbox=x=672:y=70:w=4:h=400:color=0x102221:t=fill,"
   +title("原高模版   /   流畅",32,20,25,'0xffe5ad')+","
   +title("轻行版   /   流畅",702,20,25,'0xffe5ad')+","
   +title("云钟山境     ·     同机位实拍     /     入山     古钟     山门     日暮",32,485,18,'0xc9ddce')+","
   +title("逐帧采集，播放速度固定",1085,485,18,'0xc9ddce')+"[pair]")
 final=root/'轻行对比.mp4'
 subprocess.run(['ffmpeg','-hide_banner','-loglevel','error','-y','-threads','1','-i',str(out/'before.mp4'),'-threads','1','-i',str(out/'after.mp4'),'-filter_complex_threads','1','-filter_complex',fx,'-map','[pair]','-an','-c:v','libx264','-pix_fmt','yuv420p','-crf','16','-preset','veryfast','-threads','2','-movflags','+faststart',str(final)],check=True)
 result=json.loads(subprocess.check_output(['ffprobe','-v','error','-count_frames','-select_streams','v:0','-show_entries','stream=width,height,nb_read_frames,avg_frame_rate,duration','-of','json',str(final)]))
 assert result['streams'][0]['nb_read_frames']=='300'
 for j in [19,145,280]:
  subprocess.run(['ffmpeg','-hide_banner','-loglevel','error','-y','-threads','1','-ss',str(j/fps),'-i',str(final),'-frames:v','1','-q:v','2',str(out/f'pair-{j}.jpg')],check=True)
 (out/'成片回读.json').write_text(json.dumps(result),'utf8')
 print(result,flush=True)
