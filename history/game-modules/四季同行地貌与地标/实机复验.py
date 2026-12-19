"""Exercise the local B candidate; retain browser-rendered frames without post-editing."""
from 本机取证 import *
import time
def canvas(page,part):
    capture(LOG/(part+'.png'),page.evaluate('walk.snapshot()'))
def inspect(p,url):
    p.goto(url+'walk.html',wait_until='domcontentloaded')
    p.locator('html[data-ready]').wait_for(state='attached',timeout=45000)
    assert p.evaluate('walk.stats.heroes===4&&walk.stats.scenery===5')
    # Test the regular controls before switching to fixed time.
    p.locator('[data-to="2"]').click()
    p.locator('#pause').click()
    p.locator('#mono').click()
    assert p.evaluate('walk.state.mono&&walk.state.paused')
    p.locator('#mono').click()
    p.locator('#pause').click()
    p.locator('#speed').click()
    assert p.evaluate('walk.state.speed===.25')
    p.locator('#speed').click()
    p.locator('#tour').click()
    p.evaluate("async()=>{walk.freeze();window.audit=await import('/survey.js')}")
    items={}
    for key,method in [('S15/横移像素','seams()'),('S15/预警边缘','danger()'),('S17/双向绕行','arcs()'),('S17/原速往返','route(false)'),('S17/简化往返','route(true)')]:
        v=p.evaluate('audit.'+method)
        save(LOG/(key+'.json'),v);items[key]=v
        print(key,len(v),flush=True)
    assert all(v['transparent']==v['shiftMax']==v['maxError']==0 for v in items['S15/横移像素'])
    assert all(v['changed']>=342 for v in items['S15/预警边缘'])
    assert len(items['S17/双向绕行'])==24 and all(v['clear']>0 and v['correction']<1e-6 for v in items['S17/双向绕行'])
    assert all(items[key]['back'] and items[key]['arrived'] and items[key]['minClearance']>=-1e-6 and items[key]['minSeparation']>=44 for key in ['S17/原速往返','S17/简化往返'])
    p.evaluate('walk.state.low=false;walk.state.t=.66;walk.point(2);walk.jump(2810,1290,1.36)')
    p.screenshot(path=str(LOG/'S17/试走入口.png'))
    canvas(p,'S17/萤桥实景')
    p.evaluate('walk.point(0);walk.jump(2410,1470,1)')
    canvas(p,'S17/营地实景')
    for name,mode in [('S16/四区彩色','sites'),('S16/四区去色','sites'),('S16/四境地貌','land'),('S16/地貌去色','land'),('S16/交界同屏','mix'),('S17/十二处净空','feet'),('S17/十二处旁移','side'),('S17/十二处判定','trace')]:
        capture(LOG/(name+'.png'),p.evaluate('m=>audit.sheet(...m)',[mode,'去色' in name]))
        print(name,flush=True)
    for name,mode in [('S15/横移六帧','horizontal'),('S16/纵移六帧','vertical')]:
        capture(LOG/(name+'.png'),p.evaluate('m=>audit.strip(m)',mode))
    for i in range(6):
        p.evaluate('(i)=>{walk.probe(i);walk.jump(walk.players[0].x,walk.players[0].y-25,1.7)}',i)
        canvas(p,'S17/原六点/S-C0'+str(i+1))
    for w,h in [(1024,600),(1280,720),(1600,900)]:
        p.set_viewport_size({'width':w,'height':h})
        p.evaluate('window.dispatchEvent(new Event("resize"))')
        for low in (False,True):
            p.evaluate('(low)=>{walk.point(2);walk.state.low=low;walk.jump(2830,1310,1.18)}',low)
            assert p.evaluate('walk.canvas.width')==w
            canvas(p,f'S17/三尺寸/{w}-'+('低特效' if low else '普通'))
    return items
def video(p):
    p.set_viewport_size({'width':1280,'height':720})
    p.evaluate('window.dispatchEvent(new Event("resize"))')
    # 3x 1/60 s ticks per frame gives real-time 20 fps. Slow take visits identical ticks.
    for name,start,total,rate in [('出营至望台往返',0,174,20),('萤火岩慢放',165,81,15)]:
        dst=LOG/'S17'/(name+'.mp4')
        tmp=dst.with_suffix('.part.mp4')
        f=subprocess.Popen(['ffmpeg','-hide_banner','-loglevel','error','-y','-f','image2pipe','-vcodec','mjpeg','-framerate',str(rate),'-i','-','-an','-c:v','libx264','-threads','2','-preset','veryfast','-crf','17','-pix_fmt','yuv420p','-movflags','+faststart',str(tmp)],stdin=subprocess.PIPE)
        try:
            p.evaluate('(n)=>{audit.frameSeries(true,0,1);for(let i=0;i<n;i++)walk.update(1/60)}',start)
            for i in range(0,total,6):
                batch=p.evaluate('q=>audit.frameSeries(false,...q)',[min(6,total-i),1 if start else 3])
                for frame in batch:f.stdin.write(base64.b64decode(frame.split(',',1)[1]))
        finally:
            f.stdin.close();status=f.wait(timeout=45)
        assert status==0
        tmp.replace(dst)
        count=subprocess.check_output(['ffprobe','-v','error','-select_streams','v:0','-show_entries','stream=nb_frames,width,height','-of','json',str(dst)],encoding='utf8')
        streams=json.loads(count)['streams'][0]
        assert int(streams['nb_frames'])==total and streams['width']==1280 and streams['height']==720
        print(name,streams,flush=True)
if __name__=='__main__':
    with local() as (url,p,errors):
        inspect(p,url)
        if '--video' in sys.argv:video(p)
        print('PASS',errors,flush=True)


