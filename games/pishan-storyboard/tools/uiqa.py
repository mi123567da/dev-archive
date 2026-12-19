"""Run the exact build command, then open only the local fixture in an isolated, muted browser."""
from ink import WD,OUT
DEMO=OUT
TEMP=WD/'tmp'/'offcheck'
WORK=WD/'screening'/'web'
for d in [TEMP,WORK]:d.mkdir(exist_ok=True,parents=True)
def open_browser(pw):
    return pw.chromium.launch(headless=True,downloads_path=TEMP,
        args=['--mute-audio','--disable-background-networking','--no-first-run','--disable-sync',
              '--disable-component-update','--disable-crash-reporter','--disable-breakpad','--no-default-browser-check',
              '--disable-features=MediaRouter','--disk-cache-dir='+str(TEMP/'cache')])

def screenshot(tab,name,full=False):
    tab.evaluate("document.fonts.ready")
    tab.wait_for_function("()=>Array.from(document.images).every(x=>x.complete)",timeout=10000)
    tab.screenshot(path=WORK/(name+'.jpg'),quality=92,full_page=full,animations="disabled")

from playwright.sync_api import sync_playwright
from pathlib import Path
import json
import hashlib
import subprocess
import sys
import time
from urllib.parse import unquote

HASH=lambda p:hashlib.sha256(Path(p).read_bytes()).hexdigest()
uri=(DEMO/'导演手册.html').as_uri()
errors=[]
network=[]
missing=[]
report={}
def log(label,value):
    print(label,value,flush=True)
    report[label]=value

# The host clipboard is deliberately never read or modified.
clipboard=r"""(()=>{
  window.testCopy='native'; window.testValue=''; window.testLegacy=0;
  Object.defineProperty(navigator,'clipboard',{configurable:true,value:{writeText:async value=>{
    if(window.testCopy!=='native') throw new Error('mock: rejected');
    window.testValue=value;
  }}});
  document.execCommand=function(action){
    const node=document.activeElement;
    if(action!=='copy'||window.testCopy!=='legacy'||node.tagName!=='TEXTAREA')return false;
    window.testValue=node.value.slice(node.selectionStart,node.selectionEnd);
    window.testLegacy++;
    return true;
  };
})();"""
def context(b,w=1440,h=900,touch=False):
    ctx=b.new_context(offline=True,locale='zh-CN',viewport={'width':w,'height':h},
        device_scale_factor=1,is_mobile=touch,has_touch=touch,accept_downloads=True,
        service_workers='block')
    ctx.add_init_script(clipboard)
    ctx.route("https://**/*",lambda route:route.abort("internetdisconnected"))
    ctx.route("http://**/*",lambda route:route.abort("internetdisconnected"))
    ctx.on('request',lambda r:network.append(r.url) if r.url.startswith(('http:',"https:","ws:","wss:")) else None)
    def fail(r):
        if r.failure not in ('net::ERR_ABORTED','net::ERR_FAILED') or 'mp4' not in r.url and r.failure!='net::ERR_ABORTED':
            missing.append([unquote(r.url.rsplit('/',1)[-1]),r.failure])
    ctx.on('requestfailed',fail)
    def observe(p):
        client=ctx.new_cdp_session(p)
        client.send('Network.enable')
        client.send('Network.emulateNetworkConditions',{"offline":True,"latency":0,"downloadThroughput":0,"uploadThroughput":0})
        p.on('pageerror',lambda e:errors.append(str(e)))
        p.on('console',lambda m:errors.append(m.text) if m.type=='error' and 'ERR_FILE_NOT_FOUND' not in m.text else None)
        p.set_default_timeout(8000)
    ctx.on('page',observe)
    return ctx

def eq(v,e):
    assert v==e, (v,e)
def waitvideo(p,second=0):
    p.wait_for_function("""start=>{
     const v=document.getElementById('movie');
     return !!v.error||(!v.seeking&&v.readyState>=2&&!v.paused&&v.currentTime>=start-.05);
    }""",arg=second)
    st=p.locator('#movie').evaluate("""v=>{v.pause();return [v.currentTime,v.duration,v.error?.message,decodeURIComponent(v.src)]}""")
    assert not st[2] and abs(st[0]-second)<2.5,st
    return st
def close(p,sel):
    p.locator(sel+' .close').click()
    p.locator(sel).wait_for(state='hidden')
