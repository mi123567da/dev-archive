from uiqa import *
def playclip(demo,logdir,scan=False):
 logdir.mkdir(exist_ok=True,parents=True)
 with sync_playwright()as pw:
  br=open_browser(pw)
  try:
   ctx=context(br);p=ctx.new_page()
   p.goto((demo/'导演手册.html').as_uri()+'#1706')
   p.wait_for_selector('#clipGet[href="单镜/1706.mp4"]')
   p.evaluate('document.fonts.ready')
   for k in ['clipGet','clipView']:
    assert p.locator('#'+k).get_attribute('href')=='单镜/1706.mp4'
   p.locator('#clipView').click()
   p.wait_for_function("()=>{let v=document.querySelector('#soloVideo');return !v.paused && v.videoWidth===1920 && v.currentTime>0;}")
   assert p.locator('#soloPath').text_content()=='单镜/1706.mp4'
   p.locator('#soloLoop').check()
   assert p.locator('#soloVideo').evaluate('v=>v.loop&&v.duration===8')
   p.locator('#soloVideo').evaluate('v=>{v.currentTime=7.89}')
   p.wait_for_function("()=>document.querySelector('#soloVideo').currentTime<1.2")
   p.locator('#solo .close').click()
   p.wait_for_function("()=>{let v=document.querySelector('#soloVideo');return !v.hasAttribute('src')&&v.paused}")
   with p.expect_popup(timeout=20000)as pp:p.locator('#clipGet').click()
   tab=pp.value;tab.wait_for_selector('video',timeout=15000)
   tab.evaluate('()=>{let v=document.querySelector("video");v.muted=true;v.currentTime=4.45;v.play().catch(()=>{});}')
   tab.wait_for_function('()=>{let v=document.querySelector("video");return v.readyState>=2&&v.videoWidth===1920&&!v.seeking&&v.currentTime>=4.45&&!v.paused}',timeout=16000)
   val=tab.evaluate('()=>{let v=document.querySelector("video");v.pause();return [v.duration,v.videoWidth,v.videoHeight,decodeURIComponent(location.pathname).split("/").slice(-2).join("/")]}')
   tab.close();assert val==[8,1920,1080,'单镜/1706.mp4'],val
   for w,h in [(1440,920),(390,844),(320,720)]:
    p.set_viewport_size(dict(width=w,height=h))
    p.locator('#clipGet').scroll_into_view_if_needed()
    p.screenshot(path=logdir/(str(w)+'.png'))
    for selector in ['#clipGet','#clipDesc','#clipView']:
     box=p.locator(selector).bounding_box();assert box and box['x']>=0 and box['x']+box['width']<=w+1
   print('inline + loop + original opens',val,flush=True)
   if scan:
    report=p.evaluate('''async jobs=>{
     async function media([id,dur]){
      const b=document.createElement('video');b.preload='auto';b.muted=true;b.playsInline=true;
      let ready=new Promise((ok,bad)=>{
       let timer=setTimeout(()=>bad(new Error(id+' timeout')),25000);
       b.onloadeddata=()=>{clearTimeout(timer);ok([id,b.videoWidth,b.videoHeight,b.duration,dur])};
       b.onerror=()=>bad(new Error(id+' file '+b.error.message))});
      document.body.appendChild(b);b.src='单镜/'+id+'.mp4';b.load();
      const r=await ready;b.pause();b.removeAttribute('src');b.load();b.remove();return r
     }
     const all=[];for(let i=0;i<jobs.length;i+=3){all.push(...await Promise.all(jobs.slice(i,i+3).map(media)))}return all
    }''',[[s['id'],s['dur']]for s in json.loads((WD/'story.json').read_text(encoding='utf8'))['shots']])
    print('media',len(report),'errors',len(errors),'network',len(network),'missing',len(missing),flush=True)
    (logdir/'metadata.json').write_text(json.dumps(report,indent=1),encoding='utf8')
    assert len(report)==126 and all(x[1:3]==[1920,1080]and x[3]==x[4] for x in report)
   assert not errors and not network and not missing,(errors[:3],missing[:3])
  finally:br.close()
if __name__=='__main__':playclip(DEMO,WORK/'clip',True)

