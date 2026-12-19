// node --test tests/hero-motion.mjs
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { createGame, setInput, tick, snapshot, activateAbility } from '../source/app/game.js';
import { createHeroAnimationState, drawHeroSprite, heroPose, castPhase } from '../source/app/public/presentation.js';

const roles = ['shade', 'blade', 'bloom', 'gale'];
const height = { shade: 199, blade: 194, bloom: 198, gale: 206 };
const TAU = 2 * Math.PI;
const moving = (character, x = 1, y = 0) => Object.freeze({
  id: 'hero', character, facingX: x, facingY: y, moving: true, attackSerial: 0, castSerial: 0,
});

// Record the final image transforms, including the lower-body shear. No DOM or asset loader required.
function render(p, phase, time = 1, options = {}, blend = 1) {
  const stack = [], calls = [];
  let matrix = [1, 0, 0, 1, 0, 0];
  const ctx = {
    save() { stack.push(matrix); }, restore() { matrix = stack.pop(); },
    transform(a,b,c,d,e,f) {
      const [x,y,u,v,i,j] = matrix;
      matrix = [x*a+u*b, y*a+v*b, x*c+u*d, y*c+v*d, i+x*e+u*f, j+y*e+v*f];
    },
    scale(x,y) { this.transform(x,0,0,y,0,0); },
    translate(x,y) { this.transform(1,0,0,1,x,y); },
    rotate(t) { this.transform(Math.cos(t),Math.sin(t),-Math.sin(t),Math.cos(t),0,0); },
    drawImage({src},sx,sy,sw,sh,dx,dy,dw,dh) {
      calls.push({src, matrix, sx,sy,sw,sh,dx,dy,dw,dh});
    },
  };
  const base = '/flow12/' + p.character + '/';
  const frame = { image:{src:base+'walk'+Math.floor(phase/TAU%1*6)+'.png'}, crop:[0,0,256,256],
    facing:'right', anchor:{x:128,y:242}, height:height[p.character] };
  drawHeroSprite(ctx,{src:base+'idle.png'},[50,40,120,200],p,Object.freeze({phase,blend}),time,
    {actionFrame:frame, performanceMode:true, ...options});
  assert.equal(stack.length,0);
  assert.ok(calls.length && calls.every(call => call.matrix.every(Number.isFinite)));
  return calls;
}

function contact(call, x) {
  const [a,b,c,d,e,f] = call.matrix;
  const u=call.dx+(x-call.sx)*call.dw/call.sw, v=call.dy+(242-call.sy)*call.dh/call.sh;
  return [a*u+c*v+e,b*u+d*v+f];
}

test('a left-facing flower ability supersedes a previous right-facing flower shot', () => {
  const g = createGame({seed:1219,players:[{id:'hero',character:'bloom'}]});
  const anim = createHeroAnimationState();
  setInput(g,'hero',{x:-1,y:0});
  tick(g,1/30);
  const p = snapshot(g).players[0];
  anim.ingest(p,0);
  anim.ingest({...p,attackSerial:1,attackSound:'flower',attackAngle:0},.1);
  assert.ok(activateAbility(g,'hero','primary'));
  const q = snapshot(g).players[0];
  assert.equal(q.castSerial,p.castSerial);
  const ability = Object.freeze({...q,attackSerial:2});
  const clip = anim.ingest(ability,.2);
  assert.equal(clip.source,'cast');
  assert.equal(clip.elapsedMs,0);
  assert.ok(Math.cos(clip.angle)<-.99);
  assert.equal(anim.ingest({...ability,attackSerial:3,attackSound:'flower'},.3).source,'cast');
  assert.equal(anim.sample(ability,.71),null);
});

test('primary casts lock the launch side through a reversal and release on schedule', () => {
  for (const role of roles) {
    const g=createGame({seed:1219,players:[{id:'hero',character:role}]});
    const anim=createHeroAnimationState();
    setInput(g,'hero',{x:-1,y:0});
    tick(g,1/30);
    anim.ingest(snapshot(g).players[0],0);
    assert.ok(activateAbility(g,'hero','primary'));
    const p=Object.freeze(snapshot(g).players[0]), clip=anim.ingest(p,.1);
    assert.ok(Math.cos(clip.angle)<-.99,role);
    const reverse={...p,facingX:1};
    assert.equal(anim.ingest(reverse,.3).angle,clip.angle);
    assert.equal(anim.sample(reverse,.76),null);
    assert.ok(render(reverse,.3,.76).at(-1).matrix[0]>0);
  }
});

test('a blade basic attack or a chase is not a spell release', () => {
  for (const action of ['blade','blade-chase']) {
    const p={...moving('blade'),action,attackSound:'blade',actionTime:.35};
    assert.equal(castPhase(p).release,0);
  }
  assert.ok(castPhase({action:'blade',actionTime:.35,attackSound:'ability-blade'}).release>.9);
});

