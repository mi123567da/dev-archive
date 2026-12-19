"""用项目临时配置启动离线无头 Edge，静音播放并核对首、中、末帧。"""
import json,os
from pathlib import Path
from playwright.sync_api import sync_playwright
root=Path(__file__).resolve().parents[1]
for k in ('TEMP','TMP','TMPDIR'): os.environ[k]=str(root/'临时')
for k in ('DEBUG','PWDEBUG'):os.environ.pop(k,None)
video=root/'成片/四季同行-2.1.0-本机整合版-双人实录.mp4'
with sync_playwright() as pw:
 browser=pw.chromium.launch(channel='msedge',headless=True,args=['--mute-audio','--no-first-run','--disable-background-networking','--disable-sync'])
 try:
  ctx=browser.new_context(offline=True,service_workers='block',accept_downloads=False)
  page=ctx.new_page()
  page.goto(video.as_uri(),wait_until='domcontentloaded',timeout=15000)
  page.wait_for_function("document.querySelector('video')?.readyState >= 2",timeout=12000)
  stats=page.evaluate("""async () => {
    const v=document.querySelector('video');
    v.muted=true;
    const play=async(pos)=>{
      v.currentTime=pos;
      await v.play();
      const until=performance.now()+5000;
      while(v.currentTime<pos+0.45 && performance.now()<until) await new Promise(r=>setTimeout(r,45));
      v.pause();
      return [+v.currentTime.toFixed(3),v.getVideoPlaybackQuality().totalVideoFrames];
    };
    const first=await play(0),middle=await play(40.9),last=await play(v.duration-0.6);
    await v.play();const until=performance.now()+3000;
    while(!v.ended && performance.now()<until) await new Promise(r=>setTimeout(r,50));
    return {width:v.videoWidth,height:v.videoHeight,duration:+v.duration.toFixed(3),first,middle,last,ended:v.ended,error:v.error?.code||0};
  }""")
  assert stats['width']==1920 and stats['height']==1080 and stats['ended'] and stats['error']==0
  assert stats['first'][0]>=.45 and stats['middle'][0]>=41.35 and stats['last'][0]>=78.8
  stats['engine']='Edge '+browser.version
  stats['scope']='离线无头，静音，首段播放，中段及尾段跳转播放，直至结束'
  (root/'运行记录/1218/A25/播放器复验.json').write_text(json.dumps(stats,ensure_ascii=False,indent=1),encoding='utf-8')
  print('PASS',stats)
 finally:browser.close()
