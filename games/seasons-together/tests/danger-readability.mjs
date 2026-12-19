// node --test tests/danger-readability.mjs
import {test} from 'node:test';
import assert from 'node:assert/strict';
import {queueDanger,drawDangerTimer,dangerShape} from '../source/app/public/presentation.js';

const blast=Object.freeze({id:'a',kind:'telegraph',attack:'blast',x:0,y:0,radius:65,ttl:.1,maxTtl:1.1,enemy:true});
const shot=(x,y,vx=0,vy=0)=>({x,y,vx,vy,radius:6});
function paint(shots=[],previous=null,free=()=>true,e=blast) {
  const words=[];
  const ctx={save(){},restore(){},beginPath(){},roundRect(){},fill(){},stroke(){},
    measureText(){return {width:66};},fillText(s){words.push(s);}};
  const slot=drawDangerTimer(ctx,e,free,shots,previous);
  assert.equal(words.length,slot?2:0);
  return {slot,words};
}
test('the next blast owns the coincident rim, without changing any attack data',()=>{
  const late=Object.freeze({...blast,id:'b',ttl:.5333}),mid=Object.freeze({...blast,id:'c',ttl:.3});
  const leap=Object.freeze({...blast,attack:'leap'}),offset=Object.freeze({...late,x:.01}),other=Object.freeze({...late,radius:55});
  for(const group of [[blast,late,mid],[late,mid,blast],[mid,blast,late]]) {
    const layers=[];
    for(const e of [group[0],offset,leap,group[1],other,group[2]])queueDanger(layers,e);
    assert.deepEqual(layers,[late,offset,leap,mid,other,blast]);
  }
  assert.equal(dangerShape(blast).outer,81);
});
test('enemy shot under the first slot moves the label, never the shot',()=>{
  const p=Object.freeze(shot(0,100)),base=paint(),next=paint([p]);
  assert.equal(base.slot.slot,0);
  assert.notEqual(next.slot.slot,0);
  assert.ok(Math.abs(next.slot.x)>next.slot.w+p.radius||Math.abs(next.slot.y-100)>14+p.radius);
  assert.deepEqual(next.words,['!','爆裂  0.1s']);
});
test('look ahead only to the remaining warning time and keep the slot once safe',()=>{
  const later={...blast,ttl:.65},incoming=shot(-99,100,220);
  const stable=paint([incoming],null,undefined,later).slot;
  assert.notEqual(stable.slot,0);
  assert.equal(paint([incoming]).slot.slot,0);
  assert.equal(paint([],stable).slot.slot,stable.slot);
  assert.equal(paint([],stable,undefined,{...blast,id:'other'}).slot.slot,0);
  assert.notEqual(paint([shot(stable.x,stable.y)],stable).slot.slot,stable.slot);
});
test('a retained slot still respects nameplates and occupied HUD regions',()=>{
  const {slot}=paint();
  const clear=paint([],slot,(x,y)=>x!==slot.x||y!==slot.y);
  assert.notEqual(clear.slot.slot,slot.slot);
  assert.equal(paint([],slot,()=>false).slot,null);
});
test('keep a countdown even when every otherwise legal slot overlaps live shots',()=>{
  const shots=[];
  paint([],null,(x,y)=>{shots.push(shot(x,y));return false;});
  assert.equal(shots.length,48);
  const {slot,words}=paint(shots);
  assert.equal(slot.score,0);
  assert.equal(slot.slot,0);
  assert.equal(words[1],'爆裂  0.1s');
});
test('charge uses its own projected line and does not inherit blast placement',()=>{
  const e={...blast,id:'charge',attack:'charge',x2:400,y2:0,radius:18.4};
  const first=paint([],null,undefined,e).slot;
  const next=paint([shot(first.x,first.y)],first,undefined,e);
  assert.notEqual(next.slot.slot,first.slot);
  assert.equal(next.words[1],'冲锋  0.1s');
  assert.equal(next.slot.h,14);
});
