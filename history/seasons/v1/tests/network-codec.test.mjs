import assert from 'node:assert/strict';
import test from 'node:test';
import {StateDecoder,StateEncoder} from '../public/state-codec.js';

const empty=()=>({players:[],enemies:[],pets:[],projectiles:[],pickups:[],effects:[],time:0});
const transmit=(encoder,decoder,state,now)=>{
  const prepared=encoder.prepare(state,now);
  const decoded=decoder.decode(JSON.parse(JSON.stringify(prepared.frame)));
  prepared.commit();return decoded;
};
const byId=state=>Object.fromEntries(Object.entries(state).map(([key,value])=>[key,Array.isArray(value)?[...value].sort((a,b)=>String(a.id).localeCompare(String(b.id))):value]));

for(const version of [1,2])test(`delta-v${version} matches full snapshots through entity/schema additions, removals and numeric normalization`,()=>{
  const encoder=new StateEncoder({version}),decoder=new StateDecoder(),fresh=new StateDecoder();
  const states=[
    {...empty(),players:[{id:'p1',x:1.23456,y:3,hp:100}],notice:'ready'},
    {...empty(),players:[{id:'p1',x:2.54321,y:3,hp:90,extra:{power:4.123456}}],enemies:[{id:'e1',x:8,y:10,hp:20}],time:1},
    {...empty(),players:[{id:'p1',x:3.12349,hp:90}],enemies:[{id:'e2',x:4,y:5,hp:30}],effects:[{id:'fx1',x:2,kind:'hit'}],time:2},
    {...empty(),players:[{id:'p1',x:4,hp:90}],pets:[{id:'pet1',owner:'p1',x:2}],time:3}
  ];
  for(let index=0;index<states.length;index++){
    const actual=transmit(encoder,decoder,states[index],1000+index*50);
    const expected=transmit(new StateEncoder({version}),fresh,states[index],1000+index*50);
    assert.deepEqual(byId(actual),byId(expected));
  }
});

test('discarding prepared but unsent frames never advances the delta baseline',()=>{
  const encoder=new StateEncoder({version:2}),decoder=new StateDecoder();
  const state={...empty(),players:[{id:'p1',x:1}]};
  transmit(encoder,decoder,state,1000);
  const dropped=encoder.prepare({...state,time:2},1050);
  const next=encoder.prepare({...state,time:3},1100);
  assert.equal(next.frame.seq,dropped.frame.seq);
  assert.equal(next.frame.base,1);
  const decoded=decoder.decode(next.frame);next.commit();
  assert.equal(decoded.time,3);assert.equal(encoder.seq,2);
});

test('decoder rejects missing/out-of-order delta bases and accepts explicit full resync',()=>{
  const encoder=new StateEncoder({version:2}),decoder=new StateDecoder();
  transmit(encoder,decoder,empty(),1000);
  const lost=encoder.prepare({...empty(),time:1},1050);lost.commit();
  const next=encoder.prepare({...empty(),time:2},1100);next.commit();
  assert.equal(decoder.decode(next.frame),null);
  assert.equal(decoder.seq,1);
  assert.equal(decoder.decode(lost.frame).time,1);
  assert.equal(decoder.decode(next.frame).time,2);
  assert.equal(decoder.decode(lost.frame),null);
  encoder.reset();const full=encoder.prepare({...empty(),time:3},1150);
  assert.equal(full.frame.base,null);assert.equal(decoder.decode(full.frame).time,3);
});
