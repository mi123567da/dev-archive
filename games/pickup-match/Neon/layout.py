from pathlib import Path
import sys,json
from playwright.sync_api import sync_playwright
root=Path(__file__).resolve().parent
before=root.parent/'取件码消消乐-优化版.html'
target=root.parent/'取件码消消乐-Neon版.html'
if '--baseline' in sys.argv:target=before
out=root/'playwright'
issues=[];errors=[]
def report(descr,ok,detail=''):
    if not ok:
        issues.append((descr,detail))
        print('! ',descr,detail)
with sync_playwright() as p:
    browser=p.chromium.launch(channel='chrome')
    pg=browser.new_page(viewport={'width':1440,'height':960},offline=True,reduced_motion='reduce',color_scheme='light')
    pg.set_default_timeout(4000)
    pg.on('pageerror',lambda e:errors.append(str(e)))
    pg.on('console',lambda m:errors.append(m.text[:160]) if m.type=='error' else None)
    pg.goto(target.as_uri(),wait_until='load')
    pg.wait_for_selector('.row')
    pg.evaluate('document.fonts.ready')
    def snapshot(name):
        if '--baseline' not in sys.argv:pg.screenshot(path=out/(name+'.png'),animations='disabled')
    measures=[]
    for w,h in [(320,568),(360,780),(375,812),(390,844),(412,915),(480,800),(560,820),(599,768),(600,840),(601,800),(680,820),(768,1024),(780,620),(825,650),(830,760),(831,800),(858,750),(900,850),(960,740),(1024,768),(1180,820),(1280,760),(1366,768),(1440,960),(1700,950),(1920,1080)]:
        pg.set_viewport_size(dict(width=w,height=h))
        defects=pg.evaluate("""()=>{
            const rect=e=>e.getBoundingClientRect();
            const test=(a,b)=>a.left<b.right-1&&b.left<a.right-1&&a.top<b.bottom-1&&b.top<a.bottom-1;
            const selected=Array.from(document.querySelectorAll('header button,.hero,.tools button,.sort,header h1,#demoBar button,.row .code,.grab')).filter(e=>rect(e).width&&rect(e).height);
            let issues=[];
            for (let el of selected){
                let box=rect(el);
                let label=el.id||el.tagName+'.'+el.className;
                if(box.left < -1||box.right>innerWidth+1)issues.push('out of bounds '+label);
                if(el.scrollWidth-el.clientWidth>3 && el.clientWidth>0 && !el.classList.contains('hero') && !el.classList.contains('sort'))issues.push('clipped '+label);
            }
            for (let el of document.querySelectorAll('.row .code')) {
              const space=rect(el);
              const g=rect(el.closest('.row').querySelector('.grab'));
              if(test(space,g))issues.push('code and check overlap');
            }
            const hdr=Array.from(document.querySelectorAll('header h1,header button,.tools button,.tools .sort')).filter(e=>rect(e).width);
            for(let j=0;j<hdr.length;j++)for(let i=0;i<j;i++)if(test(rect(hdr[i]),rect(hdr[j])))issues.push('overlapping controls '+hdr[i].id+' '+hdr[j].id);
            if(document.documentElement.scrollWidth>innerWidth+1)issues.push('horizontal scroll');
            return Array.from(new Set(issues))
        }""")
        report('home '+str(w),not defects,defects)
        if w in (320,390,600,768,831,1024,1366,1440):snapshot('width-'+str(w))
        measures.append((w,pg.evaluate("document.querySelector('.row').getBoundingClientRect().top"),pg.evaluate("document.querySelector('.row').getBoundingClientRect().height")))
    print('Home viewport, grid top, row height:',measures)
    for w,h in [(320,568),(390,844),(736,375),(1440,855)]:
        pg.set_viewport_size(dict(width=w,height=h))
        pg.evaluate('scrollTo(0,0)')
        for selector in ['#openAdd','.edit','#settingsBtn']:
            pg.locator(selector).first.click()
            pg.wait_for_selector('#sheet[open]')
            if selector=='#openAdd':pg.fill('#paste','【中通】请凭 ３-２-０４８１ 取件，地址：北门快递站。\n【京东】取件码 938432')
            bad=pg.evaluate("""()=>{
                let els=Array.from(document.querySelectorAll('#sheet,#sheetBody,#sheet .media,#sheet .erow,#sheetFoot,#sheet button')).filter(e=>e.clientWidth>0);
                return els.filter(e=>e.scrollWidth>e.clientWidth+2).map(e=>e.id||e.className)
            }""")
            report(str(w)+' '+selector,not bad,bad)
            report(str(w)+' '+selector+' dialog bounds',pg.evaluate('''()=>{const r=document.querySelector('dialog').getBoundingClientRect();return r.top>=-1&&r.bottom<=innerHeight+1}'''))
            if w in (390,1440):snapshot(selector[1:]+'-'+str(w))
            pg.keyboard.press('Escape')
            pg.wait_for_selector('#sheet',state='hidden')
    pg.set_viewport_size(dict(width=390,height=844))
    pg.locator('.grab').first.click()
    pg.wait_for_selector('.leaving',state='detached')
    pg.click('#doneTab')
    snapshot('collected')
    pg.click('#settingsBtn');pg.select_option('#theme','dark');pg.keyboard.press('Escape')
    pg.click('#pendingTab')
    pg.select_option('#sort','place')
    snapshot('groupDark')
    report('controls labelled',pg.evaluate('''Array.from(document.querySelectorAll('button')).filter(b=>b.clientWidth).every(b=>b.innerText.trim()||b.hasAttribute('aria-label')||b.title)'''))
    report('no errors',not errors,errors)
    browser.close()
doc={'viewport_count':len(measures),'dialog_widths':4,'issues':issues,'errors':errors}
if '--baseline' not in sys.argv:(root/'layout.json').write_text(json.dumps(doc,ensure_ascii=False),encoding='utf8')
print(doc)
if issues:sys.exit(1)