test('the support foot follows the ground horizontally and takes a shorter step in depth', () => {
  const feet={shade:[175,123,64],blade:[174,116,67],bloom:[168,116,71],gale:[168,114,60]};
  for(const role of roles) for(const [x,y] of [[1,0],[-1,0],[0,1],[0,-1],[.6,-.8]]) {
    const p=moving(role,x,y);
    const points=[.12,.45,.8].map((u,i)=>{
      const [dx,dy]=contact(render(p,u*Math.PI)[0],feet[role][i]);
      return {x:dx+42.5*u*x,y:dy};
    });
    assert.ok(Math.max(...points.map(q=>q.x))-Math.min(...points.map(q=>q.x))<.15,role+' '+x);
    if(y) assert.ok((points[0].y-points[2].y)*Math.sign(y)>2,role+' '+y);
  }
});

test('a stop releases the frozen running leg before blend finishes decaying', () => {
  for(const role of roles) {
    const p=Object.freeze({...moving(role),moving:false});
    const rest=render(p,.05,1,{},.27);
    assert.ok(rest[0].src.endsWith('/idle.png'));
    assert.ok(render(moving(role),.05,1,{},.27)[0].src.endsWith('/walk0.png'));
    assert.equal(render(p,.05,1,{reducedMotion:true},.8).length,1);
  }
});

test('the vertical axis preserves the previous side, the next deliberate turn is immediate and repeatable', () => {
  for(const role of roles) {
    const anim=createHeroAnimationState(), left=moving(role,-1), vertical=moving(role,0,1), right=moving(role);
    anim.ingest(left,0);
    anim.ingest(vertical,.2);
    assert.ok(render(vertical,.5,.2).at(-1).matrix[0]<0);
    anim.ingest(right,.3);
    const turn=render(right,.5,.3);
    assert.ok(turn.at(-1).matrix[0]>0);
    assert.deepEqual(render(right,.5,.3),turn);
    assert.notDeepEqual(turn,render(moving(role),.5,.3));
    assert.deepEqual(render(right,.5,.5),render(moving(role),.5,.5));
    anim.reset();
    const fresh=moving(role,0,1);
    anim.ingest(fresh,.6);
    assert.ok(render(fresh,.5,.6).at(-1).matrix[0]>0);
    assert.deepEqual(heroPose(fresh,{phase:1,blend:1},.6,{reducedMotion:true}),
      {bob:0,rotation:0,scaleX:1,scaleY:1,recoil:0,lean:0,lift:0,trail:false});
  }
});


test('a blade swing behind the runner does not reverse the feet for one server tick', () => {
  const anim=createHeroAnimationState();
  const forward={...moving('blade'),x:110,y:100};
  const strike=Object.freeze({...forward, x:118, facingX:-1, attackSound:'blade', attackSerial:1, attackAngle:Math.PI});
  anim.ingest(forward,0);
  assert.equal(anim.ingest(strike,.04).angle,Math.PI);
  const [legs,torso]=render(strike,.55,.04,{overrideFacingX:-1});
  assert.ok(legs.matrix[0]>0 && torso.matrix[0]<0);
  const next={...strike,x:126,facingX:1};
  anim.ingest(next,.08);
  assert.deepEqual(render(next,.55,.08),render({...next},.55,.08));
});

test('counter rollback and player removal clear turn history and active clips', () => {
  const state=createHeroAnimationState(), p=moving('gale',-1);
  state.ingest(p,0);
  assert.equal(state.ingest({...p,castSerial:1,castKey:'gale_cast'},.1).key,'gale_cast');
  const fresh=moving('gale',0,1);
  assert.equal(state.ingest(fresh,.2),null);
  assert.ok(render(fresh,.4,.2).at(-1).matrix[0]>0);
  state.ingest(p,.4);
  state.retain([]);
  const vertical=moving('gale',0,1);
  state.ingest(vertical,.5);
  assert.ok(render(vertical,.4,.5).at(-1).matrix[0]>0);
});

test('dash, reduced motion and unrelated art do not get a lower-body transform', () => {
  const p=moving('shade');
  const dash=render({...p,dashTime:.15,dashX:1,dashY:0},.3);
  assert.ok(dash.every(call=>call.sy===0||call.src.endsWith('idle.png')));
  const reduced=render(p,.3,1,{reducedMotion:true});
  assert.equal(reduced.length,1);
  assert.deepEqual(reduced[0].matrix,[1,0,0,1,0,11]);
  const frame={image:{src:'/other/walk0.png'},crop:[4,8,128,128],anchor:{x:64,y:100},height:120};
  const legacy=render(p,.3,1,{actionFrame:frame});
  assert.equal(legacy.length,1);
  assert.equal(legacy[0].sx,4);
});
