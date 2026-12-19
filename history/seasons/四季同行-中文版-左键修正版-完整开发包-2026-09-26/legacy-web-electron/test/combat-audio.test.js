import test from 'node:test';
import assert from 'node:assert/strict';
import {CombatAudio,sampledCombatCue} from '../public/combat-audio.js';

function createContext(){
 const sources=[];
 const param=()=>({value:0,setValueAtTime(value){this.value=value;},linearRampToValueAtTime(value){this.value=value;},exponentialRampToValueAtTime(value){this.value=value;}});
 const context={currentTime:1,state:'running',destination:{},sources,
  createBufferSource(){const node={connect(){},disconnect(){},start(time){this.startedAt=time;}};sources.push(node);return node;},
  createGain(){return {gain:param(),connect(){},disconnect(){}};},
  createOscillator(){return {frequency:param(),type:'sine',connect(){},disconnect(){},start(){},stop(){}};},
  createBiquadFilter(){return {frequency:param(),type:'lowpass',connect(){},disconnect(){}};},
  async decodeAudioData(bytes){return {bytes,duration:.65};},
 };
 return context;
}

test('CC0 hurt and confirmed-death cues load as WebAudio buffers and use the existing volume curve',async()=>{
 const context=createContext(),calls=[];let settings={enabled:true,volume:.6,hidden:false,paused:false};
 const audio=new CombatAudio(context,()=>settings,{fetchImpl:async url=>{const pathname=new URL(url).pathname;calls.push(pathname.slice(pathname.lastIndexOf('/assets/')));return {ok:true,arrayBuffer:async()=>new ArrayBuffer(8)};}});
 await audio.ready;
 assert.deepEqual(calls.sort(),[
  '/assets/audio/sfx-candidates-v1/creature_die_01.ogg',
  '/assets/audio/sfx-candidates-v1/creature_hurt_02.ogg',
 ].sort());
 assert.equal(audio.play('playerHurt',.32),true);
 assert.equal(context.sources[0].buffer.duration,.65);
 assert.equal(audio.active,1);
 assert.ok(Math.abs(audio.played-1)<1e-9);
});

test('only explicit enemy death and enemy-caused hurt effects select sampled cues',()=>{
 assert.equal(sampledCombatCue({kind:'hit',death:true}), 'enemyDeath');
 assert.equal(sampledCombatCue({kind:'hit',enemy:true}), 'playerHurt');
 assert.equal(sampledCombatCue({kind:'hit'}), null);
 assert.equal(sampledCombatCue({kind:'hit',despawn:true}), null);
 assert.equal(sampledCombatCue({kind:'enemyGone'}), null);
});

test('sampled cues respect mute, hidden, pause, context and volume gates',async()=>{
 const context=createContext();let settings={enabled:false,volume:.6,hidden:false,paused:false};
 const audio=new CombatAudio(context,()=>settings,{fetchImpl:async()=>({ok:true,arrayBuffer:async()=>new ArrayBuffer(1)})});
 await audio.ready;
 assert.equal(audio.play('enemyDeath'),false);
 settings.enabled=true;settings.hidden=true;assert.equal(audio.play('enemyDeath'),false);
 settings.hidden=false;settings.paused=true;assert.equal(audio.play('enemyDeath'),false);
 settings.paused=false;context.state='suspended';assert.equal(audio.play('enemyDeath'),false);
 context.state='running';settings.volume=0;assert.equal(audio.play('enemyDeath'),false);
 assert.equal(context.sources.length,0);assert.equal(audio.played,0);
});

test('sampled cues respect the shared 90 ms rate gate and four voice budget',async()=>{
 const context=createContext(),audio=new CombatAudio(context,()=>({enabled:true,volume:1,hidden:false,paused:false}),{fetchImpl:async()=>({ok:true,arrayBuffer:async()=>new ArrayBuffer(1)})});
 await audio.ready;
 assert.equal(audio.play('enemyDeath'),true);
 context.currentTime+=.05;assert.equal(audio.play('playerHurt'),false);
 for(let i=1;i<4;i++){context.currentTime+=.1;assert.equal(audio.play('enemyDeath'),true);}
 context.currentTime+=.1;assert.equal(audio.play('enemyDeath'),false);
 assert.equal(audio.active,4);
 context.sources[0].onended();assert.equal(audio.active,3);
});
