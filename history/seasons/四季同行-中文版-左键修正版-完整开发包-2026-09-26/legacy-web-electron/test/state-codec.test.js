import test from 'node:test';import assert from 'node:assert/strict';
import {StateEncoder,StateDecoder} from '../public/state-codec.js';
const state=()=>({players:[{id:'p',x:0,hp:120,skills:[{id:'bat',level:1,branch:null}]}],enemies:[{id:'e',x:10,y:10,hp:30}],pets:[],projectiles:[],pickups:[],effects:[],time:1,paused:false});
function send(encoder,decoder,s,now){const prepared=encoder.prepare(s,now),decoded=decoder.decode(JSON.parse(JSON.stringify(prepared.frame)));prepared.commit();return {frame:prepared.frame,decoded};}
test('v2 adds effect schemas without resending the world and patches metadata including removals',()=>{
 const e=new StateEncoder({version:2}),d=new StateDecoder(),s=state();s.world={width:5400};s.boss={hp:50};
 const first=send(e,d,s,0);s.effects.push({id:'fx',kind:'hit',amount:9});delete s.boss;s.time=2;
 const next=send(e,d,s,2100);assert.equal(next.frame.base,1);assert.ok(next.frame.keys);assert.equal(next.frame.meta.world,undefined);assert.deepEqual(next.frame.removedMeta,['boss']);assert.deepEqual(next.decoded,s);assert.deepEqual(next.frame.groups.enemies,[[],[]]);assert.deepEqual(first.decoded.boss,{hp:50});
 s.effects[0].radius=30;e.prepare(s,2200);s.effects[0].radius=45;
 assert.deepEqual(send(e,d,s,2300).decoded,s);
 const lost=e.prepare(s,2400);lost.commit();assert.equal(send(e,d,s,2500).decoded,null);
 assert.deepEqual(send(e,d,s,15000).decoded,s);e.reset();assert.deepEqual(send(e,d,s,16000).decoded,s);
});
test('delta codec handles creation, removal, schema changes, nested data and independent prior snapshots',()=>{
 const e=new StateEncoder(),d=new StateDecoder(),s=state();const first=send(e,d,s,0);assert.deepEqual(first.decoded,s);s.enemies[0].x=40;s.players[0].skills[0].level=2;s.enemies.push({id:'f',x:50,y:30,hp:40});
 const second=send(e,d,s,50);assert.equal(second.frame.base,1);assert.deepEqual(second.decoded,s);assert.equal(first.decoded.enemies[0].x,10);s.enemies.shift();s.effects.push({id:'fx',x:2,kind:'hit',amount:9});
 assert.deepEqual(send(e,d,s,100).decoded,s);assert.deepEqual(send(e,d,s,2200).decoded,s);
});
test('skipped outbound frames never advance the delta base and missing frames recover from a full state',()=>{
 const e=new StateEncoder(),d=new StateDecoder(),s=state();send(e,d,s,0);s.enemies[0].x=30;e.prepare(s,50);s.enemies[0].x=50;
 const current=send(e,d,s,100);assert.equal(current.frame.base,1);assert.equal(current.decoded.enemies[0].x,50);
 const lost=e.prepare(s,150);lost.commit();s.enemies[0].x=80;assert.equal(send(e,d,s,200).decoded,null);
 e.reset();assert.deepEqual(send(e,d,s,300).decoded,s);
});
test('dense movement frames substantially reduce serialized network payload',()=>{
 const e=new StateEncoder(),d=new StateDecoder(),s=state();s.enemies=Array.from({length:240},(_,i)=>({id:'enemy-'+i,kind:'tank',season:'spring',name:'树根卫士',x:100+i*4,y:200,hp:620,maxHp:620,radius:25,angle:0,slow:false,frozen:false,charging:false}));
 s.pets=Array.from({length:100},(_,i)=>({id:'pet-'+i,ownerId:'p',kind:'spirit',x:200+i*3,y:300,hp:162,maxHp:162,level:1,radius:17,reviveLeft:0,boosted:false}));
 send(e,d,s,0);for(const entity of [...s.enemies,...s.pets])entity.x+=3;
 const {frame,decoded}=send(e,d,s,50);assert.deepEqual(decoded,s);const old=JSON.stringify({type:'state',state:s}).length,next=JSON.stringify(frame).length;assert.ok(next<old*.3,`${next}/${old}`);
});
