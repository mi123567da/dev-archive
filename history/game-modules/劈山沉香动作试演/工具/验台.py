from 本机浏览 import R,O,local
import json,time
checks=[]
def test(value,name):
 if not value: raise AssertionError(name)
 checks.append(name)
def snap(p,name):
 p.screenshot(path=str(O/(name+'.png')),full_page=False)
def at(p,k,n):
 p.evaluate('([k,n])=>{lab.select(k,false);lab.seek(n)}',[k,n])
with local() as p:
 p.locator('#play').click()
 test(not p.evaluate('lab.state.run'),'暂停')
 p.locator('#strip button').nth(1).click()
 test(p.evaluate("lab.state.frame===2 && !lab.state.run"),'第二张姿势停在第 2 步')
 p.locator('button[data-move="1"]').click()
 test(p.evaluate('lab.state.frame')==3,'向前步进')
 p.keyboard.press('ArrowLeft')
 test(p.evaluate('lab.state.frame')==2,'向后步进')
 p.locator('#speed').select_option('1')
 test(p.evaluate('lab.state.speed')==1,'原速')
 p.locator('#play').click()
 test(p.evaluate("""async()=>{let n=lab.state.frame;for(let i=0;i<40;i++){await new Promise(requestAnimationFrame);if(n!==lab.state.frame)return true}return false}"""),'恢复后推进')
 p.locator('#play').click()
 test(p.evaluate("""async()=>{let n=lab.state.frame;for(let i=0;i<5;i++)await new Promise(requestAnimationFrame);return n===lab.state.frame}"""),'暂停不漂移')
 for r in ['bg','pins','follow']:
  p.locator('#'+r).uncheck()
  test(not p.evaluate('lab.state.'+('markers' if r=='pins' else r)),r+' 可关闭')
  p.locator('#'+r).check()
 p.locator('#speed').select_option('.25')
 p.locator('#refBtn').click()
 for id in ['P01','P01b','P02a','P02L']:
  p.locator('[data-ref="'+id+'"]').click()
  test(p.evaluate("async()=>{let im=document.getElementById('sheet');await im.decode();return im.naturalWidth>1500}"),id+' 原图可读')
  if id=='P01b':snap(p,'转面与表情')
 p.keyboard.press('Escape')
 p.locator('#tabNotes').click()
 test(p.locator('#help').is_visible(),'说明可打开')
 p.locator('#help [data-close]').click()
 for j in ['P03','P18','P02']:
  p.locator('[data-job="'+j+'"]').click()
  test(p.evaluate("lab.scenes[lab.state.key].job") == j,j+' 导航')
  ids=p.locator('#clips button').evaluate_all('(a)=>a.map(b=>b.dataset.id)')
  for k in ids:
   p.locator('#clips [data-id="'+k+'"]').click()
   p.evaluate('lab.running(false)')
   test(p.evaluate("k=>lab.state.key===k&&document.getElementById('seek').max==lab.scenes[k].rows.length-1",k),k+' 时间范围')
   test(p.evaluate("""k=>lab.scenes[k].rows.every(q=>{
    let a=lab.frames[q.k][q.i],im=pic(q);
    return im.complete && im.naturalWidth===a.size && Number.isFinite(q.fx) && Number.isFinite(q.oy)
   })""",k),k+' 全部姿势和测点可用')
   p.locator('#strip button').last.click()
   test(p.evaluate("!lab.state.run && document.querySelector('#strip button[aria-current=true]')===document.querySelector('#strip button:last-child')"),k+' 末张可定位')
 at(p,'mapSword',13)
 test(p.locator('#offH').text_content()=='未绑定' and p.locator('.dot1').text_content()=='剑柄','地表剑身隐藏未绑定副手')
 at(p,'mapInterrupt',18)
 test('受击被遮' in p.locator('#event').text_content() and p.locator('.dot2').text_content()=='弦扣','遮挡提示与弓点')
 test(p.evaluate("assets.every(a=>a.complete&&a.naturalHeight>0)"),'包含武器的所有图均能解码')
 for w,h in [[1440,900],[1280,720],[960,540],[390,844]]:
  p.set_viewport_size({'width':w,'height':h})
  p.evaluate("window.scrollTo(0,0)")
  for k,n in [('sample',0),('sampleL',4),('mapAxe',22),('mapSword',13),('mapShoot',8),('mapInterrupt',18),('axe',23),('interrupt',18),('wallKick',39),('double',32),('glide',61)]:
   at(p,k,n)
   test(p.evaluate('document.documentElement.scrollWidth <= innerWidth+1'),str(w)+' '+k+' 无页面横溢')
   if (w in (960,1280) and k in ('sample','axe','wallKick','double')) or (w==1440 and k in ('sampleL','interrupt','glide','sample','mapAxe','mapSword','mapShoot','mapInterrupt')) or (w==390 and k=='sample'):
    snap(p,k+'-'+str(w))
  if w in (1280,960):
   p.locator('#size').select_option(str(w))
   test(p.evaluate("w=>screenCanvas.width===w && screenCanvas.height===w*9/16",w),str(w)+' 原尺像素尺寸')
   for k,n in [('sample',0),('run',0),('wallKick',40),('double',32),('axe',23)]:
    at(p,k,n);p.evaluate("window.scrollTo(0,0)");snap(p,'原尺-'+k+'-'+str(w))
   p.locator('#size').select_option('0')
 print('UI checks:',len(checks))
 (O/'验台.json').write_text(json.dumps({'checks':checks,'count':len(checks)},ensure_ascii=False,indent=2),'utf8')
