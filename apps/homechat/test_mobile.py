from playwright.sync_api import sync_playwright
import time,sys
with sync_playwright() as w:
 browser=w.chromium.launch(channel='chrome',args=['--no-proxy-server'])
 for host in (['https://chat.example.invalid/'] if 'public' in sys.argv else ['http://127.0.0.1:18747/']):
  page=browser.new_page(viewport={'width':360,'height':780},is_mobile=True,has_touch=True)
  page.set_default_timeout(55000)
  static=[];errors=[]
  page.on('request',lambda req:static.append(req.resource_type) if req.url.startswith('http') and req.resource_type in ('script','stylesheet','image','font') else None)
  page.on('pageerror',lambda e:errors.append(str(e)[:50]))
  t=time.monotonic()
  resp=page.goto(host,wait_until='domcontentloaded')
  first=time.monotonic()-t
  assert resp.status==200 and "sha256-" in resp.headers['content-security-policy']
  page.locator('#code').wait_for()
  ready=time.monotonic()-t
  assert not errors and not static,(errors,static)
  assert page.evaluate("glyphCheck.complete && glyphCheck.naturalWidth>0 && [...document.images].every(i=>i.naturalWidth>0) && !document.documentElement.classList.contains('fallback')")
  print('PASS', 'public' if host.startswith('https') else 'local','HTML',round(first,2),'s, pairing',round(ready,2),'s, separate static asset requests',len(static),'encoding',resp.headers.get('content-encoding','identity'),flush=True)
  page.request.post(host+'api/logout',headers={'X-Home':'1'},data={})
 browser.close()
