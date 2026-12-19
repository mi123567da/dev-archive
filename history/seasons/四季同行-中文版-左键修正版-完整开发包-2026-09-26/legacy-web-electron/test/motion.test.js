import test from 'node:test';
import assert from 'node:assert/strict';
import {MotionWorld} from '../public/motion.js';
test('local movement responds before a network update and updates only once per frame',()=>{
  const m=new MotionWorld(),e={id:'p',x:1200,y:800,movementSpeed:230};m.ingest([e],0);
  const first=m.sample(e,16,1/60,{local:true,input:{x:1,y:0}}),x=first.x,phase=first.phase;
  assert.ok(x>1202);m.sample(e,16,1/60,{local:true,input:{x:1,y:0}});assert.equal(first.x,x);assert.equal(first.phase,phase);
});
test('remote movement interpolates across snapshots instead of chasing a static target',()=>{
  const m=new MotionWorld(),e={id:'p',x:1200,y:800};m.ingest([e],0);e.x=1208;m.ingest([e],33);
  const a=m.sample(e,41,1/60).x,b=m.sample(e,49,1/60).x,c=m.sample(e,57,1/60).x;
  assert.ok(a<b&&b<c);assert.ok(Math.abs((c-b)-(b-a))<.01);
});
test('teleports do not become a long correction slide and pauses stop prediction',()=>{
  const m=new MotionWorld(),e={id:'p',x:1200,y:800};m.ingest([e],0);e.x=1430;m.ingest([e],33);
  assert.equal(m.sample(e,40,1/60,{local:true,paused:true,input:{x:1,y:0}}).x,1430);
});

test('ack replay respects a direction change and a released key during 300ms RTT',()=>{
  const m=new MotionWorld();m.setLatency(300);
  m.recordInput({seq:1,x:1,y:0},0);m.recordInput({seq:2,x:0,y:1},200);m.recordInput({seq:3,x:0,y:0},350);
  const e={id:'p',x:1223,y:800,movementSpeed:230,inputAck:1,inputAgeMs:100};
  assert.deepEqual(m.replay(e,400),{x:23,y:34.5});
  m.ingest([e],400,{localId:'p'});const before=m.sample(e,401,0,{local:true}).x;
  for(let now=417;now<1200;now+=16)m.sample(e,now,.016,{local:true,input:{x:0,y:0}});
  const after=m.sample(e,1200,.016,{local:true});
  assert.ok(after.x>before);assert.ok(Math.abs(after.x-1246)<.02);assert.ok(Math.abs(after.y-834.5)<.02);
});

test('remote extrapolation is bounded, stale snapshots are ignored, and missing entities do not clear others',()=>{
  const m=new MotionWorld(),e={id:'remote',x:100,y:100,moving:true,movementSpeed:230};
  m.ingest([e],0,{net:{snapshotId:1,serverTime:10000,snapshotHz:15}});
  e.x=115.4;m.ingest([e],67,{net:{snapshotId:2,serverTime:10067,snapshotHz:15}});
  const stale=m.ingest([{...e,x:0}],80,{net:{snapshotId:1,serverTime:10000,snapshotHz:15}});assert.equal(stale,false);
  const a=m.sample(e,1000,.016).x,b=m.sample(e,5000,.016).x;assert.equal(a,b);assert.ok(a<=e.x+230*.08);
  m.sample({id:'spawn',x:50,y:50},5001,.016);assert.ok(m.tracks.has('remote'));
});

test('pause and reconnect discard prediction history and normalized input cannot exceed movement speed',()=>{
  const m=new MotionWorld(),e={id:'p',x:1200,y:800,movementSpeed:230};m.recordInput({seq:99,x:10,y:10},0);
  m.ingest([e],0,{localId:'p'});const moved=m.sample(e,16,1/60,{local:true,input:{x:10,y:10}});
  assert.ok(Math.hypot(moved.x-1200,moved.y-800)<=230/60+.0001);
  m.ingest([e],33,{localId:'p',paused:true});assert.equal(m.inputs.length,0);assert.equal(m.sample(e,40,.016,{local:true,paused:true,input:{x:1,y:0}}).x,1200);
  m.clear();m.recordInput({seq:1,x:0,y:0},100);assert.equal(m.inputs[0].seq,1);assert.equal(m.snapshotId,-1);
});

