from playwright.sync_api import sync_playwright
from pathlib import Path
import sys,json
with sync_playwright() as p:
 b=p.chromium.launch(headless=True)
 page=b.new_page(viewport={'width':1160,'height':740})
 errors=[]
 page.on('pageerror',lambda e:errors.append(str(e)))
 page.goto("http://127.0.0.1:8088/")
 page.wait_for_selector('#health-pill[data-state=ready]',timeout=180000)
 print(page.locator("body").inner_text()[:330],flush=True)
 assert page.locator('#style').input_value()=='rp' and page.locator('#heretic').is_checked()
 for mode in ('rp','zh','plain'):
  page.locator('#style').select_option(mode)
  page.locator('#heretic').set_checked(mode=='rp')
  page.locator('#clear-btn').click()
  page.locator('#prompt-input').fill("只写一句话，描写雨夜的小书店。")
  with page.expect_request("**/v1/chat/completions") as req:page.locator('#send-btn').click()
  assert req.value.post_data_json['style']==mode
  page.wait_for_function("document.querySelector('#send-btn').innerText==='发送' && document.querySelector('.meta-line')?.innerText.includes('耗时')",timeout=150000)
  text=page.locator('#chat-list').inner_text()
  print(mode,text[-230:],flush=True)
  assert "请求失败" not in text and '未收到' not in text
  if mode=='rp':page.screenshot(path=str(Path(__file__).parent/'网页验收.png'))
 page.reload()
 assert page.locator('#style').input_value()=='plain' and not page.locator('#heretic').is_checked()
 page.set_viewport_size({'width':390,'height':800})
 assert page.evaluate('document.documentElement.scrollWidth<=window.innerWidth')
 assert not errors,errors
 print('PASS')
 if 'exit' in sys.argv:
  page.on('dialog',lambda d:d.accept())
  page.locator('#exit').click()
  page.wait_for_function("document.querySelector('#health-text').innerText==='已退出'")
  print('exit OK')
 b.close()
