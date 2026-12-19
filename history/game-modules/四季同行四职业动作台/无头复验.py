# 依赖本机已有的 Python Playwright 与无头 Chromium。只读取 file: 文件。
from 开台检查 import launch,root
from pathlib import Path
import json,base64
out=root/'运行记录'/'1218'
cases=[
 ('S19','shade','secondary',12,'split',12),
 ('S20','bloom','corridor',25,'secondary',12),
 ('S21','gale','utility',12,'primary',18),
 ('S22','blade','chain',35,'switch',21)
]
def main(page):
    results={'checks':{},'screens':{},'offline':True}
    def read():return page.evaluate('lab.current')
    def select(k,m,d=0,f=12):page.evaluate('v=>lab.select(...v)',[k,m,d,f])
    def shot(file):page.screenshot(path=str(file),animations='disabled',full_page=True)
    def capture(file):page.locator('.stage').screenshot(path=str(file),animations='disabled')
    def options(fx=True,pin=False,trace=True):
        for k,val in [('fx',fx),('pin',pin),('trace',trace)]:
            page.locator('#'+k).set_checked(val)
    page.set_default_timeout(6000)
    assert len(page.get_by_role('navigation',name='职业').get_by_role('button').all())==4
    # UI 交互经可访问名称与元素定位。全部测试都在原速运行的页面中执行。
    for job,id,mode,f,second,n in cases:
        p=out/job
        page.locator(f'[data-hero="{id}"]').click()
        page.locator(f'[data-action="{mode}"]').click()
        assert read()['id']==id and read()['mode']==mode
        page.locator('#direction').select_option('5')
        assert read()['d']==5
        page.locator('#prev').click()
        before=read()['f']
        page.locator('#next').click()
        assert read()['f']==before+1
        page.get_by_role('slider').press('Home')
        assert read()['f']==0
        page.locator('#impact').click()
        assert read()['f']==12
        page.locator('#events button').first.click()
        assert read()['f']==12
        for speed in ['1','.25']:
            page.locator('#speed').select_option(speed)
            start=read()['f']
            page.locator('#go').click()
            page.wait_for_function('n=>lab.current.f>n',arg=start)
            page.locator('#go').click()
            paused=read()
            assert not paused['playing']
            page.evaluate('()=>new Promise(done=>requestAnimationFrame(()=>requestAnimationFrame(done)))')
            assert paused==read()
        page.locator('#speed').select_option('1')
        options()
        for w,h in [(1024,600),(1280,720),(1600,900)]:
            page.set_viewport_size({'width':w,'height':h})
            select(id,mode,0,f)
            dims=page.evaluate("""() => ({width:document.documentElement.scrollWidth,height:document.documentElement.scrollHeight,
                stage:document.querySelector('.stage').getBoundingClientRect().height,
                overflow:[...document.querySelectorAll('nav,aside,button,.row,.center,.work,footer')].filter(e=>e.scrollWidth>e.clientWidth+1).map(e=>e.id||e.className)})""")
            print(job,w,dims,flush=True)
            assert dims['width']<=w and not dims['overflow'] and dims['stage']>=290
            assert page.locator('#impact').bounding_box()['y']<h
            results['screens'][job+'-'+str(w)]=dims
            shot(p/f'回放-{w}.png')
        page.set_viewport_size({'width':1280,'height':720})
        select(id,mode,0,f)
        capture(p/'开特效.png')
        options(False,False,True)
        capture(p/'关特效.png')
        options(False,False,False)
        select(id,second,0,n)
        capture(p/'无标记.png')
        options(True,True,True)
        select(id,second,0,n)
        shot(p/'锚点.png')
        select(id,'rescue',0,12)
        contact=page.evaluate("()=>REPLAY.heroes[lab.current.id].clips.rescue.takes[0].hits")
        page.evaluate('f=>lab.seek(f)',contact[0][0])
        assert '命中' in page.locator('#contact').text_content()
        capture(p/'接触.png')
        page.evaluate('f=>lab.seek(f)',contact[-1][0]+22)
        assert '起身' in page.locator('#contact').text_content()
        capture(p/'救起.png')
        options()
        if id=='bloom':
            options(True,False,False)
            # 本地 file: 图像使 canvas 禁止回读像素。仅在离屏比较前，把开台加载的同一批
            # 原件字节经 data: 放回内存，并重置画布。无参数放宽浏览器的安全设置。
            assets=root/'对照源'/'public'/'assets'/'animations'
            original=json.loads((assets/'manifest.json').read_text(encoding='utf-8'))
            encoded={frame['src']:base64.b64encode((assets/frame['src']).read_bytes()).decode('ascii')
                     for clip in original['animations'].values() for frame in clip['frames']}
            page.evaluate("""async data=>{
                await Promise.all(Object.entries(data).map(async ([k,bytes])=>{
                  const im=StageDraw.asset(k);im.src='data:image/png;base64,'+bytes;await im.decode();
                }));
                const screen=document.getElementById('screen');screen.width=screen.width;
            }""",encoded)
            results['corridor']=page.evaluate("""()=>{
              const points=[],src=document.getElementById('screen'),ctx=src.getContext('2d');
              const mask=document.createElement('canvas');mask.width=src.width;mask.height=src.height;
              const pen=mask.getContext('2d',{willReadFrequently:true});
              const fx=document.getElementById('fx');
              for(let d=0;d<8;d++){
               const t=REPLAY.heroes.bloom.clips.corridor.takes[d],f=25;
               const pose=StageMotion.pose('bloom','corridor',t,f,StageMotion.gait('bloom','corridor',t.frames));
               lab.select('bloom','corridor',d,f);
               const {x,y,s}=lab.current.cam;
               pen.resetTransform();pen.clearRect(0,0,mask.width,mask.height);
               pen.setTransform(2*s,0,0,2*s,760+2*s*(pose.root[0]-x),420+2*s*(pose.root[1]-y));
               StageDraw.body(pen,pose);
               const m=pen.getImageData(0,0,src.width,src.height).data;
               fx.checked=true;lab.render();const a=ctx.getImageData(0,0,src.width,src.height).data;
               fx.checked=false;lab.render();const b=ctx.getImageData(0,0,src.width,src.height).data;
               let opaque=0,changed=0,delta=0;
               for(let q=3;q<m.length;q+=4){
                const different=Math.max(Math.abs(a[q-1]-b[q-1]),Math.abs(a[q-2]-b[q-2]),Math.abs(a[q-3]-b[q-3]))>3;
                if(m[q]===255){opaque++;if(different)changed++;}else if(different)delta++;
               }
               if(opaque<1000||delta<100||changed/opaque>.005)throw Error('合招遮挡 '+d+' '+[opaque,changed,delta]);
               points.push({d,opaque,changed,delta});
              }
              fx.checked=true;lab.render();return points;
            }""")
            options()
        result=page.evaluate("""([id,mode])=>{
          const h=REPLAY.heroes[id], {pose,gait}=StageMotion,{body}=StageDraw;
          const cv=document.createElement('canvas');cv.width=cv.height=192;
          const pen=cv.getContext('2d',{willReadFrequently:true});
          let attempts=0,frames=0,low=Infinity,high=0;
          const clocks=[],vectors={},phases={},bodySamples={};
          for(const [key,item] of Object.entries(h.clips)){
            for(const [d,t] of item.takes.entries()){
              const track=gait(id,key,t.frames);
              const at=t.uses[0]?.[0]??(key==='down'?36:16);
              lab.select(id,key,d,at);
              if(lab.current.mode!==key||lab.current.d!==d)throw Error('动作定位');
              const start=performance.now();
              for(let j=0;j<6;j++)lab.seek((at+j)%t.frames.length);
              clocks.push((performance.now()-start)/6);
              const sample=new Set([0,at-4,at,at+7,t.frames.length-1,...t.hits.map(a=>a[0])]);
              for(const f of sample){
                const a=pose(id,key,t,f,track);
                pen.setTransform(1,0,0,1,96,130);pen.clearRect(-96,-130,192,192);body(pen,a);
                const bytes=pen.getImageData(0,0,192,192).data;
                let pixels=0,hash=2166136261;
                for(let q=3;q<bytes.length;q+=4)if(bytes[q]>32){
                  const ix=(q-3)/4,x=ix%192,y=Math.floor(ix/192);
                  if(x===0||x===191||y===0||y===191)throw Error('裁切 '+id+' '+key+' '+d+' '+f);
                  pixels++;hash=Math.imul(hash^ix,16777619);
                }
                if(pixels<200)throw Error('空帧 '+key);
                if(f===at&&['primary','secondary','utility'].includes(key))(vectors[key]??=[]).push(hash);
                if(d===0&&['primary','secondary','utility'].includes(key)&&[at-4,at+7].includes(f))(phases[key]??=[]).push(hash);
                frames++;low=Math.min(low,pixels);high=Math.max(high,pixels);
              }
              attempts++;
            }
          }
          for(const v of Object.values(vectors))if(new Set(v).size!==8)throw Error('八向轮廓重复');
          if(new Set(Object.values(phases).flat()).size!==6)throw Error('三招起收轮廓重复');
          // 样板只输出代表动作的 6 张透明骨骼检查帧。
          const t=h.clips[mode].takes[0],g=gait(id,mode,t.frames);
          const indices=id==='blade'?[5,12,18,35,58,66]:id==='bloom'?[2,8,12,19,25,44]:[2,8,12,19,29,44];
          for(const f of indices){
            pen.setTransform(1,0,0,1,96,130);pen.clearRect(-96,-130,192,192);body(pen,pose(id,mode,t,f,g));
            bodySamples[f]=cv.toDataURL('image/png').split(',')[1];
          }
          clocks.sort((a,b)=>a-b);
          return {attempts,frames,low,high,vectors,phases,bodySamples,p50:clocks[Math.floor(clocks.length*.5)],p95:clocks[Math.floor(clocks.length*.95)]};
        }""",[id,mode])
        folder=p/'透明样板'
        folder.mkdir(exist_ok=True)
        for index,data in result.pop('bodySamples').items():
            (folder/f'{mode}-{int(index):03}.png').write_bytes(base64.b64decode(data))
        print(job,result['attempts'],result['frames'],result['p95'],flush=True)
        results['checks'][job]=result
    assert sum(r['attempts'] for r in results['checks'].values())==408
    sheets=page.evaluate("""()=>{
      const {pose,gait}=StageMotion, {body,tools}=StageDraw;
      const canvas=document.createElement('canvas');
      canvas.width=1440;canvas.height=792;
      const ctx=canvas.getContext('2d'),{txt}=tools(ctx);
      const all={};
      for(const key of ['primary','secondary','utility','rescue']){
       ctx.fillStyle='#142523';ctx.fillRect(0,0,1440,792);
       const items=Object.entries(REPLAY.heroes);
       for(const [i,[id,h]] of items.entries()){
         const clip=h.clips[key];
         txt(h.job+'   '+h.name+'  /  '+clip.name+'     ·     '+(key==='rescue'?'首次出手':'生效帧')+'     ·     无特效',18,24+i*198,'#f6ca83',15);
         for(const [d,t] of clip.takes.entries()){
           const g=gait(id,key,t.frames),p=pose(id,key,t,12,g);
           ctx.save();ctx.translate(d*180+5,32+i*198);
           ctx.fillStyle=(d%2)?'#273c39':'#2d4440';ctx.fillRect(0,0,170,160);
           txt(REPLAY.dirs[d],12,21,'#bad1ca',13);
           ctx.translate(85,132);ctx.scale(1.19,1.19);body(ctx,p);ctx.restore();
         }
       }
       all[key]=canvas.toDataURL('image/png').split(',')[1];
      }
      return all;
    }""")
    for key,data in sheets.items():
        (out/f'八向-{key}.png').write_bytes(base64.b64decode(data))
    results['browser']=page.evaluate('navigator.userAgent')
    (out/'浏览器复验.json').write_text(json.dumps(results,ensure_ascii=False,indent=2),encoding='utf-8')
if __name__=='__main__':
    launch(main)
    print('Headless review PASS')

