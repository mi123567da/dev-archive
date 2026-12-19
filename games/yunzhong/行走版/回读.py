from 测路 import *
from tempfile import TemporaryDirectory
import subprocess,zipfile,shutil,ast
def sha(f):return hashlib.sha256(f.read_bytes()).hexdigest()
assert final and not packed
qa=out
archive=root/'云钟行走14-候选工程.zip'
record=json.loads((qa/'工程包校验.json').read_text('utf8'))
result={'zip':sha(archive),'page':record['candidate']}
assert result['zip']==record['zip']
with TemporaryDirectory(prefix='独立回读-',dir=temp) as td:
 target=Path(td).resolve()
 assert target.parent==temp.resolve() and target.name.startswith('独立回读-')
 game=target/'云钟行走14'
 with zipfile.ZipFile(archive) as z:
  assert all((target/k).resolve().is_relative_to(game) for k in z.namelist())
  z.extractall(target)
 for line in (game/'SHA256SUMS.txt').read_text('utf8').splitlines():
  digest,path=line.split('  ',1);assert sha(game/path)==digest,path
 html=game/'双击游玩.html'
 assert sha(html)==result['page']
 result['extracted']=len(record['contents'])
 for f in (game/'复验脚本').glob('*.py'):ast.parse(f.read_text('utf8'))
 assert (game/'源码/three-LICENSE.txt').is_file() and (game/'构建工具/meshoptimizer/LICENSE.md').is_file()
 flags=subprocess.CREATE_NO_WINDOW|subprocess.BELOW_NORMAL_PRIORITY_CLASS
 cmd=[sys.executable,'-B','-X','utf8','-c',"import 测路 as m; assert m.packed and m.paths['B'].is_file() and m.final and m.out.name=='行走版'"]
 subprocess.run(cmd,cwd=game/'复验脚本',check=True,creationflags=flags)
 errors=[]
 with sync_playwright() as pw:
  await_slot()
  browser=start(pw)
  try:
   page=browser.new_page(viewport={'width':940,'height':570},offline=True)
   lower()
   page.on('pageerror',lambda err:errors.append(str(err)[:150]))
   page.on('request',lambda req:errors.append('external') if req.url.startswith('http') else None)
   page.set_default_timeout(120000)
   page.goto(html.as_uri(),wait_until='domcontentloaded');lower()
   page.wait_for_function('document.getElementById("loader").hidden')
   assert page.evaluate("!window.demo&&localStorage.length===0")
   page.evaluate("document.getElementById('start').click()")
   page.evaluate("document.getElementById('guide').click()")
   page.wait_for_function("!document.getElementById('interact').hidden")
   assert '渡云钟' in page.locator('#interact').text_content()
   page.evaluate("document.getElementById('interact').click()")
   result['firstBell']=page.evaluate("JSON.parse(localStorage.getItem('cloudbell.adventure.travel.v1')).stage")
   assert result['firstBell']==1
   page.screenshot(path=qa/'解压第一钟.png')
   page.close()
   await_slot()
   page=browser.new_page(viewport={'width':1340,'height':840},offline=True);lower()
   page.on('pageerror',lambda err:errors.append(str(err)[:150]))
   page.on('request',lambda req:errors.append('external') if req.url.startswith('http') else None)
   page.goto((game/'实测/行走实测.html').as_uri(),wait_until='load')
   result['title']=page.title()
   page.evaluate("document.querySelector('details').open=true")
   result['pictures']=page.evaluate("""async()=>{let a=[...document.images];await Promise.all(a.map(i=>{i.loading='eager';return i.decode()}));return a.filter(i=>i.naturalWidth>0).length}""")
   assert result['pictures']==71
   page.screenshot(path=qa/'核对报告.png')
   for width,height in [(1340,840),(390,844)]:
    page.set_viewport_size({'width':width,'height':height});page.wait_for_timeout(150)
    assert page.evaluate("document.documentElement.scrollWidth<=innerWidth+1")
   assert not errors,errors
   result.update(reportDesktop=True,reportNarrow=True,errors=errors)
  finally:browser.close()
 subprocess.run([shutil.which('node'),'build.cjs'],cwd=game/'源码',check=True,creationflags=flags)
 result['rebuilt']=sha(html)
 assert result['rebuilt']==record['candidate']
 assert target.resolve().parent==temp.resolve()
(qa/'重建与解压启动.json').write_text(json.dumps(result,indent=2,ensure_ascii=False),'utf8')
print(result)
