"""把实拍的两张原图按取帧时刻配对，生成完全离线的静态证据页。"""
from 汇总 import *
from html import escape
def make(batch,dual,clock):
    root=batch_paths(batch)[2]
    for name in [dual,clock]:require(re.fullmatch(r'[\w-]{1,40}',name),'轮次无效')
    body=['''<!doctype html><html lang="zh-CN"><meta charset="utf-8">
    <meta name="viewport" content="width=device-width,initial-scale=1"><title>四季同行 · 双端复核</title>
    <style>
    *{box-sizing:border-box}body{background:#122323;color:#ebecdd;font:16px/1.6 "Microsoft YaHei",sans-serif;margin:auto;max-width:2650px;padding:2vw 3vw}
    header{border-bottom:1px solid #547773;padding-bottom:16px}h1,h2{font-family:"SimSun",serif;margin-bottom:8px}
    h2{color:#f1cc8f}h3{font-weight:500;margin:.75em 0 .3em}nav{display:flex;gap:1.6em;flex-wrap:wrap}
    a{color:#f6d593;text-underline-offset:4px}p,figcaption{color:#bfd4d1}p{max-width:84ch}
    section{display:grid;grid-template-columns:1fr 1fr;gap:1.2vw;margin-bottom:2.1em}
    figure{margin:0;min-width:0}img{width:100%;height:auto;display:block;border:1px solid #607773;border-radius:5px}
    figcaption{margin:6px 0;font-size:.95rem}a:focus-visible{outline:3px solid #d7fdd0}
    @media(max-width:900px){section{grid-template-columns:1fr}body{padding:1rem}nav{gap:.85em}h1{font-size:1.6rem}}
    </style><header id="top"><h1>四季同行 · 双端复核</h1>
    <nav><a href="#time">计时取整</a><a href="#dev">开发版回房</a><a href="#demo">演示版到期</a><a href="#pick">四职业</a><a href="并排复看.html">混战回放</a></nav>
    <p>点击图片查看 1280×720 原帧。两次断线测试延后了浏览器的重连回调，保留服务实钟。每一对按采集时间戳就近选择，时间差不代表网络延时。界面状态在采集前读取。</p></header>
    <h2 id="time">计时取整</h2><p>同一队友在暂停和结算两个时刻的画面，暂停后战斗时钟没有继续走。另附房主视角。</p>''']
    rows=[]
    checks={}
    def picture(path,desc):
        require(path.is_file() and path.resolve().is_relative_to(root.resolve()),'图像不存在')
        src=escape(path.relative_to(root).as_posix())
        desc=escape(desc)
        return f'<figure><a href="{src}" target="_blank" rel="noopener"><img width="1280" height="720" src="{src}" alt="{desc}"></a><figcaption>{desc}</figcaption></figure>'
    for k in ['new-dev','new-demo']:
        base=root/clock/k
        data=load(base/'时刻.json')
        require(data['counts']==[1,1] and not any(data['errors']) and all(digest(base/f)==h for f,h in data['shots'].items()),'计时证据不可用')
        checks[k]=dict(clockMatch=data['clockMatch'],selection=data['selection'],raw=data['seconds'][0])
        body.append(f'<h3>{LABEL[k]} · 暂停 {data["frozen"]:.3f} 秒 · <a href="{clock}/{k}/A-房主暂停.jpg">房主暂停</a> / <a href="{clock}/{k}/C-房主结算.jpg">房主结算</a></h3><section>')
        body.extend([picture(base/'B-队友战斗栏.jpg','战斗栏 '+data['hud']),picture(base/'D-队友结算.jpg','结算卡 '+data['result'][1]),'</section>'])
    for k in ['new-dev','new-demo']:
        base=root/dual/k
        data=load(base/'取证.json')
        require(data['passAll'] and data['resultCounts']==[1,1] and not any(data['errors']),'双端补测未过')
        require(data['serverSHA']==digest(location(batch,k)[0]/'server.js') and data['clientSHA']==digest(location(batch,k)[0]/'public/app.js'),'补测代码变化')
        checks[k].update(pairs=len(data['pairs']),maxDiffMs=max(row['differenceMs'] for row in data['pairs']),realMs=data.get('realMs'))
        what='放行重连，按原席继续' if k=='new-dev' else '在线方于 %.3f 秒看到结算，随后放行重连'%(data['realMs']/1000)
        body.append(f'<h2 id="{k[4:]}">{LABEL[k]} · {data["offline"]}断线</h2><p>{what}。房主为白衣风伴，队友为红衣刀客。<a href="#top">返回目录</a></p>')
        for row in data['pairs']:
            body.append(f'<h3>{escape(row["phase"])} · 相差 {row["differenceMs"]:.3f} 毫秒</h3><section>')
            for side in ['房主','队友']:
                obj=row[side];s=obj['state'];path=base/obj['filename']
                require(digest(path)==obj['sha256'],'截图签名变化')
                text=side+' · '+('在线' if s['online'] else '断线')+' · '+('已结算' if s['result'] else s['message'] or s['banner'] or '战斗')
                if s['quitDisabled'] is not None:text+=' · 结束按钮'+('禁用' if s['quitDisabled'] else '可用')
                body.append(picture(path,text))
                rows.append([LABEL[k],row['phase'],side,row['differenceMs'],s['online'],s['quitDisabled'],s['result'],s['time'],s['message'] or s['banner'],obj['sha256'],str(path)])
            body.append('</section>')
        body.append('<h3>风伴召唤前后</h3><section>')
        body.extend([picture(base/'提示-无风灵.jpg','按 E，未召唤'),picture(base/'提示-有风灵.jpg','按 R，已有风灵'),'</section>'])
    body.append('<h2 id="pick">四职业 · 选人页下缘</h2>')
    for role in ROLES:
        name=ROLES[role][0]
        body.append('<h3>'+name+'</h3><section>')
        for k in ['new-dev','new-demo']:
            body.append(picture(root/clock/k/('选人-'+name+'.jpg'),LABEL[k]+' · '+name))
        body.append('</section>')
    body.append('<a href="#top">回到目录</a></html>')
    target=root/'双端对照.html'
    target.write_text('\n'.join(body),encoding='utf8')
    csvwrite(root/'同刻截图.csv',['构建','节点','端','同对相差ms','在线','结束禁用','结算','战斗栏','提示','SHA256','原图'],rows)
    with browser_session() as browser,closing(browser.new_context(service_workers='block')) as ctx:
        ctx.route('**/*',lambda r:r.continue_() if r.request.url.startswith(root.as_uri()+'/') else r.abort())
        p=ctx.new_page()
        p.goto(target.as_uri())
        require(p.evaluate('()=>Array.from(document.images).every(i=>i.complete && i.naturalWidth===1280 && i.naturalHeight===720)'),'图片加载异常')
        for w in [360,1280,1920]:
            p.set_viewport_size({'width':w,'height':800})
            require(p.evaluate('()=>document.documentElement.scrollWidth<=innerWidth'),'横向溢出')
        images=p.locator('img').count()
        require(images==len(rows)+16,'证据数量异常')
    checks.update(pairedImages=len(rows),images=images,dual=dual,clock=clock,widths=[360,1280,1920])
    write_json(root/'联审核验.json',checks)
    print(json.dumps(checks,ensure_ascii=False))
if __name__=='__main__':
    parser=argparse.ArgumentParser()
    parser.add_argument('--batch',default='1218-独验')
    parser.add_argument('--dual',default='双端并看')
    parser.add_argument('--clock',default='时钟复验')
    args=parser.parse_args()
    make(args.batch,args.dual,args.clock)
