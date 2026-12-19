from 测路 import *
from PIL import Image,ImageChops,ImageStat
assert final
first="""(()=>{
 const watch=new MutationObserver(()=>{
  if (!document.querySelector('#loader')?.hidden)return;
  const ready=performance.now();watch.disconnect();
  window.initial={ready,pic:document.getElementById('view').toDataURL().split(',')[1]};
 });
 watch.observe(document,{attributes:true,attributeFilter:['hidden'],subtree:true})
})()"""
control="""()=>{
 const btn=id=>document.getElementById(id).click(),key=c=>{for(const type of ['keydown','keyup'])window.dispatchEvent(new KeyboardEvent(type,{code:'Key'+c,bubbles:true}))};
 const tick=(n=1)=>demo.tick(n,1/60,true),place=(x,z)=>demo.place(x,z,0,.12);
 const save=()=>JSON.parse(localStorage.getItem('cloudbell.adventure.travel.v1'));
 const snap=()=>({state:demo.read(),pic:document.getElementById('view').toDataURL().split(',')[1]});
 const flip=(night,mode)=>{
  if(demo.read().night!==night)key('N');
  if(!document.querySelector('#quality').textContent.includes(mode)){
   btn('helpHome');btn('quality');btn('resume')
  }
  if(!document.querySelector('#quality').textContent.includes(mode)) throw Error(mode);
  tick(420);return snap()
 };
 window.lensTest={key,btn,tick,place,save,snap,flip};
 return {state:demo.read(),...window.initial}
}"""
def unpack(k,v,d):
 raw=base64.b64decode(d.pop('pic'))
 assert len(raw)>18000,(k,len(raw))
 (out/f'启动-{v}-{k}.png').write_bytes(raw)
 return d
key='cloudbell.adventure.travel.v1'
e=[];saves=[];results={}
with sync_playwright() as pw:
 for v in 'AB':
  await_slot();b=start(pw)
  try:
   p=b.new_page(offline=True,viewport={'width':940,'height':570},device_scale_factor=1)
   p.on('pageerror',lambda ex:e.append(str(ex)[:140]))
   p.on('console',lambda m:e.append(m.text[:180]) if m.type=='error' else None)
   p.on('request',lambda r:e.append('external') if r.url.startswith('http') else None)
   p.set_default_timeout(100000)
   p.add_init_script(first);lower()
   p.goto(paths[v].as_uri()+'#check',wait_until='domcontentloaded')
   p.wait_for_function('!!window.initial&&!!window.demo');lower()
   assert p.evaluate('localStorage.length===0')
   record=results[v]={}
   record['首帧']=unpack('首帧',v,p.evaluate(control))
   print(v,'initial',record['首帧']['ready'],flush=True)
   p.screenshot(path=out/f'首屏-{v}.png')
   for index,quality in enumerate(['自动','流畅','精细']):
    for night in (False,True):
     await_slot()
     name=quality+('夜' if night else '昼')
     item=p.evaluate('q=>lensTest.flip(...q)',[night,quality])
     assert item['state']['night']==night and item['state']['mask']==0 and item['state']['mode']==0
     record[name]=unpack(name,v,item)
   p.evaluate("()=>{lensTest.flip(false,'自动');lensTest.btn('start');lensTest.tick()}")
   for i,(x,z,u,w) in enumerate([(-4.3,44,5.35,41.64),(10.6,4.9,-11.6,-.16),(-9.9,-28.1,10.8,-31.62)]):
    await_slot()
    before=p.evaluate("""([x,z,u,w])=>{const l=lensTest;l.place(x,z);l.key('E');l.tick(9);l.place(u,w);return l.snap()}""",[x,z,u,w])
    assert before['state']['rank']==i+1 and before['state']['mask']==(1<<i)-1 and before['state']['nearWish']==i
    name=f'灯{i+1}前';record[name]=unpack(name,v,before)
    after=p.evaluate("""()=>{const l=lensTest;l.key('E');l.tick();return {...l.snap(),saved:l.save()}}""")
    name=f'灯{i+1}后';record[name]=unpack(name,v,after)
    assert after['state']['rank']==i+1 and after['state']['mask']==(2<<i)-1 and after['state']['night']==(i==2)
    if v=='A':saves.append(after['saved'])
    else:assert after['saved']==saves[i]
   record['放灯夜景']=unpack('放灯夜景',v,p.evaluate("()=>{lensTest.place(0,-30);lensTest.tick(280);return lensTest.snap()}"))
   if v=='B':
    checks=[]
    for saved in saves[1:]:
     await_slot()
     q=p.evaluate("""([key,saved])=>{
      const l=lensTest;
      l.btn('pause');localStorage.setItem(key,JSON.stringify(saved));l.btn('backHome');
      if(document.getElementById('continue').hidden)throw Error('Cannot read previous save');
      l.btn('continue');l.tick(130);return demo.read()
     }""",[key,saved])
     assert (q['rank'],q['mask'],q['night'])==(saved['stage'],saved['mask'],saved['night']) and q['mode']==1
     if saved['stage']==3:assert q['gate']>=.999
     checks.append(dict(writtenByA=saved,readByB=q))
    results['isolatedCompatibility']=checks
   assert not e,e
  finally:b.close()
checks={}
for k in results['A']:
 a,b=results['A'][k],results['B'][k]
 with Image.open(out/('启动-A-'+k+'.png'))as im1,Image.open(out/('启动-B-'+k+'.png'))as im2:
  assert im1.size==im2.size
  assert max(ImageStat.Stat(im1.convert('RGB')).stddev)>5
  rgb=ImageChops.difference(im1.convert('RGB'),im2.convert('RGB'))
  checks[k]={'size':im1.size,'same':rgb.getbbox() is None,'max':max(x[1] for x in rgb.getextrema()),'mean':sum(ImageStat.Stat(rgb).mean)/3}
  if k!='首帧':assert a['state']['tri']==b['state']['tri'] and a['state']['draw']==b['state']['draw'],k
print('image checks',[(k,c['size'],c['max'])for k,c in checks.items()])
results.update(comparison=checks,errors=e,sha256={v:hashlib.sha256(paths[v].read_bytes()).hexdigest() for v in 'AB'})
(out/'首帧与愿灯核验.json').write_text(json.dumps(results,ensure_ascii=False,indent=2),'utf8')
assert all(c['same'] for c in checks.values())