def html(p,id):
    return p.locator('#'+id).text_content()

def desktop(b,s):
    ctx=context(b)
    p=ctx.new_page()
    p.goto(uri)
    eq(p.evaluate('navigator.onLine'),False)
    eq(p.evaluate('JSON.parse(document.getElementById("story").textContent)'),s)
    eq(p.locator('.row').count(),len(s['shots']))
    eq(p.locator('#stats b').all_text_contents(),['19','126','15:24'])
    eq(p.locator('#tiers time').all_text_contents(),['15:24','03:07','04:49','07:28'])
    screenshot(p,'初页1440')
    d={x['id']:x for x in s['shots']}
    for t in 'ABC':
        p.locator(f'[data-tier="{t}"]').click()
        eq(p.locator('.row').evaluate_all("rows=>rows.map(r=>r.dataset.id)"),[x['id'] for x in d.values() if x['tier']==t])
    p.locator('#reset').click()
    p.locator('#chapter').select_option('17')
    p.locator('[data-tier=A]').click()
    eq(p.locator('.row').count(),6)
    p.locator('#q').fill('锣面')
    eq(html(p,'code'),'1704')
    p.locator('#q').fill('绝不可能匹配的测试')
    assert p.locator('#none').is_visible() and p.locator('#sheet').is_hidden()
    p.locator('#resetAll').click()
    p.keyboard.press('/')
    eq(p.evaluate('document.activeElement.id'),'q')
    for val,expect in [('2-05','0205'),('205','0205'),('19.3','1903'),('１７０６','1706'),('不许去','0203'),('月牙形 缺口','0103')]:
        p.locator('#q').fill(val)
        eq(html(p,'code'),expect)
    p.keyboard.press('Enter')
    p.locator('[data-pin=retreat]').click()
    eq(html(p,'code'),'0205')
    eq(p.locator('.row').count(),126)
    screenshot(p,'门一1440')
    p.keyboard.press('ArrowRight')
    eq(html(p,'code'),'0206')
    p.keyboard.press('ArrowLeft')
    eq(html(p,'code'),'0205')
    p.locator('#strip .thumb').nth(1).click()
    eq(p.locator('#mainImg').get_attribute('src'),'参考图/RETREAT.png')
    p.locator('#svgTab').click()
    eq(p.locator('#mainImg').get_attribute('src'),'构图/0205.svg')
    p.locator('#photoTab').click()
    eq(p.locator('#mainImg').get_attribute('src'),'参考图/RETREAT.png')
    p.locator('#save').click()
    assert p.locator('#gallery').is_visible()
    eq(p.locator('#large').get_attribute('src'),'参考图/RETREAT.png')
    assert p.locator('#large').evaluate("e=>e.naturalWidth")>=1600
    screenshot(p,'保存原图')
    with p.expect_popup() as pop:
        p.locator('#saveLarge').click()
    raw=pop.value
    raw.wait_for_load_state('load')
    assert unquote(raw.url).endswith('/参考图/RETREAT.png'),raw.url
    assert raw.locator('img').evaluate('e=>e.naturalWidth')>=1600
    raw.close()
    p.locator('#magnify').click()
    assert p.locator('#canvas').evaluate('e=>e.scrollWidth>e.clientWidth')
    p.keyboard.press('ArrowRight')
    eq(p.locator('#large').get_attribute('src'),'构图/0205.svg')
    p.keyboard.press('Escape')
    p.locator('#compare').click()
    for n,arr in [(1,['参考图/RETREAT.png','参考图/BLOCK.png']),(0,['参考图/DOOR.png','参考图/ADVANCE.png']),(2,['构图/0205.svg','构图/1903.svg'])]:
        p.locator(f'[data-pair="{n}"]').click()
        eq(p.locator('#duet img').evaluate_all("a=>a.map(x=>x.getAttribute('src'))"),arr)
        screenshot(p,('首帧','尾帧','矢量')[n]+'对照')
    p.locator('#duet .stage').nth(1).click()
    eq(p.locator('#large').get_attribute('src'),'构图/1903.svg')
    p.keyboard.press('Escape')
    p.locator('#duet section').nth(1).locator('.rowCmd button').first.click()
    eq(html(p,'code'),'1903')
    eq(p.locator('#mainImg').get_attribute('src'),'构图/1903.svg')
    p.locator('[data-pin=strike]').click()
    eq(html(p,'code'),'1706')
    p.locator('#promptBox summary').click()
    eq(html(p,'prompt'),d['1706']['prompt'])
    for copy in ['native','legacy','denied']:
        p.evaluate('mode=>{window.testCopy=mode;window.testValue=""}',copy)
        p.locator('.headRight .copy').click()
        if copy=='denied':
            eq(p.locator('#manualText').evaluate('e=>e.value.slice(e.selectionStart,e.selectionEnd)'),d['1706']['prompt'])
            close(p,'#manual')
        else:
            eq(p.evaluate('window.testValue'),d['1706']['prompt'])
    eq(p.evaluate('window.testLegacy'),1)
    log("桌面选镜、照片、原图新页、门戏三态、复制三路径","通过")
    p.goto(uri)
    p.locator('#watch').click()
    eq(waitvideo(p)[1],s['duration'])
    close(p,'#cinema')
    p.locator('.openTrials').click()
    assert waitvideo(p)[3].endswith('两道门.mp4')
    assert p.locator('#locate').is_hidden()
    p.locator('#source').select_option('21')
    assert waitvideo(p)[3].endswith('两道门/先听见刀.mp4')
    close(p,'#cinema')
    p.locator('#openFiles').click()
    eq(p.locator('#fileList a').evaluate_all("list=>list.map(a=>a.getAttribute('href'))"),[t['url'] for t in s['links']])
    eq(p.locator('#fileList button').count(),6)
    p.locator('#fileList button').last.click()
    assert waitvideo(p)[3].endswith('Flow原片/B03.mp4')
    for i,t in enumerate(s['flow']):
        p.locator('#source').select_option(str(20+i))
        st=waitvideo(p)
        assert st[3].endswith(t['url']),(t,st)
        eq(st[1],[16,60,8,8.010884,8.010884][i])
    for c in s['chapters']:
        p.locator('#source').select_option(str(c['ch']))
        state=waitvideo(p)
        eq(state[1],c['dur'])
        assert state[3].endswith('分章/%02d.mp4'%c['ch'])
        eq(html(p,'locate').split()[1],'%02d01'%c['ch'])
    close(p,'#cinema')
    p.locator('[data-pin=block]').click()
    p.locator('#playChapter').click()
    eq(waitvideo(p)[1],107)
    p.locator('#movie').evaluate("v=>v.currentTime=13.5")
    p.wait_for_function("()=>document.querySelector('#locate').textContent.includes('1903')")
    p.locator('#locate').click()
    eq(html(p,'code'),'1903')
    p.locator('#compare').click()
    for i,second in enumerate([87,830]):
        p.locator('#duet section').nth(i).locator('.rowCmd button').last.click()
        waitvideo(p,second)
        close(p,'#cinema')
    close(p,'#compareBox')
    p.locator('[data-pin=strike]').click()
    p.locator('.fromHere').click()
    waitvideo(p,750)
    screenshot(p,'试播')
    p.locator('#movie').evaluate("v=>v.currentTime=759")
    p.wait_for_function("()=>document.querySelector('#locate').textContent.includes('1707')")
    p.locator('#locate').click()
    eq(html(p,'code'),'1707')
    p.wait_for_function("()=>!document.getElementById('movie').getAttribute('src')")
    p.reload()
    eq(html(p,'code'),'1707')
    log('分章播放、整片跳转、播放反查、两条试拍、链接', '通过 · 19 章')
    ctx.close()

