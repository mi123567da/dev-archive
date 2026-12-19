// Local CC0 recordings; decode as audio buffers to avoid media-element GPU allocation.
// Original synthesized music remains the load-error fallback.
export const TRACKS={town:{title:'Town Theme RPG',file:'town.mp3'},field:{title:'The Field Of Dreams',file:'field.mp3'},explore:{title:'Unexplored Expansion',file:'explore.mp3'},battle:{title:'Fairy Battles',file:'battle.ogg'}};
export function recordingFor(s){return s.boss?'battle':!s.playing||s.camp?'town':['summer','autumn'].includes(s.season)?'explore':'field';}
export function createRecordedMusic(context,mood,onFailure){
 const master=context.createGain(),buffers=new Map();master.gain.value=0;master.connect(context.destination);
 let current=null,wanted=null,serial=0,destroyed=false,failed=false;
 const load=id=>{
  if(!buffers.has(id))buffers.set(id,fetch(`/music/${TRACKS[id].file}`).then(r=>{if(!r.ok)throw Error(`BGM HTTP ${r.status}`);return r.arrayBuffer();}).then(data=>context.decodeAudioData(data)));
  return buffers.get(id);
 };
 function stop(item,now=context.currentTime){if(!item)return;try{item.gain.gain.cancelScheduledValues(now);item.gain.gain.setTargetAtTime(0,now,.12);item.source.stop(now+.55);}catch{}}
 function fail(error){if(failed||destroyed)return;failed=true;clearInterval(timer);stop(current);master.disconnect();console.warn('离线配乐解码失败，回退程序化配乐',error?.message);onFailure();}
 async function switchTo(id,token){
  try{
   const buffer=await load(id);if(destroyed||failed||token!==serial||wanted!==id)return;
   const now=context.currentTime,source=context.createBufferSource(),gain=context.createGain();source.buffer=buffer;source.loop=true;source.connect(gain);gain.connect(master);
   gain.gain.setValueAtTime(0,now);gain.gain.linearRampToValueAtTime(1,now+.65);const old=current;current={id,source,gain};source.start();stop(old,now);
   if(old)setTimeout(()=>{try{old.source.disconnect();old.gain.disconnect();}catch{}},700);
  }catch(error){fail(error);}
 }
 function update(){
  if(destroyed||failed)return;const s=mood(),now=context.currentTime,enabled=s.enabled&&!s.hidden&&context.state==='running'&&s.volume>0;
  master.gain.setTargetAtTime(enabled?Math.min(1,Math.max(0,s.volume))*(s.rest?.18:.35):0,now,.1);
  if(!enabled){if(current){stop(current,now);current=null;serial++;}wanted=null;return;}
  const id=recordingFor(s);if(current?.id===id||wanted===id&&!current)return;
  wanted=id;switchTo(id,++serial);
 }
 const timer=setInterval(update,200);update();
 return {update,get trackId(){return `cc0-${current?.id||wanted||'loading'}`;},destroy(){if(destroyed)return;destroyed=true;clearInterval(timer);serial++;stop(current);setTimeout(()=>master.disconnect(),600);}};
}
