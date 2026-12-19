from playwright.sync_api import sync_playwright
from pathlib import Path
from PIL import Image
with sync_playwright() as p:
 b=p.chromium.launch()
 for w,h,z in [(1280,800,2),(800,1280,2),(1024,600,1.5),(360,728,2),(320,640,2),(800,360,2),(360,728,1),(1280,800,1)]:
  page=b.new_page(viewport={'width':w,'height':h},has_touch=True,color_scheme='dark');page.set_default_timeout(3500);page.goto(Path('assets/index.html').resolve().as_uri());page.on('pageerror',lambda exc:print(exc));
  if z!=1:page.evaluate('''factor=>{const sizes=Array.from(document.querySelectorAll('body,body *'),e=>[e,parseFloat(getComputedStyle(e).fontSize)]);for(let [e,s] of sizes)e.style.fontSize=s*factor+'px'}''',z)
  def check():return page.evaluate('''()=>[document.documentElement.scrollWidth,document.documentElement.scrollHeight,...[...document.querySelectorAll('.top,.stage,.slot,.card,.dialog,button,.tag,.dialog input,.drawer-body')].filter(e=>e.clientWidth && (e.scrollWidth>e.clientWidth+2||e.tagName==='BUTTON'&&e.scrollHeight>e.clientHeight+2)).map(e=>e.id||e.className||e.textContent.slice(0,5))]''')
  print(w,h,z,'intro',check(),flush=True);page.click('#startPlaying');page.click('[data-k="1"]',click_count=4);print('entry',check());page.click('#submitGuess');page.wait_for_selector('[data-feedback="1"]:enabled');print('feedback',check());page.screenshot(path=f'{w}-{z}.png',full_page=True);page.click('[data-feedback="1"]');page.click('#openRecords');page.click('#closeDrawer');page.click('[data-k="0"]',click_count=4);page.click('#submitGuess');page.click('[data-feedback="4"]');page.wait_for_selector('#ending');print('end',check());page.click('#endAgain');page.close()
 b.close()
