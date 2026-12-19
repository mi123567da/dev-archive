// Original Web Audio score retained as an offline load-error fallback.
import {createRecordedMusic} from './bgm-player.js';
export function createMusic(context,mood){let fallback=null;const recording=createRecordedMusic(context,mood,()=>{fallback=createSynthMusic(context,mood);});return {update(){(fallback||recording).update();},get trackId(){return (fallback||recording).trackId;},destroy(){recording.destroy();fallback?.destroy();}};}
import {selectTrack} from './music-score.js';
function createSynthMusic(context, mood) {
  const master=context.createGain(),filter=context.createBiquadFilter();
  master.gain.value=0;filter.type='lowpass';filter.frequency.value=3000;
  filter.connect(master);master.connect(context.destination);
  let next=context.currentTime,step=0,currentTrack=null,destroyed=false,bus=null;
  const voices=new Set(),buses=new Set();
  function switchTrack(track,now) {
    if(bus){bus.gain.cancelScheduledValues(now);bus.gain.setTargetAtTime(0,now,.08);
      for(const voice of voices)if(voice.bus===bus)voice.oscillator.stop(now+.4);}
    bus=context.createGain();bus.gain.setValueAtTime(0,now);bus.gain.linearRampToValueAtTime(1,now+.3);
    bus.connect(filter);buses.add(bus);currentTrack=track;step=0;next=now+.04;
  }
  function note(midi,start,duration,volume,type='sine',sweep=false) {
    const oscillator=context.createOscillator(),envelope=context.createGain(),target=bus;
    oscillator.type=type;const hz=440*2**((midi-69)/12);
    oscillator.frequency.setValueAtTime(hz,start);
    if(sweep)oscillator.frequency.exponentialRampToValueAtTime(hz*.32,start+duration);
    envelope.gain.setValueAtTime(0,start);envelope.gain.linearRampToValueAtTime(volume,start+.008);
    envelope.gain.exponentialRampToValueAtTime(.0001,start+duration);
    oscillator.connect(envelope);envelope.connect(target);
    const voice={oscillator,bus:target};voices.add(voice);
    oscillator.onended=()=>{voices.delete(voice);oscillator.disconnect();envelope.disconnect();
      if(target!==bus&&![...voices].some(v=>v.bus===target)){target.disconnect();buses.delete(target);}};
    oscillator.start(start);oscillator.stop(start+duration+.03);
  }
  function schedule() {
    if(destroyed)return;
    const state=mood(),now=context.currentTime,enabled=state.enabled&&!state.hidden;
    master.gain.setTargetAtTime(enabled?Math.max(0,Math.min(1,state.volume))*(state.rest?.4:.72):0,now,.12);
    if(context.state!=='running'||!enabled){next=now+.06;return;}
    const track=selectTrack(state);
    if(currentTrack?.id!==track.id)switchTrack(track,now);
    if(next<now)next=now+.04;
    const beat=60/track.bpm,unit=beat/2;
    while(next<now+.22){
      const bar=Math.floor(step/8),degree=track.chords[Math.floor(bar/2)%4];
      const pitch=i=>track.root+track.scale[((i%5)+5)%5]+12*Math.floor(i/5);
      if(step%16===0)for(const interval of [0,2,4])note(pitch(degree+interval)-12,next,beat*7.5,.035,'triangle');
      if(step%4===0)note(pitch(degree)-12,next,beat*1.6,.11);
      if(track.rhythm.includes(step%8)){
        const index=track.melody[step%track.melody.length];
        if(index>=0){const p=pitch(index)+(bar%8>=4?12:0);
          note(p,next,beat*.9,track.boss?.035:.07,track.lead);
          note(p+12,next,beat*.6,track.air,'sine');
          if(step%4===0)note(p,next+beat*.75,beat*.55,.014,'sine');}
      }
      if(track.boss&&!state.rest&&step%2===0)note(pitch(degree+(step%4?2:0)),next,unit*.8,.025,'triangle');
      if(state.playing&&!state.rest&&track.drums.includes(step%8))note(step%4===0?43:55,next,.13,track.boss?.12:.045,'sine',true);
      next+=unit;step++;
    }
  }
  const timer=setInterval(schedule,100);schedule();
  return {update:schedule,get trackId(){return currentTrack?.id;},destroy(){if(destroyed)return;destroyed=true;clearInterval(timer);for(const v of voices)v.oscillator.stop();for(const b of buses)b.disconnect();master.disconnect();filter.disconnect();}};
}
