from uiqa import *
from PIL import Image
def capture(names):
 screen=WORK/'theatre'
 screen.mkdir(exist_ok=True)
 with sync_playwright() as pw:
  br=open_browser(pw)
  ctx=context(br);p=ctx.new_page()
  for label,nm in zip(['list','flow','home'],['开拍清单','两道门/Flow试拍笔记','打开礼物']):
   if names and label not in names:continue
   for w,h in [(1440,920),(390,844)]:
    p.set_viewport_size({'width':w,'height':h});p.goto((DEMO/(nm+'.html')).as_uri());p.evaluate('document.fonts.ready');p.wait_for_timeout(350)
    dst=screen/(label+str(w)+'.jpg')
    p.screenshot(path=dst,quality=91,animations='disabled')
    im=Image.open(dst);im.thumbnail((940,763),Image.Resampling.LANCZOS);im.save(screen/(label+str(w)+'s.jpg'),quality=94)
    print(label,w,p.evaluate("([document.querySelector('body').scrollWidth,document.fonts.check('24px Print'), document.fonts.check('14px Book')])"))
    if label=='list':p.locator('#detail').scroll_into_view_if_needed();p.screenshot(path=screen/('detail'+str(w)+'.jpg'),quality=91)
  ctx.close();br.close()
 print('uncaught',errors[:2],'network',network[:2],'missing',missing[:2],flush=True)
if __name__=='__main__':capture(sys.argv[1:])

