let ctx,bus,enabled=true,wind;
let rand=12771;
function random(){rand=(Math.imul(rand,48271)>>>0);return rand/4294967296}
export function startSound(){
 if(!enabled)return;
 try{
 if(!ctx){
  ctx=new AudioContext();bus=ctx.createGain();bus.gain.value=.48;bus.connect(ctx.destination);
  const len=ctx.sampleRate*6,buf=ctx.createBuffer(1,len,ctx.sampleRate),data=buf.getChannelData(0);
  let b=.0;for(let i=0;i<len;i++){b=(b+(random()*2-1)*.025)/1.024;data[i]=b*.34}
  const noise=ctx.createBufferSource();noise.buffer=buf;noise.loop=true;
  wind=ctx.createBiquadFilter();wind.type='lowpass';wind.frequency.value=460;noise.connect(wind);wind.connect(bus);noise.start()
 }
 if(ctx.state==='suspended')ctx.resume().catch(()=>{})
 }catch(e){enabled=false}
}
export function soundEnabled(){return enabled}
export function toggleSound(){enabled=!enabled;if(enabled)startSound();if(bus)bus.gain.setTargetAtTime(enabled?.48:0,ctx.currentTime,.04);return enabled}
export function hit(hz,level=1,duration=4.8){
 if(!enabled||!ctx)return;
 const now=ctx.currentTime;
 for(let [ratio,k,decay] of [[.5,.13,.78],[1,.38,1],[1.004,.19,.9],[2.013,.137,.73],[2.71,.072,.35],[3.901,.038,.21],[5.42,.023,.13]]){
  const osc=ctx.createOscillator(),g=ctx.createGain(),end=now+duration*decay;
  osc.type='sine';osc.frequency.value=hz*ratio;
  g.gain.setValueAtTime(.0001,now);g.gain.exponentialRampToValueAtTime(k*level,now+.014);g.gain.exponentialRampToValueAtTime(.0001,end);osc.connect(g);g.connect(bus);osc.start(now);osc.stop(end+.03);
 }
}
export function background(visible){if(bus)bus.gain.setTargetAtTime(visible&&enabled?.48:0,ctx.currentTime,.08)}
