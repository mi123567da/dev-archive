from 测路 import *
import re
def trial(pw,name,css,version='A',sync=False,trigger=''):
 await_slot()
 e=[]
 b=start(pw)
 try:
  p,_=load(b,version,'auto',False,e)
  if css:p.add_style_tag(content=css)
  p.evaluate("""()=>{
   window.logLong=[];window.timing=[];window.lastToast='';window.changes=[];
   const toast=document.querySelector('#toast');
   new MutationObserver(()=>{if(lastToast!==toast.className){changes.push([timing.length,toast.className]);lastToast=toast.className}}).observe(toast,{attributes:true});
   if(PerformanceObserver.supportedEntryTypes.includes('long-animation-frame')){
    const obs=new PerformanceObserver(list=>{for(const ent of list.getEntries()){
     const {startTime:t,duration:d,renderStart:r,styleAndLayoutStart:s}=ent;
     logLong.push([timing.length,t,d,r,s])
    }});obs.observe({type:'long-animation-frame'})
   }
  }""")
  js=(root/'路线.js').read_text('utf8')
  js=js.replace('const prev=info.rows.at(-1);','timing.push([t0,t1,tm]);const prev=info.rows.at(-1);')
  js=js.replace('const s=demo.tick(a.value,1/60,true),t1=performance.now(),k=info.rows.length;',trigger+'const s=demo.tick(a.value,1/60,true),t1=performance.now(),k=info.rows.length;'+("if(k>=37&&k<=48||k>=148&&k<165){gl.readPixels(0,0,1,1,gl.RGBA,gl.UNSIGNED_BYTE,new Uint8Array(4));timing.p??={};timing.p[k]=performance.now()-t1;}" if sync else ""))
  p.evaluate(js,dict(diagnose=False))
  overlaps=[]
  for i in range(6):
   await_slot()
   p.evaluate('trail.step(32,[])')
   if renders():overlaps.append(i)
  r=p.evaluate("()=>({...trail.result(),timing,logLong,changes,sync:timing.p})")
  r.update(overlaps=overlaps,name=name,mode='diagnostic only',css=css,version=version,trigger=trigger)
  assert not e
  rows=r['rows'];print(name,[(k,row[1],row[2]) for k,row in enumerate(rows) if row[1]>44],r['changes'],r['overlaps'],flush=True)
  print('bridge peak',max(row[1] for row in rows[152:163]),'long animation frames',r['logLong'][-6:],flush=True)
  (temp/f'桥段-{name}.json').write_text(json.dumps(r,ensure_ascii=False),'utf8')
 finally:b.close()
if __name__=='__main__':
 experiments={'独立层':('#toast{will-change:opacity}','A',False,''),'完整':('','A',False,''),'提示':('#toast{transition:none!important}','A',False,''),'界面':('#hud,#controls,#shade{display:none!important}','A',False,''),'同步':('','A',True,''),'静止':('','A',False,"if(info.rows.length>=142&&info.rows.length<=162){demo.place(0,34,-6.28,.155)}"),'提示延后':('','A',False,"if(info.rows.length===145){document.getElementById('wishes').click()}")}
 with sync_playwright() as pw:
  for id in sys.argv[1:]:
   trial(pw,id,*experiments[re.sub(r'\d+$','',id)])
