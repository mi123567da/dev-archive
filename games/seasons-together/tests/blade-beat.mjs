import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {createHeroAnimationState} from '../source/app/public/presentation.js';

// Look up the actual production poses so this catches regressions in either timing or art.
const manifest = JSON.parse(readFileSync(new URL('../source/app/public/assets/animations/manifest.json', import.meta.url)));
const frames = manifest.animations.blade_auto_attack.frames;
function pose(clip) {
  let t = clip.elapsedMs;
  for (const frame of frames) {
    if (t < frame.durationMs) return frame.src.split('/').pop();
    t -= frame.durationMs;
  }
  assert.fail('Animation clock ran past the final blade frame');
}
function fighter(tempo) {
  const anim = createHeroAnimationState();
  const p = {id:'solo',character:'blade',attackSound:'blade',attackSerial:0,castSerial:0,
    skills:[{id:'blade',level:tempo?5:1,branch:tempo?'tempo':null}]};
  anim.ingest(p,0);
  return {anim,p};
}
test('an isolated normal swing keeps the original wind-up, contact and recovery', () => {
  const {anim,p}=fighter(false);
  anim.ingest({...p,attackSerial:1,attackAngle:0},1);
  for (const age of [0,85,86,180,181,299,300,439]) assert.equal(anim.sample(p,1+age/1000).elapsedMs,age);
  assert.equal(anim.sample(p,1.441),null);
});
for (const hz of [30,60]) {
  test('repeated blade attacks reach visible contact on the live side at '+hz+' fps', () => {
    for (const gap of [400,300,200,150,100]) {
      const {anim,p}=fighter(gap<=200);
      for (let i=0;i<6;i++) {
        const start=1+i*gap/1000, angle=i%3===0?Math.PI:0;
        const packet={...p,attackSerial:i+1,attackAngle:angle};
        const opening=anim.ingest(packet,start);
        assert.equal(opening.elapsedMs,0);
        const poses=[];
        for(let frame=0;frame*1000<hz*gap;frame++) {
          const clip=anim.sample(p,start+frame/hz);
          assert.equal(clip.angle,angle);
          assert.equal(clip.source,'auto');
          poses.push(pose(clip));
        }
        assert.equal(poses[0],'attack0.png');
        const cuts=poses.filter(v=>v==='attack2.png').length;
        assert.ok(cuts>=(gap>=200 ? hz/15 : 1),JSON.stringify({gap,poses}));
        if (gap>=200 && (gap!==300 || i>0)) assert.ok(poses.includes('attack3.png'),JSON.stringify({gap,i,poses}));
      }
    }
  });
}
test('jitter and duplicate packets keep the cut visible, and the final swing can recover', () => {
  const {anim,p}=fighter(true);
  const ages=[[0,25,74,95,142,161],[0,26,70,90,136,161],[0,37,57,99,138,161],[0,19,59,91,116,165]];
  let last;
  for (const [i,startMs] of [1000,1203,1402,1609].entries()){
    const packet={...p,attackSerial:i+1,attackAngle:i%2?Math.PI:0};
    const start=startMs/1000;
    last=start;
    anim.ingest(packet,start);
    const shots=ages[i].map(age=>{
      const sample=anim.ingest({...packet},start+age/1000);
      assert.equal(sample.angle,packet.attackAngle);
      return pose(sample);
    });
    assert.ok(shots.filter(s=>s==='attack2.png').length>=2);
  }
  assert.equal(pose(anim.sample(p,last+.29)),'attack3.png');
  assert.equal(anim.sample(p,last+.301),null);
});
test('blade E shares the same art but retains its full cast and faces the aimed side', () => {
  const {anim,p}=fighter(true);
  anim.ingest({...p,attackSerial:1,attackAngle:0},1);
  const ability={...p,attackSerial:2,castSerial:1,castKey:'blade_auto_attack',castAngle:Math.PI};
  anim.ingest(ability,1.05);
  const auto={...ability,attackSerial:3,attackAngle:0};
  assert.deepEqual(anim.ingest(auto,1.25),{key:'blade_auto_attack',source:'cast',angle:Math.PI,elapsedMs:200});
  assert.equal(anim.sample(p,1.45).elapsedMs,400);
  assert.equal(anim.sample(p,1.5),null);
  assert.equal(anim.ingest({...auto,attackSerial:4},1.51).angle,0);
});