function simulatedLatency(Motion){
  const m=new Motion();m.setLatency?.(300);
  const commands=[],deliveries=[];let sequence=0,serverX=1200,serverY=800,serverInput={x:0,y:0},serverAck=null,age=0,snapshotId=0;
  let nextServer=1000/30,nextFrame=1000/60,nextHeartbeat=0,lastSignature='',latest={id:'p',x:1200,y:800,movementSpeed:230},idealX=1200,idealY=800,totalError=0,count=0,maxStep=0,lastX=1200,lastY=800,previousDelivery=0;
  m.ingest([latest],0,{localId:'p'});
  for(let now=0;now<=4000;now++){
    const input=now<1200?{x:1,y:0}:now<2400?{x:0,y:1}:{x:0,y:0},signature=JSON.stringify(input);
    if(signature!==lastSignature||now>=nextHeartbeat){const command={seq:++sequence,...input};m.recordInput?.(command,now);commands.push({...command,at:now+150});lastSignature=signature;nextHeartbeat=now+250;}
    while(commands.length&&commands[0].at<=now){const command=commands.shift();serverInput=command;serverAck=command.seq;age=0;}
    if(now>=nextServer){
      serverX+=serverInput.x*230/30;serverY+=serverInput.y*230/30;age+=1000/30;
      if(++snapshotId%2===0){const jitter=[-25,15,30,-10,0][snapshotId%5],at=Math.max(previousDelivery+1,now+150+jitter);previousDelivery=at;deliveries.push({at,serverTime:now,snapshotId,state:{...latest,x:serverX,y:serverY,inputAck:serverAck,inputAgeMs:age}});}
      nextServer+=1000/30;
    }
    while(deliveries.length&&deliveries[0].at<=now){const packet=deliveries.shift();latest=packet.state;m.ingest([latest],now,{localId:'p',net:{snapshotId:packet.snapshotId,serverTime:packet.serverTime,snapshotHz:15}});}
    if(now>=nextFrame){
      idealX+=input.x*230/60;idealY+=input.y*230/60;
      const result=m.sample(latest,now,1/60,{local:true,input});
      if(now>600&&now<2800){totalError+=Math.hypot(result.x-idealX,result.y-idealY);count++;maxStep=Math.max(maxStep,Math.hypot(result.x-lastX,result.y-lastY));}
      lastX=result.x;lastY=result.y;nextFrame+=1000/60;
    }
  }
  return {meanError:totalError/count,maxStep};
}

class PreviousMotion {
  ingest(entities,now){const e=entities[0];this.t??={x:e.x,y:e.y};this.t.toX=e.x;this.t.toY=e.y;this.t.at=now;}
  sample(e,now,dt,{input}){const t=this.t,age=Math.max(0,Math.min(.1,(now-t.at)/1000)),correction=1-Math.exp(-dt*8);t.x+=input.x*230*dt;t.y+=input.y*230*dt;t.x+=(t.toX+input.x*230*age-t.x)*correction;t.y+=(t.toY+input.y*230*age-t.y)*correction;return t;}
}
test('300ms RTT plus ordered 30ms jitter: acknowledgement replay reduces visible movement error',t=>{
  const before=simulatedLatency(PreviousMotion),after=simulatedLatency(MotionWorld);
  t.diagnostic(`300ms RTT + jitter: mean position error ${before.meanError.toFixed(2)} -> ${after.meanError.toFixed(2)} world pixels; max rendered step ${after.maxStep.toFixed(2)} px/frame`);
  assert.ok(after.meanError<before.meanError*.4);assert.ok(after.meanError<12);assert.ok(after.maxStep<12);
});

test('local prediction reaches all four quarters of the enlarged world and clamps only at the new edges',()=>{
 const m=new MotionWorld(),e={id:'p',x:4320,y:2760,movementSpeed:230};m.ingest([e],0,{localId:'p'});
 const t=m.sample(e,16,.016,{local:true,input:{x:1,y:1}});assert.ok(t.x>4320&&t.y>2760);
 e.x=4799;e.y=3199;m.ingest([e],50,{localId:'p'});const edge=m.sample(e,66,.016,{local:true,input:{x:1,y:1}});assert.equal(edge.x,4778);assert.equal(edge.y,3178);
});
