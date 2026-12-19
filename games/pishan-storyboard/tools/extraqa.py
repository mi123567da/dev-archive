from uiqa import *
from webbook import ID,LAB,DOC,TRIALS,ART
import re,csv,math,functools,io
from urllib.parse import urlsplit,urljoin
from lxml import html as lh
from pathlib import Path
from xml.etree import ElementTree as ET
import unicodedata
U=WORK/'theatre';U.mkdir(exist_ok=True)
pages=[DEMO/'打开礼物.html',DEMO/'开拍清单.html',TRIALS/'Flow试拍笔记.html']
def clean_links():
 files=list(DEMO.rglob('*'));out={'docs':0,'svg':0,'links':0}
 bad=[]
 def inspect(pt,x):
  if not x or x.startswith(('#','data:','blob:','javascript:','https:', 'http:')):return
  x=unquote(x.split('#')[0]);target=(pt.parent/x).resolve()
  if (not target.is_relative_to(DEMO)) or not target.exists():bad.append((pt.name,x))
  out['links']+=1
 for f in files:
  if not f.is_file():continue
  if f.suffix.lower() =='.html':
   dom=lh.fromstring(f.read_text(encoding='utf8'))
   for v in dom.xpath('//*[@href]/@href|//*[@src]/@src|//*[@data-film]/@data-film|//*[@poster]/@poster'):inspect(f,v)
   for css in dom.xpath('//style/text()'):
    for x in re.findall(r'url\([\'"]?([^\)\'"]+)',css):inspect(f,x)
   out['docs']+=1
  if f.suffix=='.md':
   for m in re.findall(r'\]\((.*?)\)',f.read_text(encoding='utf8')):inspect(f,m)
  if f.suffix=='.svg':
   elem=ET.parse(f).getroot();out['svg']+=1
   for e in elem.iter():
    for k,v in e.attrib.items():
     if k.endswith('href'):inspect(f,v)
 for nm in ['links','flow']:
  for d in json.loads((WD/'数据.json').read_text(encoding='utf8'))[nm]:inspect(DEMO/'导演手册.html',d['url'])
 print(out,'missing',len(bad),bad[:5],flush=True)
 assert not bad
 return out
def goto(p,k):
 p.goto(pages[k].as_uri());p.evaluate('document.fonts.ready')
 assert p.evaluate('Array.from(document.querySelectorAll("video,audio")).every(e=>e.paused)')
def check_anc(p,file):
 a=p.evaluate("Array.from(document.querySelectorAll('a[href]')).map(a=>a.getAttribute('href'))")
 bad=[k for k in a if not k.startswith(('#','http','data:')) and not (file.parent/unquote(k.split('#')[0])).resolve().exists()]
 assert not bad,bad
def video(p,sec,sel='#player',d=None):
 p.wait_for_function("([s,t])=>{const e=document.querySelector(s);return e.error||(!e.paused&&e.readyState>=2&&!e.seeking&&e.currentTime>=t-.10)}",arg=[sel,sec],timeout=13000)
 r=p.eval_on_selector(sel,'v=>{v.pause();return [v.currentTime,v.duration,v.videoWidth,v.error?.message,decodeURIComponent(v.src)]}')
 assert abs(r[0]-sec)<1.8 and not r[3],r
 if d!=None:assert r[1]==d,(r,d)
 return r
def playloop(p,file):
 p.evaluate('Array.from(document.images).forEach(im=>im.loading="eager")')
 p.wait_for_function('Array.from(document.images).every(x=>x.complete&&x.naturalWidth>0)')
 count=p.locator('button[data-film]').count();ts=[]
 for j in range(count):
  b=p.locator('button[data-film]').nth(j)
  f=b.get_attribute('data-film');at=float(b.get_attribute('data-seek')or 0);b.click()
  r=video(p,at);assert r[4].endswith(f.split('/')[-1])
  assert r[1]=={'劈山.mp4':924,'两道门.mp4':16,'先听见刀.mp4':60,'同秒四格.mp4':8,'门槛.mp4':240}[f.split('/')[-1]]
  ts.append(at)
  p.locator('#cinema .x').click()
  p.wait_for_function('!document.getElementById("player").getAttribute("src")')
 check_anc(p,file)
 return ts
