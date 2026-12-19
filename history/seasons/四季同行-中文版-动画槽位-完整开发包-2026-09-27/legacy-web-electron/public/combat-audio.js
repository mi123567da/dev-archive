// Sampled cues share the same mute, pause, voice and rate budgets as synthesized combat cues.
const SAMPLE_URLS={
 playerHurt:new URL('./assets/audio/sfx-candidates-v1/creature_hurt_02.ogg',import.meta.url),
 enemyDeath:new URL('./assets/audio/sfx-candidates-v1/creature_die_01.ogg',import.meta.url),
};

export function sampledCombatCue(effect){
 if(effect?.death===true)return 'enemyDeath';
 if(effect?.kind==='hit'&&effect.enemy===true)return 'playerHurt';
 return null;
}

export class CombatAudio{
 constructor(context,settings,{fetchImpl=globalThis.fetch}={}){
  this.context=context;this.settings=settings;this.last=-Infinity;this.active=0;this.played=0;this.buffers=new Map();
  this.ready=this.loadSamples(fetchImpl);
 }
 async loadSamples(fetchImpl){
  if(typeof fetchImpl!=='function'||typeof this.context.decodeAudioData!=='function')return;
  await Promise.all(Object.entries(SAMPLE_URLS).map(async([kind,url])=>{
   try{
    const response=await fetchImpl(url);if(!response.ok)return;
    const encoded=await response.arrayBuffer();
    const decoded=await this.context.decodeAudioData(encoded.slice(0));
    this.buffers.set(kind,decoded);
   }catch{}
  }));
 }
 play(kind,weight=1){
  const c=this.context,s=this.settings(),now=c.currentTime;
  if(!s.enabled||s.hidden||s.paused||s.volume<=0||c.state!=='running'||this.active>=4||now-this.last<.09)return false;
  this.last=now;this.active++;this.played++;
  const buffer=this.buffers.get(kind);
  if(buffer){
   const source=c.createBufferSource(),gain=c.createGain();source.buffer=buffer;
   gain.gain.setValueAtTime(.075*s.volume*weight,now);
   source.connect(gain);gain.connect(c.destination);
   source.onended=()=>{this.active--;source.disconnect();gain.disconnect();};
   source.start(now);return true;
  }
  const floral=/flower|bloom|seed/.test(kind),bat=/bat/.test(kind),hit=/hit|Bite|Hurt/i.test(kind),death=/Death/i.test(kind),wind=/wind|gale|Flame/i.test(kind);
  const duration=floral?.19:bat?.12:hit?.07:death?.22:wind?.16:.13,frequency=floral?740:bat?390:hit?150:death?110:wind?260:220;
  const osc=c.createOscillator(),gain=c.createGain(),filter=c.createBiquadFilter();osc.type=floral?'sine':bat?'triangle':'sawtooth';
  filter.type='lowpass';filter.frequency.setValueAtTime(floral?2400:1100,now);filter.frequency.exponentialRampToValueAtTime(260,now+duration);
  osc.frequency.setValueAtTime(frequency,now);osc.frequency.exponentialRampToValueAtTime(floral?frequency*1.45:frequency*.35,now+duration);
  gain.gain.setValueAtTime(.0001,now);gain.gain.linearRampToValueAtTime(.075*s.volume*weight,now+.008);gain.gain.exponentialRampToValueAtTime(.0001,now+duration);
  osc.connect(filter);filter.connect(gain);gain.connect(c.destination);osc.onended=()=>{this.active--;osc.disconnect();filter.disconnect();gain.disconnect();};osc.start(now);osc.stop(now+duration);return true;
 }
}
