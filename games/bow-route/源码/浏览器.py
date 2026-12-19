"""真实 file: 页面按键 + 双分辨率回放。复验时仅使用 P12 私有临时浏览器目录。"""
from 看屏 import ROOT,HTML,OUT,TEMP,browser_init
from playwright.sync_api import sync_playwright,expect
from pathlib import Path
import hashlib,json,time,sys,platform,os

def read(name):return json.loads((OUT/name).read_text(encoding='utf8'))
def assert_match(s,exp):
    for key in ['tick','room','f','progress','visits','mask','seen','falls','seeds','x','y']:
        assert s[key]==exp[key] or (key in ['x','y'] and abs(s[key]-exp[key])<1e-6),(key,s,exp)
def press(page, code, n, state):
    axis=(code&3)-1
    keys={-1:{'ArrowLeft'},0:set(),1:{'ArrowRight'}}[axis]
    if code&8:keys.add('ArrowDown')
    for key in state-keys:page.keyboard.up(key)
    for key in keys-state:page.keyboard.down(key)
    for bit,key in [(4,'Space'),(16,'e'),(32,'k'),(64,'q')]:
        if code&bit:page.keyboard.press(key)
    s=page.evaluate('(n)=>P12.keyboard(n)',n)
    return s,keys
def wait_hint(page, label):
    # 灯座交互区宽 96，原速约 246 ms 即可走过，按渲染帧读提示。
    answer=page.evaluate("""label=>new Promise(resolve=>{
      let t=performance.now();
      function check(){
        const text=document.querySelector('#hint').textContent;
        if(text.includes(label))resolve([true,text]);
        else if(performance.now()-t>3600)resolve([false,text]);
        else requestAnimationFrame(check);
      }check()
    })""",label)
    assert answer[0],(label,answer)
def browser_test(browser,w,h,mode):
    ctx=browser.new_context(viewport=dict(width=w,height=h),offline=True,service_workers='block',accept_downloads=False,device_scale_factor=1)
    p=ctx.new_page()
    errors=[];remote=[];results=[]
    p.on('pageerror',lambda err:errors.append(str(err)))
    p.on('request',lambda req:remote.append(req.url) if not req.url.startswith('file:') else None)
    p.set_default_timeout(8000)
    folder=OUT/str(w)
    folder.mkdir(exist_ok=True)
    p.goto(HTML.as_uri())
    expect(p.locator('#room')).to_contain_text('山脚庭院')
    p.keyboard.down('d')
    wait_hint(p,'下穿至')
    p.keyboard.up('d')
    p.keyboard.down('ArrowDown');p.keyboard.press('Space');p.keyboard.up('ArrowDown')
    expect(p.locator('#hint')).not_to_contain_text('下穿至')
    p.keyboard.down('d')
    wait_hint(p,'山脚幽门')
    p.keyboard.up('d');p.keyboard.press('e')
    expect(p.locator('#room')).to_contain_text('山脚幽门')
    p.keyboard.press('m')
    assert p.get_by_role('dialog').is_visible()
    p.screenshot(path=str(folder/'实时行程.png'))
    p.get_by_role('button',name='重新出发').click()
    p.get_by_role('button',name='确认重来').click()
    assert p.locator('#room').text_content()=='山脚庭院'
    p.keyboard.press('F2');p.screenshot(path=str(folder/'实时碰撞.png'));p.keyboard.press('F2')
    box=p.locator('canvas').bounding_box()
    assert abs(box['width']-w)<=1 and abs(box['height']-h*5/6)<=1
    p.goto(HTML.as_uri()+'#replay')
    for title in ['全程','边界']:
        p.reload()
        assert p.evaluate('!!window.P12'),errors
        plan=read(title+'按键.json')
        marks={m['tick']:m for m in plan['marks']}
        s=p.evaluate('P12.sample()')
        state=set();done=[];stats=[];steps=0;tick=0;frames=[]
        def take():
            if s['tick'] in marks:
                m=marks[s['tick']]
                assert_match(s,m)
                done.append(m['title'])
                info=p.evaluate("""() => [...document.querySelectorAll('header,footer,#hint,#keys')].map(el=>[el.id||el.tagName,el.scrollWidth-el.clientWidth,el.getBoundingClientRect().bottom])""")
                assert all(diff<=1 and end<=h+1 for _,diff,end in info),(info,m)
                if title=='全程' or m['title'] in ['断崖复位','炉庭上下层','山脚回程']:
                    path=folder/(m['title']+'.png')
                    p.screenshot(path=str(path))
                    stats.append([m['title'],s['tick'],hashlib.sha256(path.read_bytes()).hexdigest()])
        take()
        for code,count in plan['tape']:
            while count:
                nxt=min([i for i in marks if i>tick]+[plan['finish']['tick']])
                n=min(count,nxt-tick)
                assert n>0
                if mode=='按键':
                    s,state=press(p,code,n,state);steps+=1
                else:
                    k=dict(axis=(code&3)-1,jump=bool(code&4),down=bool(code&8),use=bool(code&16),axe=bool(code&32),recover=bool(code&64),float=bool(code&128))
                    frames.extend([k]*n)
                    if tick+n==nxt:
                        s=p.evaluate('f=>P12.replay(f)',frames)
                        frames=[];steps+=1
                tick+=n;count-=n
                if tick==nxt:take()
        for key in state:p.keyboard.up(key)
        assert len(done)==len(marks)
        assert_match(s,plan['finish'])
        results.append(dict(name=title,checks=len(done),calls=steps,finish=s,screens=stats))
    # 编制渲染开销样本，不推断整机刷新率。
    times=p.evaluate("""() => {const a=[];for(let i=0;i<75;i++){let t=performance.now();P12.paint(); if(i>=10)a.push(performance.now()-t)}a.sort((x,y)=>x-y);return {count:a.length,medianMs:a[32],p95Ms:a[61]}}""")
    assert not remote and not errors,(remote,errors)
    ctx.close()
    return dict(viewport=[w,h],mode=mode,realTimeStartToUnderpassAndRestart=True,canvas=box,errors=errors,network=remote,drawSubmission=times,results=results)
def run():
    sha=hashlib.sha256(HTML.read_bytes()).hexdigest()
    assert read('实跑.json')['sha256']==sha
    with sync_playwright() as p:
        b=browser_init(p)
        try:
            tests=[]
            for args in [(1280,720,'按键'),(1920,1080,'物理输入回放')]:
                result=browser_test(b,*args)
                print(args,[(r['name'],r['checks'],r['finish']['tick']) for r in result['results']],flush=True)
                tests.append(result)
            obj=dict(status='PASS',sha256=sha,version=b.version,tests=tests)
            tmp=OUT/'浏览器.json.part'
            tmp.write_text(json.dumps(obj,ensure_ascii=False,indent=2),encoding='utf8')
            tmp.replace(OUT/'浏览器.json')
        finally:b.close()
if __name__=='__main__':run()

