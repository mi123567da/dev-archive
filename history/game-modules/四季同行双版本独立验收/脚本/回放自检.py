"""仅用本地文件验证回放页、时间轴、模式、速率和窄屏布局。"""
from 基座 import *
import argparse
def review(name):
    root=batch_paths(name)[2]
    result={'checked':now(),'layout':[],'modes':{},'urls':0,'errors':[]}
    with browser_session() as browser:
        result['browser']=browser.version
        with closing(browser.new_context(service_workers='block',locale='zh-CN')) as ctx:
            def gate(route):
                if route.request.url.startswith(root.as_uri()+'/'):
                    result['urls']+=1
                    route.continue_()
                else:
                    result['errors'].append('非本地文件')
                    route.abort()
            ctx.route('**/*',gate)
            p=ctx.new_page()
            p.set_default_timeout(6500)
            p.on('pageerror',lambda _:result['errors'].append('脚本异常'))
            p.on('requestfailed',lambda q: result['errors'].append(q.failure) if q.failure!='net::ERR_ABORTED' else None)
            p.goto((root/'并排复看.html').as_uri())
            p.wait_for_function('()=>active.length===2')
            def ready():
                p.evaluate("async()=>Promise.all([...document.images].map(i=>i.decode()))")
                require(p.evaluate("()=>[...document.images].every(i=>i.naturalWidth===1280&&i.naturalHeight===720)"),'图像尺寸不符')
            for w,h in [(360,760),(768,960),(1366,768),(1920,1080)]:
                p.set_viewport_size({'width':w,'height':h})
                ready()
                wide=p.evaluate('()=>document.documentElement.scrollWidth')
                stacked=p.evaluate("()=>el('candidate').y>el('old').y+50")
                require(wide<=w and stacked==(w<=900),'网页溢出或排列异常')
                result['layout'].append(dict(width=w,scrollWidth=wide,stacked=stacked))
            for mode in ['demo','dev']:
                p.select_option('#mode',mode)
                ready()
                p.click('#forward')
                ready()
                require(p.evaluate('()=>find(active[1])===1'),'前进失败')
                p.click('#back')
                require(p.evaluate('()=>find(active[1])===0'),'后退失败')
                p.locator('#track').fill('1123')
                ready()
                require(p.evaluate('()=>!running&&t===1123'),'拖动失败')
                for speed in ['.25','.5','1']:
                    p.click('#rewind')
                    p.select_option('#speed',speed)
                    p.click('#play')
                    p.wait_for_function('()=>t>60')
                    p.click('#play')
                    before=p.evaluate('()=>t')
                    p.wait_for_timeout(100)
                    require(p.evaluate('()=>!running&&t')==before,'暂停失效')
                p.click('#play')
                p.wait_for_function("()=>!running&&t===+el('track').max")
                ready()
                data=p.evaluate("()=>active.map((clip,i)=>({path:clip.base,final:find(clip),count:clip.times.length,link:el(i?'newlink':'oldlink').getAttribute('href')===el(i?'candidate':'old').getAttribute('src')}))")
                require(all(d['final']==d['count']-1 and d['link'] and '-'+mode+'/' in d['path'] for d in data),'未能定位末帧')
                result['modes'][mode]=data
    require(not result['errors'] and result['urls']>5,'回放页加载失败')
    result.update(ok=True,controls=['切换开发与演示','前进','后退','时间轴','暂停','原速到末帧','半速','四分之一速','原图链接'])
    write_json(root/'回放自检.json',result)
    print(json.dumps(result,ensure_ascii=False))
if __name__=='__main__':
    ap=argparse.ArgumentParser()
    ap.add_argument('--batch',default='1218-独验')
    review(ap.parse_args().batch)
