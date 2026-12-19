import {inCamp,inSanctuary,regionAt,playerArena,constrainActor} from './public/world.js';
import {incoming} from './campaign.js';
// Server-authoritative companion simulation. Pets use their owner's damage scaling.
export const PET_RULES = Object.freeze({revive:30,maxLevel:5,maxSpirits:3,spiritBoost:1.5,dragon:{hp:260,damage:36,cooldown:.525,range:310},dog:{hp:180,damage:21,cooldown:.36,range:48},spirit:{hp:162,damage:17,cooldown:.425,range:280}});
const distance=(a,b)=>Math.hypot(a.x-b.x,a.y-b.y);
// Single pass preserves stable-sort tie order without allocating/sorting a list
// for every companion on every tick. Keep the original distance calculation.
function nearestPetEnemy(g,owner,pet){
 let target=null,best=Infinity;
 for(const enemy of g.enemies){
  if(enemy.hp<=0||distance(enemy,owner)>=650)continue;
  const d=distance(enemy,pet);if(d<best){best=d;target=enemy;}
 }
 return target;
}
export function syncPets(g,p){
 if(p.petLevels.spirit)p.spiritCount=Math.min(PET_RULES.maxSpirits,Math.max(1,p.spiritCount||0));
 const owned=new Map(g.pets.filter(a=>a.ownerId===p.id).map(a=>[`${a.kind}-${a.index}`,a]));
 for(const [kind,level] of Object.entries(p.petLevels)){
  if(!level)continue;
  const count=kind==='spirit'?Math.min(PET_RULES.maxSpirits,Math.max(1,p.spiritCount||0)):kind==='dog'?level:1,base=PET_RULES[kind];
  for(let i=0;i<count;i++){
   let pet=owned.get(`${kind}-${i}`);
   const boosted=(p.petBuffUntil||0)>g.elapsed;
   const hp=(kind==='spirit'?p.maxHp*1.35:base.hp*(kind==='dragon'?1+(level-1)*.35:1+(level-1)*.12))*(boosted?PET_RULES.spiritBoost:1);
   if(!pet){pet={id:`pet-${p.id}-${kind}-${i}`,ownerId:p.id,kind,index:i,x:p.x+Math.cos(i*2.4)*50,y:p.y+Math.sin(i*2.4)*50,hp,maxHp:hp,level,cooldown:.15,reviveLeft:0,hurtCd:0,angle:0};constrainActor(pet,playerArena(g.time,g.rules?.duration),17);g.pets.push(pet);}
   // Preserve health fraction when a temporary buff ends; no heal exploit from reapplying it.
   if(pet.maxHp!==hp){pet.hp=pet.hp/pet.maxHp*hp;pet.maxHp=hp;}
   pet.level=level;pet.radius=kind==='dragon'?16+(level-1)*4:kind==='dog'?15:17;
   constrainActor(pet,playerArena(g.time,g.rules?.duration),pet.radius);
   pet.boosted=boosted;
  }
 }
}
export function hurtPet(g,pet,amount,season=regionAt(pet.x,pet.y).id){
 if(pet.reviveLeft>0||pet.hp<=0||pet.hurtCd>0)return;
 const owner=g.players.find(p=>p.id===pet.ownerId);
 if(inSanctuary(pet)||owner&&inSanctuary(owner))return;
 if(owner)amount*=incoming(owner,season);
 if(pet.kind==='spirit'&&owner?.shieldTime>0&&owner.shield>0){const absorb=Math.min(amount,owner.shield);owner.shield-=absorb;amount-=absorb;}
 pet.hp=Math.max(0,pet.hp-amount);pet.hurtCd=.6;
 if(pet.hp<=0){pet.reviveLeft=PET_RULES.revive;pet.boosted=false;}
}
export function windAbility(g,p,slot,hooks){
 if(slot==='utility'){
  if((p.spiritCount||0)>=PET_RULES.maxSpirits)return false;
  // Count and level are separate: more summons never increase each spirit's damage.
  p.spiritCount=Math.min(PET_RULES.maxSpirits,Math.max(p.spiritCount||0,p.petLevels.spirit?1:0)+1);
  p.petLevels.spirit=1;syncPets(g,p);
 }else if(slot==='secondary'){
  if(!g.pets.some(a=>a.ownerId===p.id))return false;
  p.petBuffUntil=g.elapsed+10;syncPets(g,p);
  for(const pet of g.pets)if(pet.ownerId===p.id){if(pet.hp<=0||pet.reviveLeft>0){pet.reviveLeft=0;pet.hp=pet.maxHp;pet.x=p.x+Math.cos(pet.index*2.4)*50;pet.y=p.y+Math.sin(pet.index*2.4)*50;pet.hurtCd=1;pet.cooldown=.15;}else pet.hp=Math.min(pet.maxHp,pet.hp+100+(p.characterPath==='renewal'?p.pathLevel*25:0));constrainActor(pet,playerArena(g.time,g.rules?.duration),pet.radius||17);}
 }else{
  for(const pet of g.pets)if(pet.ownerId===p.id&&pet.hp>0){pet.x=p.x+Math.cos(pet.index*2)*42;pet.y=p.y+Math.sin(pet.index*2)*42;constrainActor(pet,playerArena(g.time,g.rules?.duration),pet.radius||17);pet.cooldown=0;}
  for(const e of g.enemies)if(e.hp>0&&distance(e,p)<155+e.radius){hooks.hurtEnemy(g,e,23.4*p.power*(p.equipment.includes('emberCore')?1.25:1),p,'windRecall');hooks.interruptOrdinary(g,e,.4);if(!['mini','boss'].includes(e.kind)){const d=distance(e,p)||1;e.x+=(e.x-p.x)/d*65;e.y+=(e.y-p.y)/d*65;}}
 }
 const recallTtl=slot==='primary'?.6:.64;
 hooks.effect(g,'windRecall',p.x,p.y,155,recallTtl,{ownerId:p.id,slot});return true;
}
export function updatePets(g,dt,hooks){
 for(const p of g.players)syncPets(g,p);
 for(const pet of g.pets){
  const owner=g.players.find(p=>p.id===pet.ownerId);if(!owner)continue;
  pet.hurtCd=Math.max(0,pet.hurtCd-dt);pet.cooldown-=dt;
  if(pet.reviveLeft>0){pet.reviveLeft=Math.max(0,pet.reviveLeft-dt);if(pet.reviveLeft===0){pet.hp=pet.maxHp;pet.x=owner.x+40;pet.y=owner.y+40;constrainActor(pet,playerArena(g.time,g.rules?.duration),pet.radius||17);pet.hurtCd=1;hooks.effect(g,'heal',pet.x,pet.y,35,.5);}else constrainActor(pet,playerArena(g.time,g.rules?.duration),pet.radius||17);continue;}
  if(owner.dead)continue;
  hooks.gardenPetCombo?.(g,pet,owner);
  if(pet.kind==='spirit')pet.hp=Math.min(pet.maxHp,pet.hp+owner.regen*dt);
  const base=PET_RULES[pet.kind],range=base.range+(pet.kind==='dragon'?(pet.level-1)*15:0);
  const corpse=g.players.find(p=>p.dead&&p.id!==owner.id&&p.id===owner.targetId);
  const target=inSanctuary(owner)?null:corpse||nearestPetEnemy(g,owner,pet);
  const follow={x:owner.x+Math.cos(pet.index*2+g.elapsed*.3)*55,y:owner.y+Math.sin(pet.index*2+g.elapsed*.3)*55};
  const goal=target||follow,d=distance(goal,pet);pet.angle=Math.atan2(goal.y-pet.y,goal.x-pet.x);
  if(distance(pet,owner)>850){pet.x=follow.x;pet.y=follow.y;}
  else if(d>(target?range*.8:20)){const speed=pet.kind==='dog'?285:245;pet.x+=Math.cos(pet.angle)*Math.min(d,speed*dt);pet.y+=Math.sin(pet.angle)*Math.min(d,speed*dt);}
  constrainActor(pet,playerArena(g.time,g.rules?.duration),pet.radius||17);
  if(target&&d<range+(target.radius||22)&&pet.cooldown<=0){
   pet.cooldown=base.cooldown*((owner.petHasteUntil||0)>g.elapsed?.75:1);const damage=base.damage*(pet.kind==='dragon'?1+(pet.level-1)*.38:1+(pet.level-1)*.12)*owner.power*(pet.boosted?1.5:1)*(owner.characterPath==='tempest'?1+owner.pathLevel*.1:1);
   hooks.hurtEnemy(g,target,damage,owner,'pet');
   hooks.shadowPetCombo?.(g,pet,target,owner);
   if(pet.kind==='dragon')for(const e of g.enemies)if(e!==target&&e.hp>0&&distance(e,target)<45+pet.level*8)hooks.hurtEnemy(g,e,damage*.45,owner,'pet');
   hooks.effect(g,pet.kind==='dragon'?'petFlame':pet.kind==='dog'?'petBite':'petWind',pet.x,pet.y,18,.25,{x2:target.x,y2:target.y});
  }
 }
}