def allshots(b,s):
    c=context(b)
    p=c.new_page()
    p.goto(uri)
    counts=p.evaluate(r"""async () => {
      const q=sel=>document.querySelector(sel);
      const story=JSON.parse(q('#story').textContent);
      const ok=(cond,msg)=>{if(!cond)throw Error(msg)};
      const info={shots:0,refs:0,svg:0,thumbs:0,words:0,lines:0,seek:0};
      const decoded=img=>img.decode().then(()=>ok(img.naturalWidth>0,img.src));
      for(const x of story.shots) {
        q('[data-id="'+x.id+'"]').click();
        ok(q('#code').textContent===x.id && q('#shotName').textContent===x.name,x.id+' header');
        for(const key of ['lens','why','sound','prompt'])ok(q('#'+key).textContent===x[key],x.id+' '+key);
        ok(q('#refnote').textContent.endsWith(x.refnote),x.id+' note');
        ok(q('#tierLabel').textContent.startsWith(x.tier),x.id+' tier');
        ok([...document.querySelectorAll('#beats span')].every((b,i)=>b.textContent===x.beats[i]),x.id+' beats');
        const lines=[...document.querySelectorAll('.speech')];
        ok(lines.length===x.lines.length && lines.every((a,i)=>a.textContent.includes(x.lines[i].text)&&a.textContent.startsWith(x.lines[i].role)),x.id+' dialog');
        info.lines+=lines.length;
        q('.headRight .copy').click();
        ok(window.testValue===x.prompt,x.id+' copy');info.words+=x.prompt.length;
        const thumbs=[...document.querySelectorAll('.thumb')];
        ok(thumbs.length===x.refs.length+1,x.id+' count');
        for(let i=0;i<thumbs.length;i++) {
          const r=x.refs[i], main=r?'参考图/'+r+'.png':'构图/'+x.id+'.svg';
          const preview=r?'预览/'+r+'.jpg':'构图/'+x.id+'.jpg';
          const img=thumbs[i].querySelector('img');
          await decoded(img);ok(img.getAttribute('src')===preview,x.id+' thumbnail');info.thumbs++;
          thumbs[i].click();await decoded(q('#mainImg'));
          ok(q('#mainImg').getAttribute('src')===main && q('#save').getAttribute('href')===main,x.id+' original');
          if(r)info.refs++;else info.svg++;
        }
        ok(q('#clipView').getAttribute('href')==='单镜/'+x.id+'.mp4'&&q('#clipGet').getAttribute('href')==='单镜/'+x.id+'.mp4'&&q('#clipGet').target==='_blank',x.id+' 独立视频');
        q('#photoTab').click(); info.shots++;
        const v=q('#movie');
        const seeked=new Promise((resolve,reject)=>{
          const done=()=>{v.pause();clearTimeout(timer);resolve()};
          const timer=setTimeout(()=>reject(Error('video timeout '+x.id)),10000);
          v.addEventListener('playing',done,{once:true});
        });
        q('.fromHere').click();await seeked;
        ok(Math.abs(v.currentTime-x.start)<.8 && q('#locate').textContent.includes(x.id),x.id+' seek '+v.currentTime);
        info.seek++;
        const box=q('#cinema');
        const closed=new Promise(r=>box.addEventListener('close',r,{once:true}));
        q('#cinema .close').click();await closed;
      }
      return info;
    }""")
    eq(counts['seek'],len(s['shots']))
    eq(counts['refs'],sum(len(x['refs']) for x in s['shots']))
    eq(counts['lines'],sum(len(x['lines']) for x in s['shots']))
    log('逐镜内容和媒体实测',counts)
    c.close()


