"""Offline game-camera benchmark. No changes to the served app on disk."""
import os, sys, json, base64, argparse, platform, time
from pathlib import Path
from contextlib import closing
from urllib.parse import urlsplit
from importlib.metadata import version
ROOT=Path(__file__).resolve().parent
os.chdir(ROOT)
TMP=ROOT/'运行临时'
TMP.mkdir(exist_ok=True)
for k in ('TEMP','TMP','TMPDIR'): os.environ[k]=str(TMP)
for k in ('DEBUG','PWDEBUG'): os.environ.pop(k,None)
sys.path.insert(0,str(ROOT/'副本'/'tests'))
import ui
from PIL import Image

def text(p): return p.read_text(encoding='utf-8-sig')
def inject(js):
    for a,b in [
        ('function frame(now){requestAnimationFrame(frame);',
         'function frame(now,manual=false){if(s07Lock&&!manual)return;if(!manual)requestAnimationFrame(frame);'),
        ('const viewScale=effectiveScale(),halfW=',
         'if(s07Camera){camera.x=s07Camera.x;camera.y=s07Camera.y;}const viewScale=effectiveScale(),halfW='),
        (';drawCachedWorld();drawInkStains(', ';const s07Start=performance.now();drawCachedWorld();s07Ground=performance.now()-s07Start;drawInkStains(')]:
        assert js.count(a)==1, 'client integration changed'
        js=js.replace(a,b)
    return js+'\n'+text(ROOT/'轨迹.mjs').replace('export function ','function ')+'\n'+text(ROOT/'实机探针.js')

def run(browser,url,variant,w,h,z,quality,shot=False,smoke=False,fx=False):
    public=(ROOT/'备份-修改前' if variant=='original' else ROOT)/'副本'/'source'/'app'/'public'
    modules={'/app.js':inject(text(public/'app.js')),'/render-cache.js':text(public/'render-cache.js')}
    origin=urlsplit(url).netloc
    with closing(browser.new_context(viewport={'width':w,'height':h}, device_scale_factor=1,
                  reduced_motion='no-preference',service_workers='block')) as ctx:
        def local(route):
            uri=urlsplit(route.request.url)
            if uri.scheme in ('data','blob'): return route.continue_()
            if uri.netloc!=origin or uri.scheme!='http': return route.abort()
            if uri.path in modules:
                return route.fulfill(status=200,content_type='application/javascript; charset=utf-8',body=modules[uri.path])
            return route.continue_()
        ctx.route('**/*',local)
        p=ctx.new_page()
        p.add_init_script("""localStorage.setItem('seasons-sound','off');
          localStorage.setItem('seasons-music','off');localStorage.setItem('seasons-quality','"""+quality+"""');""")
        run=ui.Run(p,1280,'gale','standard',[])
        p.set_default_timeout(15000)
        suffix=('' if fx else '&nopostfx')+('&terrainCache=center' if variant=='center' else '')
        p.goto(url+suffix,wait_until='load',timeout=30000)
        run.visible('#connection.online')
        p.locator('.mode-card[data-mode="solo"]').click()
        p.locator('[data-preset=standard]').click()
        p.locator('.portrait-wrap[data-character=gale]').click()
        p.locator('#practice-btn').click()
        run.visible('#camp-btn:enabled')
        p.wait_for_function('()=>window.s07Ready?.()&&seasonsPerformance.snapshot().terrain?.tiles>0')
        if smoke:
            # The camp also reports paused=true. Leave it with real input first.
            p.keyboard.down('KeyD')
            try: p.wait_for_function('()=>!s07Paused()')
            finally: p.keyboard.up('KeyD')
            p.keyboard.press('Escape')
            p.wait_for_function('()=>s07Paused()')
            run.visible('#resume-run:enabled').click()
            p.wait_for_function("()=>!s07Paused()&&document.querySelector('#game-menu-modal').classList.contains('hidden')")
        data=p.evaluate('(args)=>s07Run(args)',dict(zoom=z,shot=shot,smoke=smoke))
        assert data['info']['policy']==variant and data['info']['quality']==quality,data['info']
        assert data['info']['viewport']['w']==w and data['info']['viewport']['h']==h
        assert data['afterClear']['builds']==0 or variant=='original'
        assert run.started and run.authorized and not run.errors,dict(run.errors)
        data['info'].update(browser=browser.version,playwright=version('playwright'),system=platform.system(),pauseResume=smoke,
                            pageErrors=0,source=variant)
        return data

def main():
    ap=argparse.ArgumentParser()
    ap.add_argument('--out',default='运行记录/1218-本机/S07')
    ap.add_argument('--smoke',action='store_true')
    ap.add_argument('--shots',action='store_true')
    ap.add_argument('--reverse',action='store_true')
    args=ap.parse_args()
    out=(ROOT/args.out).resolve()
    assert out.is_relative_to(ROOT)
    out.mkdir(parents=True,exist_ok=True)
    cases=[(1024,600,1.0),(1280,720,1.0),(1600,900,.82),(3840,2160,.82)]
    with ui.demo() as url,ui.sync_playwright() as pw,closing(pw.chromium.launch(headless=True,args=[
        '--disable-background-networking','--disable-component-update','--no-proxy-server',
        '--host-resolver-rules=MAP * ~NOTFOUND, EXCLUDE 127.0.0.1','--mute-audio'])) as browser:
        if args.smoke:
            for variant,quality in [('legacy','full'),('center','full'),('center','performance')]:
                d=run(browser,url,variant,1280,720,1,quality,smoke=True,fx=True)
                print('pause/resume',d['info'],d['afterClear'],flush=True)
                (out/('烟测-'+variant+'-'+quality+'.json')).write_text(json.dumps(d,ensure_ascii=False),encoding='utf8')
        elif args.shots:
            for variant in ('original','center'):
                d=run(browser,url,variant,3840,2160,.82,'full',shot=True)
                photo=out/('冬区-'+variant+'.jpg')
                photo.write_bytes(base64.b64decode(d.pop('image')))
                with Image.open(photo) as im: assert im.size==(3840,2160)
                print(photo.name,d['frames'][-1]['centerMiss'],flush=True)
        else:
            for i,(w,h,z) in enumerate(cases):
                for j,quality in enumerate(('full','performance')):
                    for variant in (('original','center') if (i+j+int(args.reverse))%2==0 else ('center','original')):
                        start=time.monotonic()
                        d=run(browser,url,variant,w,h,z,quality)
                        assert len(d['frames'])==168 and not d['info']['postfx']
                        name=f'{w}x{h}-{quality}-{variant}.json'
                        temp=out/(name+'.tmp')
                        temp.write_text(json.dumps(d,ensure_ascii=False,separators=(',',':')),encoding='utf8')
                        temp.replace(out/name)
                        print(name,'seconds',round(time.monotonic()-start,1),'center misses',
                              sum(len(f['centerMiss']) for f in d['frames']),'builds',d['beforeClear']['builds'],flush=True)
if __name__=='__main__': main()
