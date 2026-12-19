// Rebuild the three integration files from the frozen 2.1.0 input, never from an external directory.
import fs from 'node:fs';
function edit(path,entries) {
 let data=fs.readFileSync('备份-修改前/app/'+path,'utf8');
 for(const [key,replacement] of entries){
   if(!data.includes(key)||data.split(key).length!==2)throw Error('unexpected source: '+key.slice(0,85));
   data=data.replace(key,()=>replacement);
 }
 fs.writeFileSync('app/'+path,data);
}
edit('game.js',[
 ["import {resolveBodies", "import {focus,fired,beat,advanceBeats,cycle,touch} from './enemy-beats.js';\nimport {resolveBodies"],
 ["g.enemies.push(e); g.stats.spawned++","focus(g,e,Infinity);g.enemies.push(e); g.stats.spawned++"],
 ["e.phase++;\n  e.attackCd = cooldown(big", "e.phase++;\n  fired(g,e,cycle[e.phase%5]);\n  e.attackCd = cooldown(big"],
 ["if (!target) {\n      e.charge=null;", "if (!target) {\n      focus(g,e,Infinity);\n      e.charge=null;"],
 ["e.angle = Math.atan2(dy, dx);\n    if(e.comboPartner","e.angle = Math.atan2(dy, dx);\n    focus(g,e,distance);\n    if(e.comboPartner"],
 ["effect(g, 'summon', e.x, e.y, 75, .8);e.attackCd=cooldown(9);\n      }","effect(g, 'summon', e.x, e.y, 75, .8);e.attackCd=cooldown(9);\n      }\n      if(!boss&&e.attackCd>0)fired(g,e,e.style||e.kind);"],
 ["if (!p.dead && dist2(e, p) < (e.radius + 16) ** 2) hurtPlayer(g, p, e.damage,0,e.season);", "if (!p.dead && dist2(e, p) < (e.radius + 16) ** 2) {touch(g,e);hurtPlayer(g, p, e.damage,0,e.season);}"],
 ["  resolveBodies(g);\n  updatePickups", "  resolveBodies(g);\n  advanceBeats(g,dt);\n  updatePickups"],
 ["enemies: g.enemies.map(e => ({ id: e.id, airborne:", "enemies: g.enemies.map(e => ({ id: e.id, beat:beat(e), airborne:"],
 ["entries.push({kind,season:e.season,name:e.name,radius:e.radius,style:e.style", "entries.push({kind,featuredId:e.featuredId,encounterId:e.encounterId,season:e.season,name:e.name,radius:e.radius,style:e.style"]
]);
edit('public/sprite-art.js',[
 ["import {enemyMotion}", "import {paintEnemy} from './enemy-poses.js';\nimport {enemyMotion}"],
 [" const type=monsterArchetype(e.kind),motion=", " if(paintEnemy(ctx,e,monsters,monsterSpriteKey(e,0),enemyVisualHeight(e),reducedMotion))return true;\n const type=monsterArchetype(e.kind),motion="]
]);
edit('public/app.js',[
 ["const e=ghost.enemy,ease=1-(1-k)**2;ctx.save();ctx.globalAlpha=1-ease;ctx.translate(e.x,e.y);ctx.scale(1+ease*.25,1-ease*.75);ctx.translate(-e.x,-e.y);drawEnemy(e,0,0,true);", "const e=ghost.enemy;ctx.save();ctx.globalAlpha=1-k*k;drawEnemy({...e,beat:['exit',Math.floor(k*4),'',e.beat?.[3]||1]},0,0,true);"],
 ["const grow=reducedMotion?1:spawnScale(now-born);", "const grow=reducedMotion||e.beat?1:spawnScale(now-born);"],
 ["bob=Math.sin(t*(e.kind==='fast'?13:7)+e.x)*Math.min(3,r*.12);", "bob=e.beat?0:Math.sin(t*(e.kind==='fast'?13:7)+e.x)*Math.min(3,r*.12);"],
 ["ctx.scale(1+hit.squash,1-hit.squash);", "if(!e.beat)ctx.scale(1+hit.squash,1-hit.squash);"]
]);
