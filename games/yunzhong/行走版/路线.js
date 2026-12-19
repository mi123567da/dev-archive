({diagnose=false})=>{
 const press=(code,down)=>window.dispatchEvent(new KeyboardEvent(down?'keydown':'keyup',{code,key:code.slice(-1).toLowerCase(),bubbles:true}));
 const hit=code=>{press(code,true);press(code,false)};
 const field=document.getElementById('view'),gl=field.getContext('webgl2'),ext=gl.getExtension('WEBGL_debug_renderer_info');
 const dims=[innerWidth,innerHeight,field.width,field.height],gpu=ext?gl.getParameter(ext.UNMASKED_RENDERER_WEBGL):'WebGL2';
 const frame=()=>new Promise(r=>requestAnimationFrame(r));
 const state=()=>demo.read(),key=k=>hit('Key'+k);
 const info={dims,gpu,rows:[],events:[],stops:[],phases:[],clock:document.getElementById('clock').textContent};
 const add=(phase,mode='walk')=>{info.phases.push([info.rows.length,phase,mode]);current=phase;};
 let current='',metric=[0,0,0,0,0],down=new Set(),mark='';
 const set=(...keys)=>{
  for(const k of down)if(!keys.includes(k))press(k,false);
  for(const k of keys)if(!down.has(k))press(k,true);
  down=new Set(keys)
 };
 if(diagnose)for(const [idx,name] of ['bufferData','bufferSubData','compileShader','linkProgram','texImage2D'].entries()){
  const call=gl[name];
  gl[name]=function(...args){
   metric[idx]+=idx===0?(args[1]?.byteLength||Number(args[1])||0):idx===1?((args[4]||args[2].length)*(args[2].BYTES_PER_ELEMENT||1)):1;
   return call.apply(this,args)
  }
 }
 function* path(){
  const lanterns=[[5.35,41.64],[-11.6,-.16],[10.8,-31.62]];
  for(let i=0;i<4;i++){
   add(['渡云钟','松涛钟','日照钟','金莲'][i]);
   key('G');if(!state().auto)throw Error('guide '+JSON.stringify(state()));
   let n=0;
   while(state().auto){if(++n>310)throw Error('route blocked');yield 3}
   if(!state().near||state().rank!==i)throw Error(JSON.stringify(state()));
   info.stops.push([info.rows.length,'bell',i,state().x,state().z]);
   if(i===3)break;
   mark='bell'+i;key('E');if(state().rank!==i+1)throw Error('ring '+i);
   for(let k=0;k<6;k++)yield 3;
   const [x,z]=lanterns[i];
   add('转向愿灯'+(i+1),'turn');
   const offset=()=>{const s=state(),a=Math.atan2(s.x-x,s.z-z)-s.yaw;return Math.atan2(Math.sin(a),Math.cos(a))};
   n=0;
   while(Math.abs(offset())>.051){if(++n>34)throw Error('turn');set(offset()>0?'ArrowLeft':'ArrowRight');yield 3}
   add(['归舟','听雨','长明'][i]);n=0;
   while(Math.hypot(state().x-x,state().z-z)>.31){
    if(++n>110)throw Error('walk '+JSON.stringify(state())+' '+x+'/'+z);
    const a=offset();set('KeyW',...(Math.abs(a)>.055?[a>0?'ArrowLeft':'ArrowRight']:[]));yield 3
   }
   set();if(state().nearWish!==i)throw Error('lamp '+JSON.stringify(state()));
   info.stops.push([info.rows.length,'wish',i,state().x,state().z]);
   mark='wish'+i;key('E');if(state().mask!==2**(i+1)-1)throw Error('wish '+i);
   for(let k=0;k<6;k++)yield 3;
   add('回望'+(i+1),'turn');set(i===1?'ArrowLeft':'ArrowRight');
   for(let k=0;k<27;k++)yield 3;
   set()
  }
  set();
  if(!state().night||state().mask!==7||state().gate<.999||state().rank!==3)throw Error('incomplete')
 }
 const it=path();
 window.trail={
  async warm(){for(let i=0;i<14;i++){await frame();demo.tick(1,1/60,true)}await frame();return {gpu,dims,visibility:document.visibilityState}},
  async step(n,shots=[]){
   await frame();let last=performance.now();
   for(let i=0;i<n;i++){
    metric=[0,0,0,0,0];
    const t0=performance.now(),a=it.next();if(a.done)return {done:true,count:info.rows.length};
    const s=demo.tick(a.value,1/60,true),t1=performance.now(),k=info.rows.length;
    if(shots.includes(k)){
     (info.pics||={})[k]=field.toDataURL('image/png').split(',')[1]
    }
    await frame();const tm=performance.now();
    const prev=info.rows.at(-1);
    const yawDiff=prev?Math.abs(s.yaw-prev[6]):0;
    if(mark||metric[0]||metric[2]||metric[3])info.events.push([k,mark,...metric]);
    info.rows.push([current,+(tm-last).toFixed(2),+(t1-t0).toFixed(3),s.tri,+s.x.toFixed(4),+s.z.toFixed(4),+s.yaw.toFixed(5),+s.pitch.toFixed(5),s.draw,mark,+yawDiff.toFixed(4),metric[0],metric[1],metric[2],s.rank,s.mask,Number(s.night)]);
    last=tm;mark=''
   }
   return {done:false,count:info.rows.length}
  },
  result:()=>info
 };return {dims,gpu}
}