def theatre(br):
 c=context(br);p=c.new_page()
 goto(p,0);r=playloop(p,pages[0])
 p.locator('audio').evaluate('v=>v.play()')
 aud=video(p,0,'audio')
 assert aud[1]>10
 goto(p,2);v=playloop(p,pages[2])
 orig=json.loads((WD/'flowprompt.json').read_text(encoding='utf8'))
 for x in orig:
  k=x['id'];u=p.locator(f'[data-which="{k}"]');u.click();p.locator('#copy').click()
  expect=x['prompt'];eq(p.evaluate('window.testValue'),expect);eq(p.locator('#text').text_content(),expect)
  assert p.locator('#solo').get_attribute('href').endswith(k+'.mp4')
  p.locator('#original').evaluate('v=>v.play()');sr=video(p,0,'#original',8 if k=='A01' else 8.010884)
  assert sr[4].endswith(k+'.mp4')
  check_anc(p,pages[2])
 log('放映页和试拍原片',{'入口':r,'配乐':aud[1],'短片':v,'五条实投词与原片':len(orig)});c.close()
def listtest(br):
 ctx=context(br);p=ctx.new_page();goto(p,1)
 sheets=p.evaluate('D.shots')
 full=json.loads((WD/'tmp/take-data.json').read_text(encoding='utf8'))
 assert sheets==[x for x in full if x['tier']in 'AB']
 checks=[]
 for st,stat in [('none',['0 镜','00:00','0 条','00:40 / 10:00']),('a',['23 镜','02:51','23 条','03:44 / 10:00']),('ab',['63 镜','07:40','64 条','09:12 / 10:00']),('four',['4 镜','00:28','4 条','01:12 / 10:00'])]:
  p.locator(f'button[data-set={st}]').click()
  rec=[p.locator('#'+x).text_content()for x in ['use','sum','tries','budget']]
  eq(rec,stat);checks.append(rec)
  if st!='none':
   with p.expect_download(timeout=12000) as download:p.locator('#getcsv').click()
   csvtxt=Path(download.value.path()).read_text(encoding='utf-8-sig')
   a=list(csv.reader(io.StringIO(csvtxt)));eq(len(a)-1,int(stat[2].split()[0]))
   assert len(a[0])==10
   ex={x['id']:x['take']for y in sheets for x in y['clips']}
   assert all(row[-1].strip()==ex[row[0]].strip()for row in a[1:])
   if st=='four':
    with p.expect_download()as download:p.locator('#get').click()
    txt=Path(download.value.path()).read_text(encoding='utf-8-sig')
    assert all(ex[i]in txt for i in ['1904','0501','1706','1707'])
 p.locator('.calc summary').click();p.locator('#cost').fill('17.25')
 eq(p.locator('#credit').text_content(),'估计新用 69 点')
 p.locator('#filter').select_option('pick');eq(p.locator('.it').count(),4)
 assert p.locator('[data-pick="1706"]').is_checked();p.locator('[data-pick="1706"]').click();eq(p.locator('[data-pick="1706"]').count(),0);eq(p.locator('.it').count(),3)
 p.locator('#reset').click()
 p.locator('#search').fill('１７０６');eq(p.locator('.it').count(),1)
 p.locator('[data-show="1706"]').click();p.locator('#addThis').click();eq(p.locator('#use').text_content(),'4 镜')
 p.locator('#copyBase').click();eq(p.evaluate('window.testValue'),ID['1706']['prompt'])
 p.locator('#detail [data-film]').click();video(p,750,d=924);p.keyboard.press('Escape')
 p.locator('#search').fill('抹香鲸跳水');eq(p.locator('.it').count(),0)
 p.locator('#reset').click()
 r=p.evaluate("""async()=>{let n=0,c=0;
 for(const s of D.shots){
  document.querySelector('[data-show="'+s.id+'"]').click();
  const figs=all('#detail .refstrip img');if(figs.length!==s.refs.length)throw Error('refs '+s.id);
  await Promise.all(figs.map(i=>i.decode()));n+=figs.length;
  for (let j=0;j<s.clips.length;j++){
   document.querySelector('[data-copyn="'+j+'"]').click();
   if(window.testValue!==s.clips[j].take)throw Error(s.id);c++;
  }
  $('copyBase').click();if(window.testValue!==s.prompt)throw Error('base '+s.id)
 }
 return [n,c]}""")
 eq(r[1],64)
 for i in ['legacy','denied']:
  p.evaluate('v=>{window.testCopy=v;window.testValue=""}',i)
  p.locator('#copyBase').click()
  if i=='legacy':eq(p.evaluate('window.testValue'),sheets[-1]['prompt'])
  else:
   eq(p.locator('#copytext').input_value(),sheets[-1]['prompt']);p.keyboard.press('Escape')
 check_anc(p,pages[1]);ctx.close()
 log('勾选、预算、导出、全部固定词与原词',{'预算':checks,'用图和八秒词':r})