def mobile(b,s):
    c=context(b,390,844,True)
    p=c.new_page()
    p.goto(uri)
    eq(p.evaluate('innerWidth'),390)
    screenshot(p,'初页390')
    p.locator('#choose').tap()
    p.locator('#q').fill('0205')
    p.locator('.row').first.tap()
    eq(html(p,'code'),'0205')
    p.locator('#drawer').wait_for(state='hidden')
    p.locator('[data-pin=block]').tap()
    eq(html(p,'code'),'1903')
    p.locator('.dock .next').tap()
    eq(html(p,'code'),'1904')
    p.locator('.dock .prev').tap()
    p.locator('.dock .copy').tap()
    eq(p.evaluate('window.testValue'),next(x['prompt'] for x in s['shots'] if x['id']=='1903'))
    p.locator('#strip .thumb').nth(1).tap()
    p.locator('#mainImg').tap()
    eq(p.locator('#large').get_attribute('src'),'参考图/BLOCK.png')
    screenshot(p,'手机大图')
    p.locator('#afterImage').tap()
    eq(p.locator('#large').get_attribute('src'),'构图/1903.svg')
    close(p,'#gallery')
    p.locator('#compare').tap()
    p.locator('[data-pair="2"]').tap()
    screenshot(p,'手机矢量')
    p.locator('[data-pair="1"]').tap()
    screenshot(p,'对照390')
    p.locator('#duet section').first.locator('.rowCmd button').first.tap()
    eq(html(p,'code'),'0205')
    p.locator('#photoTab').tap()
    screenshot(p,'门一390')
    p.locator('#choose').tap()
    screenshot(p,'选镜390')
    p.locator('#chapter').select_option('17')
    p.locator('[data-tier=A]').tap()
    eq(p.locator('.row').count(),6)
    p.locator('[data-id="1706"]').tap()
    p.locator('.fromHere').tap()
    waitvideo(p,750)
    screenshot(p,'手机试播')
    close(p,'#cinema')
    p.locator('#choose').tap()
    p.set_viewport_size({'width':1024,'height':768})
    p.wait_for_function("()=>!document.getElementById('drawer').open&&document.getElementById('rail').parentElement.id==='desk'")
    eq(html(p,'code'),'1706')
    eq(p.locator('.row').count(),6)
    p.locator('#reset').click()
    log('触屏选镜、复制、看图、门戏、从镜播放、旋转保留筛选','通过')
    c.close()

