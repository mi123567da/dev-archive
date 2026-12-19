import sys,os,json
from pathlib import Path
from contextlib import closing
root=Path(__file__).resolve().parent
os.chdir(root)
for k in ('TMP','TEMP','TMPDIR'):os.environ[k]=str(root/'运行临时')
for k in ('DEBUG','PWDEBUG'):os.environ.pop(k,None)
v=sys.argv[1]
sys.path.insert(0,str(root/('副本' if v=='after' else '备份-修改前')/'tests'))
import ui
folder=root/'实测'/v
facts={}
def record():
 (folder/'live.json').write_text(json.dumps(facts,ensure_ascii=False,indent=1),encoding='utf8')
def shot(n):
 p.screenshot(path=folder/(n+'.jpg'),type='jpeg',quality=92,animations='disabled')
with ui.demo() as url,ui.sync_playwright() as pw,closing(pw.chromium.launch(headless=True,args=['--disable-background-networking','--no-proxy-server','--host-resolver-rules=MAP * ~NOTFOUND, EXCLUDE 127.0.0.1'])) as browser:
 with closing(browser.new_context(viewport={'width':1024,'height':600},reduced_motion='reduce')) as ctx:
  p=ctx.new_page()
  run=ui.Run(p,1280,'gale','stage',[])
  run.start(url)
  p.keyboard.press('e')
  run.visible('#toast-container .toast')
  shot('summon-at-end')
  p.keyboard.press('F7')
  run.visible('#result-back')
  facts['resultStale']='召唤风灵' in p.locator('#toast-container').inner_text()
  shot('settlement-immediate')
  facts['settlementErrors']=dict(run.errors)
  record()
  print(facts,flush=True)
  p.close()
  if v=='before': sys.exit(0)
  p=ctx.new_page()
  run=ui.Run(p,1280,'gale','stage',[])
  run.start(url)
  p.set_default_timeout(16000)
  p.evaluate("""()=>{
   window.edges=[];
   const el=document.getElementById('season-banner');
   const read=()=>{const prev=edges.at(-1), visible=!el.classList.contains('hidden');
    if(!prev||prev.visible!==visible||prev.id!==el.dataset.season)
     edges.push({visible,id:el.dataset.season,at:performance.now(),text:el.innerText})};
   new MutationObserver(read).observe(el,{attributes:true,attributeFilter:['class','data-season']});
   read()
  }""")
  def visible(season):
   p.locator('#season-banner[data-season='+season+']:visible').wait_for()
  p.keyboard.press('F1')
  visible('summer')
  shot('summer')
  p.wait_for_timeout(600)
  p.keyboard.press('p')
  run.visible('#stage-hold[aria-pressed=true]')
  p.locator('#season-banner').wait_for(state='hidden')
  shot('pause')
  p.wait_for_timeout(500)
  p.keyboard.press('p')
  run.visible('#stage-hold[aria-pressed=false]')
  visible('summer')
  shot('resume')
  p.keyboard.press('F2')
  run.visible('#choice-cards button:nth-child(3):enabled')
  assert not p.locator('#season-banner').is_visible()
  shot('freeze-choice')
  p.keyboard.press('Digit2')
  p.locator('#choice-modal').wait_for(state='hidden')
  visible('summer')
  shot('resume-choice')
  p.locator('#season-banner').wait_for(state='hidden',timeout=16000)
  edges=p.evaluate('edges')
  duration=sum(b['at']-a['at'] for a,b in zip(edges,edges[1:]) if a['visible'] and a['id']=='summer')
  print(edges,duration,flush=True)
  facts.update(edges=edges,visibleMs=duration)
  record()
  assert 4850<duration<5150
  # Restart the stage for the rapid replacement run to avoid natural level-up pauses.
  p.close()
  p=ctx.new_page()
  run=ui.Run(p,1280,'gale','stage',[])
  run.start(url)
  p.set_default_timeout(11000)
  p.evaluate("window.edges=[]")
  for season in ['summer','autumn','winter','spring']:
   reply=run.director('F1','teleportSeason')
   assert reply.get('season')==season
   p.wait_for_selector('#season-banner[data-season='+season+']',state='attached')
   p.wait_for_selector('#season-banner:visible,#choice-modal:visible')
   if p.locator('#choice-modal').is_visible():
    run.visible('#choice-cards button:nth-child(1):enabled')
    p.keyboard.press('Digit1')
   visible(season)
   p.evaluate("edges.push({id:document.querySelector('#season-banner').dataset.season,at:performance.now(),text:document.querySelector('#season-banner').innerText})")
   print(season,flush=True)
   shot(season)
  facts.update(allEdges=p.evaluate('edges'),errors=dict(run.errors))
  p.keyboard.press('F7')
  run.visible('#result-back')
  facts['bannerAtEnd']=p.locator('#season-banner').is_visible()
  record()
  assert not facts['resultStale'] and not facts['errors'] and not facts['bannerAtEnd']
  print('live OK')