def layout(br):
 sizes=[(320,568),(360,740),(375,667),(390,844),(430,930),(540,690),(650,725),(700,940),(720,748),(740,360),(768,1024),(820,1180),(844,390),(920,716),(1024,768),(1280,720),(1440,900),(1920,1080),(2500,1330)]
 ctx=context(br);p=ctx.new_page();problems=[]
 for j,file in enumerate(pages):
  goto(p,j)
  for w,h in sizes:
   p.set_viewport_size({'width':w,'height':h});p.evaluate('document.fonts.ready')
   violations=p.evaluate("""() => {
   let bad=[];
   if(document.documentElement.scrollWidth>innerWidth+1)bad.push('page width');
   for(let e of document.querySelectorAll('button,.row,video,nav,.group,section,.intro,.mast,h1,h2,p,.kicker,.toc,article,figcaption,pre,.counter,summary,label,.index a')){
    if (!e.offsetWidth||e.offsetParent===null)continue;
    let r=e.getBoundingClientRect();
    if (e.clientWidth>0&&e.scrollWidth>e.clientWidth+3)bad.push([e.tagName,e.className,Math.round(e.scrollWidth-e.clientWidth)]);
    if (r.right>innerWidth+3||r.left< -3)bad.push([e.tagName,r.left,r.right])
   }return bad}""")
   if violations:problems.append((j,w,violations[:4]))
  p.set_viewport_size({'width':390,'height':844})
  p.screenshot(path=U/('actual'+str(j)+'.png'))
 print('viewports',len(sizes)*3,'issues',len(problems),problems[:12],flush=True)
 (U/'layout-facts.json').write_text(json.dumps(problems,ensure_ascii=False),encoding='utf8')
 ctx.close();assert not problems
 log('附页布局数',len(sizes)*3)
def touch(br):
 c=context(br,390,844,True);p=c.new_page()
 goto(p,0);p.locator('#playFilm').tap();video(p,0,d=924);p.locator('#cinema .x').tap()
 p.locator('.othercut').tap();video(p,0,d=240);p.locator('#cinema .x').tap()
 p.locator('.toc button').last.tap();video(p,817,d=924);p.locator('#cinema .x').tap()
 goto(p,1);p.locator('[data-set=ab]').tap();eq(p.locator('#budget').text_content(),'09:12 / 10:00')
 p.locator('#search').fill('1502');p.locator('[data-show="1502"]').tap();p.locator('[data-copyn="1"]').tap()
 assert '换成你' in p.evaluate("window.testValue")
 p.locator('#backlist').tap();p.locator('#reset').tap();p.locator('#filter').select_option('B');eq(p.locator('.it').count(),40)
 goto(p,2);p.locator('[data-which=A02]').tap();p.locator('#copy').tap();eq(p.evaluate('window.testValue'),(TRIALS/'实投提示词/A02.txt').read_text(encoding='utf-8-sig').strip())
 c.close();log('手机触屏',True)
if __name__=='__main__':
 log('内链和矢量解析',clean_links())
 with sync_playwright()as pw:
  br=open_browser(pw)
  try:
   for tst in (sys.argv[1:]or['theatre','listtest','touch','layout']):
    globals()[tst](br)
    assert not errors and not network and not missing,(errors[:5],network[:5],missing[:5])
    (U/(tst+'.json')).write_text(json.dumps(report,ensure_ascii=False,indent=1),encoding='utf8')
  finally:
   print('uncaught',errors[:4],'network',network[:3],'missing',missing[:3],flush=True)
   br.close()