def viewports(b):
    ctx=context(b)
    p=ctx.new_page()
    p.goto(uri)
    sizes=[(320,568),(360,720),(375,812),(390,844),(412,915),(430,932),(540,760),(620,820),
           (650,880),(651,850),(740,360),(768,1024),(820,1180),(840,1050),(841,720),
           (844,390),(900,700),(1024,768),(1040,800),(1041,800),(1131,768),(1180,820),(1280,800),
           (1366,768),(1440,900),(1600,960),(1920,1080),(2560,1440)]
    for w,h in sizes:
        p.set_viewport_size({"width":w,"height":h})
        p.evaluate("()=>window.scrollTo(0,0)")
        p.locator('[data-pin="block"]').click()
        violations=p.evaluate("""()=>{
          const q=s=>document.querySelector(s),rect=s=>q(s).getBoundingClientRect(),bad=[];
          if(document.documentElement.scrollWidth>innerWidth+1)bad.push('page width');
          const over=(a,b)=>a.left<b.right&&b.left<a.right&&a.top<b.bottom&&b.top<a.bottom;
          for(const s of ['.shotHead','.bar','.coverActions','.tiers','#strip','.dock','.headRight','.meta']){
            const e=q(s);
            if(e.clientWidth>0&&e.scrollWidth>e.clientWidth+2)bad.push(s+' width '+e.scrollWidth+'/'+e.clientWidth);
          }
          for(const name of ['.meta h2','.duration','.code','.capLine button']){
            if(over(rect(name),rect('.fromHere')))bad.push(name+' play');
          }
          const c=rect('.coverActions');
          if(c.left<0||c.right>innerWidth+1)bad.push('actions outside');
          return bad;
        }""")
        assert not violations,(w,h,violations)
        if w in (320,768,844,1041,1366):
            p.locator('.fromHere').click()
            waitvideo(p,830)
            eq(p.locator('#cinema').evaluate("e=>e.scrollWidth<=e.clientWidth+1"),True)
            close(p,'#cinema')
            p.locator('#compare').click()
            eq(p.locator('#compareBox').evaluate("e=>e.scrollWidth<=e.clientWidth+1"),True)
            close(p,'#compareBox')
            p.locator('#mainImg').click()
            eq(p.locator('#gallery').evaluate("e=>e.scrollWidth<=e.clientWidth+1"),True)
            close(p,'#gallery')
        if w in (320,390,844,1041,1366):
            p.locator('#q').evaluate("e=>{e.value='';e.dispatchEvent(new Event('input'))}")
            p.evaluate("()=>document.querySelector('[data-id=\"1914\"]').click()")
            screenshot(p,'长镜名'+str(w))
        if w in (320,390,768,1024,1280,1366,1440,1920):
            p.goto(uri)
            p.evaluate('window.scrollTo(0,0)')
            screenshot(p,'初页'+str(w))
    log('布局检查',sizes)
    ctx.close()


def run():
 s=json.loads((WD/'数据.json').read_text(encoding='utf8'))
 with sync_playwright() as pw:
  br=open_browser(pw)
  try:
   for name in (sys.argv[1:] or ['desktop','mobile','viewports','allshots']):
    if name=='viewports':viewports(br)
    else:globals()[name](br,s)
    assert not errors and not network and not missing,(errors[:3],network[:2],missing[:2])
    (WORK/(name+'.json')).write_text(json.dumps(report,ensure_ascii=False,indent=2),encoding='utf8')
  finally:
   print('uncaught',errors[:2],'network',network[:2],'missing',missing[:2],flush=True)
   br.close()
if __name__=='__main__':run()
