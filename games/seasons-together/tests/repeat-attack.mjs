import {createHeroAnimationState as make} from '../source/app/public/presentation.js';
import {test} from 'node:test';
import assert from 'node:assert/strict';
for (const [character,attackSound] of Object.entries({blade:'blade',bloom:'flower',gale:'bat',shade:'shadowOrb'})){
 test(character+' updates a repeat attack on a new serial and ignores redraws, duplicates, invalid audio and rollback',()=>{
  const s=make(),p={id:'solo',character,attackSound,attackSerial:0,castSerial:0,facingX:1,facingY:0,x:100,y:100};
  assert.equal(s.ingest(p,0),null);
  const left={...p,attackSerial:1,attackAngle:Math.PI};
  const right={...p,attackSerial:2,attackAngle:0};
  const one=s.ingest(left,.1),two=s.ingest(right,.49);
  assert.equal(one.angle,Math.PI);
  assert.deepEqual(two,{...one,elapsedMs:0,angle:0});
  assert.deepEqual(s.sample(right,.49),two);
  assert.deepEqual(s.ingest({...right,attackAngle:Math.PI},.55),{...two,elapsedMs:60});
  assert.deepEqual(s.ingest({...left,attackSerial:3,attackSound:'unknown'},.64),{...two,elapsedMs:150});
  assert.equal(s.ingest(p,.68),null);
 });
}
test('blade Q wins over simultaneous auto then keeps priority until the next attack after expiration',()=>{
 const s=make(),p={id:'solo',character:'blade',attackSound:'blade',facingX:1,attackSerial:0,castSerial:0};
 s.ingest(p,0);
 const q={...p,attackSerial:1,castSerial:1,castKey:'blade_q',castAngle:Math.PI,attackAngle:0};
 const a=s.ingest(q,.1);
 assert.equal(a.source,'cast');
 assert.equal(a.angle,Math.PI);
 assert.deepEqual(s.ingest({...q,attackSerial:2},.6),{...a,elapsedMs:500});
 assert.equal(s.ingest({...q,attackSerial:2},.77),null);
 assert.deepEqual(s.ingest({...q,attackSerial:3},.9),{key:'blade_auto_attack',source:'auto',angle:0,elapsedMs:0});
});