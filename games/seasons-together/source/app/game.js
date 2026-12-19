import {bodyRadius,resolveBodies,moveAgainstObstacles,segmentBlockedByObstacle,obstaclesNear} from './public/collision.js';
import {PET_RULES,syncPets,hurtPet,windAbility,updatePets} from './pets.js';
import {equipment,encounters,characters,petBranches} from './content.js';
import {WORLD,CAMP,REGIONS,regionAt,mixedSeason,inCamp,inSanctuary,playerArena,constrainPlayer,constrainActor} from './public/world.js';
import {SLOTS,CAMP_RULES,PERMANENT_RULES,STAR_COSTS,merchantItems,gearStats,syncCompanionGear,affinity,outgoing,incoming,awardGold,money,enemyGrowth,enemyRadiusForTier,refreshEnemyGrowth} from './campaign.js';
// Authoritative, deterministic-friendly simulation. All durations are active seconds.
export const RUN_PRESETS = Object.freeze({
  standard: Object.freeze({
    id: 'standard',
    name: '标准模式',
    duration: 720,
    miniAt: 75,
    bossInterval: 75,
    bossCount: 8,
    fieldBossInterval: 60,
    bossCap: 2,
    nightmareBossCap: 3,
    xpMul: 1,
    bossHpMul: 1,
    choicesLockMs: 450,
    startLevel: 1,
    spawnOutsideCamp: false,
    persistProgress: true,
    shopUnlimited: false,
  }),
  stage: Object.freeze({
    id: 'stage',
    name: '舞台演示 · 3 分 30 秒',
    duration: 210,
    miniAt: 28,
    bossInterval: 45,
    bossCount: 4,
    fieldBossInterval: 0,
    bossCap: 2,
    nightmareBossCap: 2,
    xpMul: 2.2,
    bossHpMul: 0.55,
    choicesLockMs: 150,
    startLevel: 2,
    spawnOutsideCamp: true,
    persistProgress: false,
    shopUnlimited: true,
  }),
});
export const RUN_RULES = RUN_PRESETS.standard;
const MAX_ENEMIES = 240;
const MAX_PROJECTILES = 420;
const MAX_PICKUPS = 180;
const MAX_EFFECTS = 160;
const TAU = Math.PI * 2;
const cooldown = seconds => seconds / 2;
export const EXPLORATION_SITES=Object.freeze([
 {id:'spring-tablet',season:'spring',name:'春芽古碑',x:1780,y:1230,reward:90},
 {id:'summer-tablet',season:'summer',name:'流萤望台',x:3020,y:1230,reward:90},
 {id:'autumn-tablet',season:'autumn',name:'金叶祭石',x:3020,y:1970,reward:90},
 {id:'winter-tablet',season:'winter',name:'冰镜星碑',x:1780,y:1970,reward:90},
]);
const DIFFICULTIES = {
  beginner: { id: 'beginner', name: '简单', description: '小规模敌群 · 古碑冷却1.5分钟', hp: .8, damage: .62, spawn: .65, enemyCap:64, spawnBurst:3, monumentCooldown:cooldown(180), reward: .9 },
  normal: { id: 'normal', name: '普通', description: '中等敌潮 · 古碑冷却1分15秒', hp: 1, damage: 1, spawn: 1, enemyCap:112, spawnBurst:5, monumentCooldown:cooldown(150), reward: 1 },
  hard: { id: 'hard', name: '困难', description: '大规模敌潮 · 古碑冷却1分钟', hp: 1.26, damage: 1.35, spawn: 1.48, enemyCap:176, spawnBurst:9, monumentCooldown:cooldown(120), reward: 1.3 },
  nightmare: {id:'nightmare',name:'绝境',description:'全屏敌潮 · 古碑冷却45秒 · 240只上限',hp:1.65,damage:1.75,spawn:2.25,enemyCap:MAX_ENEMIES,spawnBurst:16,monumentCooldown:cooldown(90),reward:1.65},
};
const SKILLS = [
  {id:'flower',name:'绽放之花',icon:'✿',character:'bloom',description:'在敌人脚下种花，持续8秒，每0.5秒造成范围伤害；基础最多留场1朵。',branches:[{id:'expanse',name:'繁花盛放',description:'3/4/5级花朵半径提升至160/210/260，扩大持续伤害范围。'},{id:'garden',name:'四重花庭',description:'花朵持续10秒，3/4/5级最多同时留场2/3/4朵；各自持续造成伤害。'}]},
  {id:'shadowOrb',name:'穿影箭',icon:'🏹',character:'shade',description:'自动拉弓射出穿影箭，速度720（基础移速的3.1倍），留场4秒并无限穿透；每枚箭在同一趟飞行中只命中每个敌人一次。',branches:[{id:'dense',name:'凝影',description:'穿影箭伤害提高50%、箭矢判定半径增加12，仍可无限穿透并留场4秒。'},{id:'echo',name:'往返残影',description:'箭飞出360距离后折回主人身边，再按当前瞄准方向射出；3/4/5级持续6/8/10秒、最多往返2/3/4次。'}]},
  {id:'bat',name:'蝠群',icon:'♠',character:'gale',description:'风伴基础攻击：释放自动追踪敌人的蝙蝠，持续3秒、无限穿透，随等级增加数量和伤害。',branches:[{id:'swarm',name:'群袭',description:'额外释放2只蝙蝠，追击密集敌群。'},{id:'fang',name:'利齿',description:'蝙蝠伤害提高20%，保留无限穿透。'},{id:'enduring',name:'长夜蝠群',description:'3/4/5级蝙蝠持续8/14/20秒，命中后继续追击，同一蝙蝠每秒可再次伤害同一敌人。'}]},
  {id:'blade',name:'横刀',icon:'刃',character:'blade',description:'点击锁定敌人后自动贴近，挥刀横扫近身敌群；基础挥刀伤害提高约15%。',branches:[{id:'edge',name:'长锋',description:'攻击范围扩大35，伤害提高25%。'},{id:'tempo',name:'连斩',description:'攻击间隔缩短25%，更快处理贴身敌潮。'}]},
  { id: 'star', name: '追星弹', icon: '✦', description: '自动向附近敌人发射星芒，稳定的远程输出。', branches: [{ id: 'comet', name: '彗星', description: '星芒穿透敌人，伤害提高 35%。' }, { id: 'seeker', name: '流星群', description: '增加两枚追踪星芒，擅长清理散兵。' }] },
  { id: 'wind', name: '风刃', icon: '〰', description: '向敌人挥出贯穿风刃，切开密集敌群。', branches: [{ id: 'gale', name: '长风', description: '射程与伤害大幅提升，贯穿更多敌人。' }, { id: 'tempest', name: '回旋', description: '同时向四周发射风刃，保护撤退路线。' }] },
  { id: 'orbit', name: '环刃', icon: '◈', description: '旋转的刃片环绕角色，持续抵御近敌。', branches: [{ id: 'guardian', name: '守护', description: '增加两枚环刃，受到伤害减少 15%。' }, { id: 'reaper', name: '收割', description: '环绕范围扩大，伤害提高 65%。' }] },
  { id: 'moon', name: '月印', icon: '☾', description: '在敌群落下月印，短暂蓄力后造成范围伤害。', branches: [{ id: 'lunar', name: '满月', description: '同时落下两枚更大的月印。' }, { id: 'eclipse', name: '月蚀', description: '月印造成双倍伤害，对低血量敌人更致命。' }] },
  { id: 'lightning', name: '雷链', icon: 'ϟ', description: '闪电在邻近敌人之间跳跃，无需瞄准。', branches: [{ id: 'thunder', name: '惊雷', description: '雷击伤害提高 75%，首个目标承受额外雷击。' }, { id: 'storm', name: '雷网', description: '增加四次传导，并短暂定住普通敌人。' }] },
  { id: 'frost', name: '霜域', icon: '❄', description: '在前方展开冰霜领域，减速并持续伤害敌人。', branches: [{ id: 'glacier', name: '冰川', description: '领域更大、更持久，并冻结普通敌人。' }, { id: 'winter', name: '凛冬', description: '冰霜伤害提高 90%，敌人受到额外伤害。' }] },
];
const SEASONS = [
  { id: 'spring', name: '春', stages: ['芽语林径', '花雨幽庭', '青苔遗迹', '古樱之心'], description: '花雨林径尽头是荆棘花庭，守关Boss：古樱守望者。', mini: '菌冠之王', boss: '古樱守望者', mob: ['苔团', '刺芽', '树根卫士', '花孢灵'] },
  { id: 'summer', name: '夏', stages: ['流萤浅滩', '烈日沙洲', '熔火神庙', '赤焰王座'], description: '浅滩沙洲一路烧到熔火神庙，守关Boss：赤焰炎龙。', mini: '熔岩巨螯', boss: '赤焰炎龙', mob: ['炭团', '火蜥', '熔岩卫士', '余烬灵'] },
  { id: 'autumn', name: '秋', stages: ['金叶旧路', '南瓜夜市', '暮色墓园', '丰收祭坛'], description: '金叶旧路通向丰收祭坛，守关Boss：枯林鹿王。', mini: '南瓜稻草骑士', boss: '枯林鹿王', mob: ['菇怪', '枯叶蝠', '南瓜卫士', '乌鸦灵'] },
  { id: 'winter', name: '冬', stages: ['初雪松林', '冰镜湖畔', '长夜古堡', '永冬之巅'], description: '松林、冰湖、古堡，一路打到永冬之巅，守关Boss：永冬之王。', mini: '冰晶巨狼', boss: '永冬之王', mob: ['雪团', '霜狼', '冰晶卫士', '雪铃灵'] },
];
export const catalog = {
  runRules: RUN_RULES,
  regions:REGIONS,camp:CAMP,merchantItems,slots:SLOTS,campRules:CAMP_RULES,permanentRules:PERMANENT_RULES,starCosts:STAR_COSTS,encounters,explorationSites:EXPLORATION_SITES,
  equipment,
  petBranches,petRules:PET_RULES,
  characters,
  combos:[
    {id:'windShadow',name:'风影追猎',trigger:'影猎标记 → 风伴宠物命中',description:'引爆影印，120范围造成28×伤害倍率的追击伤害；风伴宠物攻击间隔缩短25%，持续4秒。联动冷却5秒。'},
    {id:'windBloom',name:'花风共生',trigger:'花医展开花庭 → 风伴宠物进入',description:'花庭周围210范围内队友治疗12、获得3秒18点护盾；风伴存活宠物治疗18。联动冷却6秒。'},
    {id:'bloomEcho',name:'花影共鸣',trigger:'影猎标记 → 花医命中',description:'引爆影印，花瓣冲击击退周围普通敌人，并打断冲锋。'},
    {id:'corridor',name:'花影回廊',trigger:'花庭展开 → 影猎折影步穿过花庭',description:'留下连接两人的花影路径，清除路径上的敌弹并缠住敌人，形成撤退和救援通道。'},
    {id:'shatter',name:'霜雷共振',trigger:'一人霜域命中 → 另一人雷链接力',description:'霜印碎裂为环形冲击，短暂冻结周围普通敌人。同一玩家的技能不会触发双人共振。'}
  ],
  stages: [{id:0,name:'四季交汇之地',season:'spring',seasonName:'四季',description:'左上春、右上夏、右下秋、左下冬；中央营地锻造属性，再出发挑战四季。',encounter:'全部16种专属怪、9种普通怪、激光怪和毒液怪共同登场。',roster:[...new Set(encounters.flatMap(e=>e.roster))],featured:{name:'四季全部专属怪'},miniBoss:'01:15起每75秒新增1只',boss:'10:00第8只登场 · 12:00结算',duration:RUN_RULES.duration}],
  difficulties: Object.values(DIFFICULTIES).map(({ id, name, description }) => ({ id, name, description })),
  skills: SKILLS,
};
const clamp = (n, min, max) => Math.max(min, Math.min(max, n));
const finite = (n, fallback = 0) => Number.isFinite(n) ? n : fallback;
const dist2 = (a, b) => (a.x - b.x) ** 2 + (a.y - b.y) ** 2;
const round = n => Math.round(n);
const skillDef = id => SKILLS.find(s => s.id === id);
const enemyCap = g => Math.min(MAX_ENEMIES,DIFFICULTIES[g.difficulty]?.enemyCap||MAX_ENEMIES);
function random(g) {
  let n = g.randomState += 0x6D2B79F5;
  n = Math.imul(n ^ n >>> 15, n | 1);
  n ^= n + Math.imul(n ^ n >>> 7, n | 61);
  return ((n ^ n >>> 14) >>> 0) / 4294967296;
}
function id(g, prefix) { return `${prefix}${++g.sequence}`; }
function effect(g, kind, x, y, radius = 30, ttl = .3, extra = {}) {
  // Cosmetic bursts may be culled; gameplay warnings must survive until their attacks resolve.
  if(g.effects.length>=MAX_EFFECTS){
    const expendable=g.effects.findIndex(e=>!['telegraph','slamWarning','waveWarning','enemyLink','signal','decoy'].includes(e.kind));
    if(expendable>=0)g.effects.splice(expendable,1);
    else if(!['telegraph','slamWarning','waveWarning','enemyLink','signal','decoy'].includes(kind))return;
  }
  const fx = { id: id(g, 'v'), kind, x, y, radius, ttl, maxTtl: ttl, ...extra };
  g.effects.push(fx);
  return fx;
}
function humans(g) {
  const list = g.players.filter(p => !p.isBot);
  return list.length ? list : g.players;
}
function gameArena(g) {
  return playerArena(g.time,g.rules?.duration || RUN_RULES.duration);
}
function living(g) { return g.players.filter(p => !p.dead); }
function activeAdventurers(g) { return living(g).filter(p => !inSanctuary(p)); }
function livingBosses(g) { return g.enemies.filter(e => e.hp > 0 && (e.kind === 'mini' || e.kind === 'boss')); }
function bossCap(g) { return g.difficulty === 'nightmare' ? (g.rules?.nightmareBossCap ?? RUN_RULES.nightmareBossCap) : (g.rules?.bossCap ?? RUN_RULES.bossCap); }
function guardianActive(g, siteId) {
  return g.enemies.some(e => e.hp > 0 && e.monumentSiteId === siteId) || g.waitingBosses.some(e => e.monumentSiteId === siteId);
}
// Pause an optional fight without passing through death, loot or spawn accounting.
// A player-triggered guardian takes precedence over a random field encounter.
function pauseSideBoss(g, boss) {
  g.enemies.splice(g.enemies.indexOf(boss), 1);
  g.waitingBosses.unshift(boss);
  boss.charge = null;
  boss.airborneUntil = boss.castingUntil = boss.spriteAttackUntil = 0;
  g.hazards = g.hazards.filter(h => h.sourceId !== boss.id);
  g.zones = g.zones.filter(z => z.sourceId !== boss.id);
  g.effects = g.effects.filter(fx => fx.sourceId !== boss.id);
  g.projectiles = g.projectiles.filter(b => b.sourceId !== boss.id);
}
function resumeSideBoss(g) {
  const boss = g.waitingBosses[0];
  refreshEnemyGrowth(g, boss);
  const site = EXPLORATION_SITES.find(s => s.id === boss.monumentSiteId);
  const point = site ? monumentGuardianPoint(g, site) : centralBossPoint(g, boss.radius);
  if (!point || !makeEnemyRoom(g, true)) return false;
  g.waitingBosses.shift();
  boss.x = boss.homeX = point.x;
  boss.y = boss.homeY = point.y;
  boss.attackCd = Math.max(boss.attackCd, cooldown(2.3));
  g.enemies.push(boss);
  g.stats.maxEnemies = Math.max(g.stats.maxEnemies, g.enemies.length);
  effect(g, 'spawn', boss.x, boss.y, boss.radius * 2, 1.4);
  setNotice(g, boss.bossName + ' 已返回，继续挑战', 4, 1);
  return true;
}
function keepEnemyOutsideCamp(e){
  const clearance=CAMP.wardRadius+(e.radius||16),dx=e.x-CAMP.x,dy=e.y-CAMP.y,d=Math.hypot(dx,dy);
  if(d<clearance){const angle=d?Math.atan2(dy,dx):0;e.x=CAMP.x+Math.cos(angle)*clearance;e.y=CAMP.y+Math.sin(angle)*clearance;}
}
function centralBossPoint(g, radius = 48) {
  const arena=gameArena(g),minRadius=CAMP.radius+radius+24,cx=CAMP.x,cy=CAMP.y,inset=radius+24;
  for(let attempt=0;attempt<512;attempt++){
    const angle=random(g)*TAU,c=Math.cos(angle),s=Math.sin(angle);
    const maxRadius=Math.min(1050,(cx-arena.left-inset)/Math.max(1e-6,Math.abs(c)),(arena.right-cx-inset)/Math.max(1e-6,Math.abs(c)),(cy-arena.top-inset)/Math.max(1e-6,Math.abs(s)),(arena.bottom-cy-inset)/Math.max(1e-6,Math.abs(s)));
    if(maxRadius<minRadius)continue;
    const r=minRadius+random(g)*(maxRadius-minRadius),point={x:cx+c*r,y:cy+s*r};
    if(living(g).every(p=>dist2(p,point)>=Math.max(280,(p.radius||16)+radius+24)**2))return point;
  }
  const corners=[[arena.left+inset,arena.top+inset],[arena.right-inset,arena.top+inset],[arena.right-inset,arena.bottom-inset],[arena.left+inset,arena.bottom-inset]];
  const legal=corners.map(([x,y])=>({x,y})).filter(point=>Math.hypot(point.x-cx,point.y-cy)>=minRadius&&living(g).every(p=>dist2(p,point)>=(radius+(p.radius||16)+24)**2));
  return legal.sort((a,b)=>living(g).reduce((n,p)=>n+dist2(p,b),0)-living(g).reduce((n,p)=>n+dist2(p,a),0))[0]||null;
}
const SPAWN_RADIUS=25,SPAWN_PREFERRED_PLAYER_GAP=280;
function spawnPointIsLegal(g,point,radius=SPAWN_RADIUS){
  return Math.hypot(point.x-CAMP.x,point.y-CAMP.y)>=CAMP.radius+radius+8&&living(g).every(p=>Math.hypot(point.x-p.x,point.y-p.y)>=(p.radius||16)+radius+24);
}
function fallbackSpawnPoint(g,anchor,nearPoint,radius=SPAWN_RADIUS){
  const arena=gameArena(g),inset=radius+24,step=48;
  const axis=(min,max)=>{const values=[];for(let v=min;v<=max;v+=step)values.push(v);if(values.at(-1)!==max)values.push(max);return values;};
  let preferred=null,preferredScore=Infinity,relaxed=null,relaxedScore=Infinity;
  for(const y of axis(arena.top+inset,arena.bottom-inset))for(const x of axis(arena.left+inset,arena.right-inset)){
    const point={x,y};if(!spawnPointIsLegal(g,point,radius))continue;
    const score=dist2(point,nearPoint||anchor),hasPreferredGap=living(g).every(p=>Math.hypot(point.x-p.x,point.y-p.y)>=SPAWN_PREFERRED_PLAYER_GAP);
    if(hasPreferredGap&&score<preferredScore){preferred=point;preferredScore=score;}
    if(score<relaxedScore){relaxed=point;relaxedScore=score;}
  }
  return preferred||relaxed;
}
function monumentGuardianPoint(g,site){
  const arena=gameArena(g),growth=enemyGrowth(g,'mini'),radius=enemyRadiusForTier(49,growth.tier),inset=radius+24;
  const target={x:site.x+130,y:site.y};let best=null,bestScore=Infinity;
  for(let distance=130;distance<=370;distance+=24)for(let i=0;i<32;i++){
    const angle=i*Math.PI/16,point={x:site.x+Math.cos(angle)*distance,y:site.y+Math.sin(angle)*distance};
    if(point.x<arena.left+inset||point.x>arena.right-inset||point.y<arena.top+inset||point.y>arena.bottom-inset)continue;
    if(Math.hypot(point.x-CAMP.x,point.y-CAMP.y)<CAMP.radius+radius+24)continue;
    if(!living(g).every(p=>Math.hypot(point.x-p.x,point.y-p.y)>=(p.radius||16)+radius+24))continue;
    const score=dist2(point,target)+(distance-130)*.25;
    if(score<bestScore){best=point;bestScore=score;}
  }
  return best;
}
const attackTargets=(g,p)=>[...g.enemies,...g.players.filter(a=>a.dead&&a.id!==p?.id)];
const attackable=e=>e.hp>0||e.dead===true;
const RESCUE_IDLE_LIMIT = 12;
const SHADOW_ARROW_SPEED = 720;
const shadowArrowRadius = skill => skill?.branch === 'dense' ? 26 : 14;
export const rescueRequirement=downs=>200+(clamp(downs||1,1,10)-1)*100;
function rescueHit(g,corpse,damage,owner){
  if(!corpse.dead||!owner||owner.dead||owner.id===corpse.id||!Number.isFinite(damage)||damage<=0)return;
  if (owner.isBot && g.preset === 'standard') g.rescueUntil = g.elapsed + RESCUE_IDLE_LIMIT;
  corpse.reviveRequired=rescueRequirement(corpse.downCount);
  corpse.reviveProgress=Math.min(corpse.reviveRequired,corpse.reviveProgress+damage);
  effect(g,'hit',corpse.x,corpse.y,22,.18,{amount:Math.round(damage),source:'rescue'});
  if(corpse.reviveProgress>=corpse.reviveRequired){
    corpse.dead=false;corpse.hp=corpse.maxHp*.55;corpse.invulnerable=3;corpse.reviveProgress=0;
    if (owner.targetId === corpse.id) owner.targetId = null;
    g.rescueUntil = 0;
    levelIfReady(g, corpse);
    effect(g,'revive',corpse.x,corpse.y,90,1.2);setNotice(g,`${corpse.name} 救回来了 · 3秒无敌保护`,5);
  }
}
function nearest(g, from, maxRange = Infinity, except = null) {
  let result = null, distance = maxRange ** 2;
  for (const e of g.enemies) {
    if (e.hp <= 0 || except?.has(e.id)) continue;
    const d = dist2(from, e);
    if (d < distance) { distance = d; result = e; }
  }
  return result;
}
function nearestPlayer(g, from) {
  let target = null, distance = Infinity;
  for (const p of g.players) {
    if (p.dead) continue;
    const d = dist2(p, from);
    if (d < distance) { distance = d; target = p; }
  }
  return target;
}
// A locked target wins; otherwise automatic attacks use the nearest live enemy.
// Mouse aim remains a fallback only when no valid target is available.
function aimTarget(g, p, maxRange = 780) {
  if (p.targetId) {
    const locked = attackTargets(g,p).find(e => e.id === p.targetId && attackable(e));
    if (locked && dist2(p, locked) <= 1400 ** 2) {
      return { target: locked, angle: Math.atan2(locked.y - p.y, locked.x - p.x) };
    }
    p.targetId = null;
  }
  const pointedCorpse=g.players.find(a=>a.dead&&a.id!==p.id&&Number.isFinite(p.aimX)&&Math.hypot(a.x-p.aimX,a.y-p.aimY)<50&&dist2(a,p)<maxRange**2);
  const target = pointedCorpse||nearest(g, p, maxRange);
  if (target) return { target, angle: Math.atan2(target.y - p.y, target.x - p.x) };
  if (Number.isFinite(p.aimX) && Number.isFinite(p.aimY)) {
    const dx = p.aimX - p.x, dy = p.aimY - p.y;
    if (Math.hypot(dx, dy) > 1) return { target, angle: Math.atan2(dy, dx) };
  }
  return { target, angle: target ? Math.atan2(target.y - p.y, target.x - p.x) : Math.atan2(p.facingY, p.facingX) };
}
function abilityAim(g, p, maxRange = 650, aimOverride = null) {
  if (p.targetId) {
    const locked = attackTargets(g, p).find(e => e.id === p.targetId && attackable(e));
    if (locked && dist2(p, locked) <= 1400 ** 2) {
      return { target: locked, angle: Math.atan2(locked.y - p.y, locked.x - p.x), aimDistance: Math.sqrt(dist2(p, locked)) };
    }
    p.targetId = null;
  }
  if (aimOverride && Number.isFinite(aimOverride.x) && Number.isFinite(aimOverride.y)) {
    const dx = aimOverride.x - p.x, dy = aimOverride.y - p.y, dist = Math.hypot(dx, dy);
    if (dist > 1) return { target: null, angle: Math.atan2(dy, dx), aimDistance: Math.min(maxRange, dist), hasOverride: true };
  }
  const fallback = aimTarget(g, p, maxRange);
  return { ...fallback, aimDistance: fallback.target ? Math.min(maxRange, Math.sqrt(dist2(p, fallback.target))) : null, hasOverride: false };
}
function setNotice(g, text, duration = 6, priority = 0) {
  if(g.notice&&g.elapsed<=g.noticeUntil&&(g.noticePriority||0)>priority)return false;
  g.notice = text; g.noticeUntil = g.elapsed + duration;g.noticePriority=priority;return true;
}
function nextXp(level) { return Math.round(55 + level * 32 + level ** 1.85 * 8); }

function segmentDistance(point, a, b) {
  const dx=b.x-a.x,dy=b.y-a.y,t=clamp(((point.x-a.x)*dx+(point.y-a.y)*dy)/(dx*dx+dy*dy||1),0,1);
  return Math.hypot(point.x-a.x-t*dx,point.y-a.y-t*dy);
}
function projectileHits(point,a,b,radius){
  const x=point.x-a.x,y=point.y-a.y,dx=b.x-a.x,dy=b.y-a.y;
  // Reject points outside the swept circle's bounding box before the exact
  // segment test. The swept path and strict edge comparison are unchanged.
  if((x < -radius && x < dx-radius)||(x > radius && x > dx+radius)||
     (y < -radius && y < dy-radius)||(y > radius && y > dy+radius))return false;
  const t=clamp((x*dx+y*dy)/(dx*dx+dy*dy||1),0,1);
  return Math.hypot(x-t*dx,y-t*dy)<radius;
}
function comboReady(g,key,seconds=3){if((g.comboCooldowns[key]||0)>g.elapsed)return false;g.comboCooldowns[key]=g.elapsed+cooldown(seconds);return true;}
function hasPartnerChar(g, selfId, charId) {
  return g.players.some(a => !a.dead && a.id !== selfId && a.character === charId);
}
function announceCombo(g,name,x,y,radius,extra={}){
  g.teamCue={label:`协作技 · ${name}`,until:g.elapsed+3};
  g.comboBeams ||= [];
  g.comboBeams.push({
    id: id(g, 'cb'),
    fromX: round(extra.fromX ?? x),
    fromY: round(extra.fromY ?? y),
    toX: round(extra.x2 ?? x),
    toY: round(extra.y2 ?? y),
    title: name,
    color: extra.color || '#f4d37a',
    until: g.elapsed + 1.8,
  });
  effect(g,'combo',x,y,radius,1.1,{label:name,...extra});
}
function interruptOrdinary(g,e,duration=.4){
  if(e.kind==='mini'||e.kind==='boss')return;
  e.frozen=Math.max(e.frozen,duration);e.charge=null;e.comboPartner=null;delete e.fuse;
  g.effects=g.effects.filter(fx=>fx.sourceId!==e.id);
}
function resolvePlayerCombo(g,enemy,p,source){
  if(!p||source==='combo')return;
  if(p.character==='shade'&&(source==='star'||source==='shadowDart'||source==='shadowArrow'||source==='shadowOrb')){
    enemy.shadowOwner=p.id;enemy.shadowUntil=g.elapsed+4;
    if(hasPartnerChar(g,p.id,'bloom')&&(!g.teamCue||g.teamCue.until<g.elapsed))g.teamCue={label:'影印已布下 · 花医命中可引爆',until:g.elapsed+2};
  }
  if(p.character==='bloom'&&enemy.shadowOwner&&enemy.shadowOwner!==p.id&&(enemy.shadowUntil||0)>g.elapsed&&comboReady(g,'bloomEcho',2.5)){
    enemy.shadowUntil=0;
    const shade=g.players.find(a=>a.id===enemy.shadowOwner);
    announceCombo(g,'花影共鸣',enemy.x,enemy.y,130,{fromX:shade?.x??p.x,fromY:shade?.y??p.y,x2:enemy.x,y2:enemy.y,color:'#e8a8be'});
    for(const other of g.enemies)if(other.hp>0&&dist2(other,enemy)<130**2){
      hurtEnemy(g,other,25,p,'combo');interruptOrdinary(g,other,.45);
      if(other.kind!=='mini'&&other.kind!=='boss'){const dx=other.x-enemy.x,dy=other.y-enemy.y,len=Math.hypot(dx,dy)||1;other.x+=dx/len*48;other.y+=dy/len*48;constrainActor(other,gameArena(g),other.radius||16);}
    }
  }
  if(source==='lightning'&&enemy.frostOwner&&enemy.frostOwner!==p.id&&(enemy.frostUntil||0)>g.elapsed&&comboReady(g,'shatter',4)){
    enemy.frostUntil=0;
    const frostOwner=g.players.find(a=>a.id===enemy.frostOwner);
    announceCombo(g,'霜雷共振',enemy.x,enemy.y,145,{ice:true,fromX:frostOwner?.x??p.x,fromY:frostOwner?.y??p.y,x2:enemy.x,y2:enemy.y,color:'#9fe3ff'});
    for(const other of g.enemies)if(other.hp>0&&dist2(other,enemy)<145**2){hurtEnemy(g,other,22,p,'combo');interruptOrdinary(g,other,.65);}
  }
}
const abilityPower = p => p.power * 1.3 * (p.equipment.includes('emberCore') ? 1.25 : 1);
function shadowPetCombo(g,pet,enemy,p){
  const shade=g.players.find(a=>a.id===enemy.shadowOwner&&a.character==='shade'&&!a.dead);
  if(p.character!=='gale'||!shade||shade.id===p.id||(enemy.shadowUntil||0)<=g.elapsed||!comboReady(g,`windShadow:${p.id}:${shade.id}`,5))return;
  enemy.shadowUntil=0;p.petHasteUntil=g.elapsed+4;
  announceCombo(g,'风影追猎',enemy.x,enemy.y,120,{fromX:shade.x,fromY:shade.y,x2:enemy.x,y2:enemy.y,color:'#b7e8d4'});
  for(const foe of g.enemies)if(foe.hp>0&&dist2(foe,enemy)<(120+foe.radius)**2)hurtEnemy(g,foe,28*p.power,p,'combo');
}
function gardenPetCombo(g,pet,p){
  if(p.character!=='gale')return;
  const garden=g.zones.find(z=>z.kind==='garden'&&z.ttl>0&&dist2(pet,z)<z.radius**2&&g.players.some(a=>a.id===z.ownerId&&a.id!==p.id&&a.character==='bloom'&&!a.dead));
  if(!garden||!comboReady(g,`windBloom:${p.id}:${garden.ownerId}`,6))return;
  announceCombo(g,'花风共生',garden.x,garden.y,210,{fromX:pet.x,fromY:pet.y,x2:garden.x,y2:garden.y,color:'#c6edd8'});
  for(const ally of g.players)if(!ally.dead&&dist2(ally,garden)<210**2){healPlayer(g,ally,12);grantShield(g,ally,18,3,p);}
  for(const friend of g.pets)if(friend.ownerId===p.id&&friend.hp>0&&dist2(friend,garden)<210**2)friend.hp=Math.min(friend.maxHp,friend.hp+18);
}
function healPlayer(g,p,amount){
  if(p.dead)return;
  const healed=Math.max(0,Math.min(amount,p.maxHp-p.hp));p.hp+=healed;g.stats.healing+=healed;
  for(const pet of g.pets)if(pet.ownerId===p.id&&pet.kind==='spirit'&&pet.hp>0)pet.hp=Math.min(pet.maxHp,pet.hp+amount);
  if(healed>0)effect(g,'heal',p.x,p.y,40,.5);
}
function grantShield(g,p,amount,duration,owner,retaliation=0,radius=120){
  // Recasting refreshes a shield; shields do not stack without limit.
  if(amount>=p.shield){p.shield=amount;p.shieldMax=amount;p.shieldOwner=owner.id;p.shieldRetaliation=retaliation;p.shieldRadius=radius;}
  p.shieldTime=Math.max(p.shieldTime,duration);
  effect(g,owner.character==='shade'?'shadowShield':'petalShield',p.x,p.y,40,.8,{ownerId:p.id,casterId:owner.id});
}
function burstSeed(g,b){
  if(b.exploded)return;b.exploded=true;b.ttl=0;
  const p=g.players.find(p=>p.id===b.ownerId);if(!p)return;
  for(const e of attackTargets(g,p))if(attackable(e)&&dist2(e,b)<(b.burstRadius+e.radius)**2){hurtEnemy(g,e,b.damage,p,'seed');e.slow=Math.max(e.slow,1.2);}
  if(b.healing)for(const ally of g.players)if(dist2(ally,b)<b.burstRadius**2)healPlayer(g,ally,b.healing);
  if(b.thornLevel>=2)g.zones.push({id:id(g,'thorns'),kind:'thorns',x:b.x,y:b.y,radius:b.burstRadius,ttl:b.thornLevel,maxTtl:b.thornLevel,pulse:.5,damage:(4+b.thornLevel*3)*abilityPower(p),ownerId:p.id});
  effect(g,'seedBurst',b.x,b.y,b.burstRadius,.7,{floral:true,ownerId:b.ownerId});
}
export function activateAbility(g, playerId, slot = 'primary', aimOverride = null) {
  const p = g.players.find(p => p.id === playerId);
  if (!p || !['primary', 'secondary', 'utility'].includes(slot) || p.dead || p.abilityCooldowns[slot] > 0 || g.status !== 'playing' || g.paused || humans(g).some(a => a.choices.length)) return false;
  if (aimOverride && Number.isFinite(aimOverride.x) && Number.isFinite(aimOverride.y)) {
    p.aimX = clamp(aimOverride.x, 0, WORLD.width);
    p.aimY = clamp(aimOverride.y, 0, WORLD.height);
  }
  const definition = characters.find(c => c.id === p.character).abilities.find(a => a.slot === slot);
  if (p.character === 'gale') {
    if (!windAbility(g, p, slot, { hurtEnemy, interruptOrdinary, effect })) return false;
    const cooldownSeconds = Math.max(0, definition.cooldown - (slot === 'secondary' && p.characterPath === 'renewal' ? p.pathLevel * 1.5 : 0));
    p.abilityCooldowns[slot] = cooldown(cooldownSeconds) * (p.equipment.includes('hourglass') ? .85 : 1) / (1 + (p.castSpeed || 0));
    if (p.equipment.includes('kinBranch') && p.gearHealCd <= 0) { const ally = g.players.find(a => a.id !== p.id && !a.dead && dist2(a, p) < 260 ** 2 && a.hp < a.maxHp); if (ally) { healPlayer(g, ally, 12); p.gearHealCd = cooldown(6); } }
    p.action = 'gale'; p.actionTime = .65; p.attackSerial++; p.attackSound = 'ability-gale';
    p.castSerial++; p.castKey = 'gale_cast'; p.castAngle = Math.atan2(p.facingY, p.facingX);
    return true;
  }
  if (p.equipment.includes('kinBranch') && p.gearHealCd <= 0) {
    const ally = g.players.find(ally => ally.id !== p.id && !ally.dead && dist2(ally, p) < 260 ** 2 && ally.hp < ally.maxHp);
    if (ally) { healPlayer(g, ally, 12); p.gearHealCd = cooldown(6); }
  }
  p.abilityCooldowns[slot] = cooldown(definition.cooldown) * (p.equipment.includes('hourglass') ? .85 : 1) / (1 + (p.castSpeed || 0));
  p.attackSerial++; p.attackSound = 'ability-' + p.character; p.action = slot === 'primary' ? p.character : `${p.character}-${slot}`; p.actionTime = .65;
  const L = p.pathLevel, P = abilityPower(p), hunt = p.characterPath === 'hunt' ? L : 0, watch = p.characterPath === 'watch' ? L : 0, thorns = p.characterPath === 'thorns' ? L : 0, verdant = p.characterPath === 'verdant' ? L : 0, duelist = p.characterPath === 'duelist' ? L : 0, bulwark = p.characterPath === 'bulwark' ? L : 0;
  if (p.character === 'blade') {
    const damageScale = 1 + duelist * .2;
    if (slot === 'primary') {
      const radius = 125 + duelist * 8 + bulwark * 10;
      for (const e of attackTargets(g, p)) if (attackable(e) && dist2(p, e) < (radius + e.radius) ** 2) { hurtEnemy(g, e, 46 * P * damageScale, p, 'bladeAbility'); if (!['mini', 'boss'].includes(e.kind)) { const d = Math.sqrt(dist2(p, e)) || 1, push = 22 + bulwark * 10; e.x += ((e.x - p.x) / d) * push; e.y += ((e.y - p.y) / d) * push; if (bulwark >= 3) e.frozen = Math.max(e.frozen, .55); } }
      effect(g, 'bladeSlash', p.x, p.y, radius, .45, { angle: Math.atan2(p.facingY, p.facingX), ownerId: p.id, move: 'blade_q' });
      p.castSerial++; p.castKey = 'blade_q'; p.castAngle = Math.atan2(p.facingY, p.facingX);
    } else if (slot === 'secondary') {
      const { target, angle, aimDistance, hasOverride } = abilityAim(g, p, 700, aimOverride), from = { x: p.x, y: p.y };
      let travel = 180;
      if (target) {
        const distance = Math.sqrt(dist2(p, target)) || 1;
        p.facingX = (target.x - p.x) / distance; p.facingY = (target.y - p.y) / distance;
        travel = Math.min(300, Math.max(0, distance - 55));
      } else if (hasOverride) {
        p.facingX = Math.cos(angle); p.facingY = Math.sin(angle);
        travel = Math.min(300, Math.max(90, aimDistance || 220));
      }
      p.x = clamp(p.x + p.facingX * travel, 22, WORLD.width - 22); p.y = clamp(p.y + p.facingY * travel, 22, WORLD.height - 22); constrainPlayer(p, gameArena(g)); p.invulnerable = Math.max(p.invulnerable, .65);
      for (const e of attackTargets(g, p)) if (attackable(e) && segmentDistance(e, from, p) < 62 + e.radius) hurtEnemy(g, e, 58 * P * damageScale, p, 'bladeAbility');
      p.castSerial++; p.castKey = 'blade_auto_attack'; p.castAngle = Math.atan2(p.facingY, p.facingX);
      effect(g, 'shadowStep', from.x, from.y, 34, .5, { x2: p.x, y2: p.y, ownerId: p.id, move: 'blade_e' });
      p.abilityCooldowns[slot] = Math.max(1, p.abilityCooldowns[slot] - cooldown(duelist));
    } else {
      grantShield(g, p, 42 + bulwark * 20, 3 + bulwark * .7, p, (18 + bulwark * 7) * P, 135 + bulwark * 10); healPlayer(g, p, 10 + bulwark * 8); effect(g, 'shadowShield', p.x, p.y, 48, .7, { ownerId: p.id });
    }
    return true;
  }
  if (slot === 'secondary') {
    const { target, angle, aimDistance, hasOverride } = abilityAim(g, p, 650, aimOverride);
    if (p.character === 'shade') {
      const count = hunt >= 3 ? 7 : hunt ? 5 : 3;
      p.castSerial++; p.castKey = 'shadow_auto_attack'; p.castAngle = angle;
      p.facingX = Math.cos(angle); p.facingY = Math.sin(angle);
      for (let i = 0; i < count; i++) projectile(g, p, angle + (i - (count - 1) / 2) * .16, 26 * P * (1 + hunt * .2), { ownerId: p.id, kind: 'shadowArrow', source: 'shadowDart', name: '三连箭', pierce: hunt >= 2 ? 3 : 2, speed: 720, ttl: 1.1, radius: 8, freeze: watch ? .2 + watch * .1 : 0 });
      effect(g, 'shadowFan', p.x, p.y, 95, .45, { angle, ownerId: p.id });
    } else {
      p.facingX = Math.cos(angle); p.facingY = Math.sin(angle);
      const distance = target ? Math.min(650, Math.sqrt(dist2(p, target))) : (hasOverride && aimDistance ? aimDistance : 300);
      projectile(g, p, angle, 52 * P * (1 + thorns * .3), { ownerId: p.id, kind: 'seed', speed: 420, ttl: Math.max(.1, distance / 420), radius: 11, burstRadius: 95 + thorns * 15 + verdant * 20, healing: verdant ? 12 + verdant * 6 : 0, thornLevel: thorns });
      effect(g, 'bloomCast', p.x, p.y, 45, .3, { ownerId: p.id, slot: 'secondary' });
    }
  } else if (slot === 'utility') {
    if (p.character === 'shade') grantShield(g, p, 36 + watch * 18, 3 + watch, p, 24 * P * (1 + hunt * .35), 120 + watch * 20);
    else for (const ally of g.players) if (!ally.dead && dist2(ally, p) < (240 + verdant * 35) ** 2) {
      grantShield(g, ally, 30 + verdant * 14, 4 + verdant, p, thorns ? (12 + thorns * 8) * P : 0, 120);
      if (verdant >= 3) healPlayer(g, ally, 12);
    }
  } else if (p.character === 'shade') {
    if (p.input.x || p.input.y) { p.facingX = p.input.x; p.facingY = p.input.y; }
    const from = { x: p.x, y: p.y }, len = Math.hypot(p.facingX, p.facingY) || 1;
    p.x = clamp(p.x + p.facingX / len * 230, 22, WORLD.width - 22); p.y = clamp(p.y + p.facingY / len * 230, 22, WORLD.height - 22); p.invulnerable = Math.max(p.invulnerable, .8); constrainPlayer(p, gameArena(g));
    g.decoys = g.decoys.filter(d => d.ownerId !== p.id); g.decoys.push({ ...from, id: id(g, 'decoy'), ownerId: p.id, ttl: 2.5 + watch });
    const { angle } = abilityAim(g, p, 780, aimOverride);
    p.castSerial++; p.castKey = 'shadow_fold_step'; p.castAngle = angle;
    projectile(g, p, angle, 28 * P * (1 + hunt * .3), { ownerId: p.id, kind: 'shadowArrow', source: 'shadowArrow', name: '影步追射', speed: 720, radius: 9, pierce: 1, ttl: 1.2 });
    effect(g, 'shadowStep', from.x, from.y, 35, .65, { x2: p.x, y2: p.y }); effect(g, 'decoy', from.x, from.y, 25, 2.5 + watch);
    const garden = g.zones.find(z => z.kind === 'garden' && z.ownerId !== p.id && segmentDistance(z, from, p) < z.radius);
    if (garden && comboReady(g, 'corridor', 5)) {
      g.zones.push({ id: id(g, 'corridor'), kind: 'corridor', x: from.x, y: from.y, x2: p.x, y2: p.y, radius: 65, ttl: 3, pulse: 0, ownerId: p.id });
      announceCombo(g, '花影回廊', from.x, from.y, 65, { fromX: from.x, fromY: from.y, x2: p.x, y2: p.y, color: '#f3d08a' });
    } else if (hasPartnerChar(g, p.id, 'bloom')) {
      g.teamCue = { label: '折影留痕 · 引敌靠近，再由花医接力', until: g.elapsed + 3 };
    }
  } else {
    g.zones.push({ id: id(g, 'garden'), kind: 'garden', x: p.x, y: p.y, radius: 175 + verdant * 25, ttl: 5 + verdant, maxTtl: 5 + verdant, pulse: 0, healing: 5 + verdant * 2, damage: thorns ? (4 + thorns * 4) * P : 0, ownerId: p.id });
    effect(g, 'bloomCast', p.x, p.y, 175 + verdant * 25, .8, { ownerId: p.id, slot: 'primary' });
    if (hasPartnerChar(g, p.id, 'shade')) {
      g.teamCue = { label: '花庭已展开 · 影猎穿过可形成花影回廊', until: g.elapsed + 3 };
    }
  }
  return true;
}
export function placeSignal(g,playerId,x,y){
  const p=g.players.find(p=>p.id===playerId);
  if(!p||g.status!=='playing'||p.signalCd>0||!Number.isFinite(x)||!Number.isFinite(y))return false;
  p.signalCd=1.5;g.effects=g.effects.filter(e=>!(e.kind==='signal'&&e.ownerId===playerId));
  effect(g,'signal',clamp(x,22,WORLD.width-22),clamp(y,22,WORLD.height-22),35,4,{ownerId:playerId,label:`${p.name} · 来这里`});return true;
}
export function lockTarget(g, playerId, targetId = null) {
  const p = g.players.find(p => p.id === playerId);
  if (!p || g.status !== 'playing') return false;
  if (targetId != null && !attackTargets(g,p).some(e => e.id === targetId && attackable(e))) return false;
  if (p.targetId === targetId) return false;
  p.targetId = targetId;
  return true;
}

export function createGame({ stage = 0, difficulty = 'normal', players = [], seed = Date.now(), preset = 'standard' } = {}) {
  if (!Number.isInteger(stage) || !catalog.stages[stage]) throw new Error('未知关卡');
  if (!DIFFICULTIES[difficulty]) throw new Error('未知难度');
  if (!Array.isArray(players) || players.length < 1 || players.length > 2) throw new Error('需要一至两名玩家');
  if (new Set(players.map(p => p.id)).size !== players.length || players.some(p => !p.id)) throw new Error('玩家身份无效');
  const rules = { ...(RUN_PRESETS[preset] || RUN_PRESETS.standard) };
  const humanPlayersCount = players.filter(p => !p.isBot).length;
  rules.shopUnlimited = !!(rules.shopUnlimited || humanPlayersCount <= 1);
  const g = {
    status: 'playing', time: 0, elapsed: 0, stage, difficulty, preset: rules.id, rules,
    persistProgress: rules.persistProgress !== false,
    tpSeq: 0, comboBeams: [], world: WORLD,
    players: [], pets: [], enemies: [], projectiles: [], pickups: [], effects: [], zones: [], hazards: [], decoys: [], comboCooldowns: {}, teamCue: null, monumentCooldowns: Object.fromEntries(EXPLORATION_SITES.map(site => [site.id, 0])),
    kills: 0, coins: 0, reward: 0, bossSpawnCount: 0, bossKills: 0, fieldBossCount: 0, fieldAttempt: 0, waitingBosses: [], bossLog: [], encounterDecks: {}, sequence: 0, randomState: finite(seed, 12345) >>> 0,
    spawnBudget: rules.spawnOutsideCamp ? 3 : 0, miniSpawned: false, finalSpawned: false, miniKilled: false, finalKilled: false,
    notice: rules.id === 'stage' ? '舞台演示就绪 · 按 F1–F7 导控四季与协作' : `中央营地为安全区 · 野外Boss每分钟尝试出现，场上最多${difficulty === 'nightmare' ? rules.nightmareBossCap : rules.bossCap}只Boss，流程优先`, noticeUntil: 10, noticePriority: 0,
    stats: { spawned: 0, maxEnemies: 0, damage: 0, healing: 0 },
  };
  g.players = players.map((p, index) => {
    const metaLevel = clamp(Math.floor(finite(p.metaLevel, 1)), 1, 50);
    const equipped = (Array.isArray(p.equipment) ? p.equipment : []).filter((itemId, i, all) => equipment.some(item => item.id === itemId) && all.findIndex(other => equipment.find(item => item.id === other)?.slot === equipment.find(item => item.id === itemId).slot) === i);
    const stars = clamp(Math.floor(finite(p.stars)), 0, 5);
    const permanentGear = Object.fromEntries(Object.entries(p.permanentGear || {}).flatMap(([slot, season]) => {
      const item = merchantItems.find(candidate => candidate.slot === slot && candidate.season === season);
      return item ? [[slot, { ...item, level: 1 }]] : [];
    }));
    const starterStats = gearStats({ runGear: permanentGear });
    const recoveryTraining = clamp(Math.floor(finite(p.recoveryTraining)), 0, PERMANENT_RULES.maxRecoveryLevel);
    const maxHp = 120 + stars * 20 + (metaLevel - 1) * 4 + (equipped.includes('thornVest') ? 24 : 0) + starterStats.hp;
    const startLevel = Math.max(1, Math.floor(finite(rules.startLevel, 1)));
    const spawnX = rules.spawnOutsideCamp ? 2400 + (index ? 85 : 0) : WORLD.width / 2 + (index ? 45 : -45);
    const spawnY = rules.spawnOutsideCamp ? 1390 : WORLD.height / 2;
    const player = {
      id: p.id, name: String(p.name || '玩家').slice(0, 16), character: characters.some(c => c.id === p.character) ? p.character : 'shade', metaLevel,
      isBot: !!p.isBot, godMode: false,
      x: spawnX, y: spawnY, hp: maxHp, maxHp,
      level: startLevel, xp: 0, nextXp: nextXp(startLevel), skills: [{ id: p.character === 'gale' ? 'bat' : p.character === 'bloom' ? 'flower' : p.character === 'blade' ? 'blade' : 'shadowOrb', level: 1, branch: null, cooldown: .1 }],
      choices: [], dead: false, dashCd: 0, dashTime: 0, invulnerable: 0, hurtCd: 0, reviveProgress: 0, slow: 0,
      facingX: 1, facingY: 0, input: { x: 0, y: 0, dash: false }, aimX: null, aimY: null, targetId: null, dashQueued: false,
      power: 1 + stars * .08 + (metaLevel - 1) * .015 + starterStats.power, haste: 1, speed: 230 + starterStats.speed, regen: (difficulty === 'beginner' ? 1.4 : .65) + starterStats.regen + recoveryTraining * PERMANENT_RULES.recoveryPerLevel,
      castSpeed: starterStats.castSpeed, armor: starterStats.armor, crit: starterStats.crit, stars, gold: CAMP_RULES.startingGold, starterGold: CAMP_RULES.startingGold, earnedGold: 0, runGear: permanentGear, equipment: equipped, gearShieldCd: 0, gearFxCd: 0, gearHealCd: 0,
      attackSerial: 0, attackSound: '', attackAngle: 0, castSerial: 0, castKey: '', castAngle: 0, downCount: 0, reviveRequired: 200, radius: 22, orbitHits: {}, petLevels: { dragon: 0, dog: 0, spirit: 0 }, spiritCount: 0, petBuffUntil: 0,
      abilityCooldowns: { primary: 0, secondary: 0, utility: 0 }, characterPath: null, pathLevel: 0,
      shield: 0, shieldMax: 0, shieldTime: 0, shieldOwner: null, shieldRetaliation: 0, shieldRadius: 120,
      dashX: 1, dashY: 0, killHeal: 0, signalCd: 0, actionTime: 0, action: null, walkTime: 0, attackPose: 0,
      recoveryTraining, discoveries: [], explorationProgress: {},
    };
    moveAgainstObstacles(player, player.x, player.y, player.radius);
    constrainPlayer(player, gameArena(g));
    // Keep old engine callers that read/reset abilityCd synchronized with Q.
    return Object.defineProperty(player, 'abilityCd', { enumerable: true, get() { return this.abilityCooldowns.primary; }, set(value) { this.abilityCooldowns.primary = Math.max(0, finite(value)); } });
  });
  if (rules.spawnOutsideCamp) {
    const anchor = g.players[0];
    const angles = [-2.4, -1.9, -1.5, -1.1, -0.7];
    for (let i = 0; i < angles.length; i++) {
      const a = angles[i], dist = 360 + (i % 2) * 80;
      const sx = anchor.x + Math.cos(a) * dist, sy = anchor.y + Math.sin(a) * dist;
      const e = spawnEnemy(g, i === 2 ? 'fast' : 'grunt', { region: regionAt(sx, sy), x: sx, y: sy });
      if (e) { e.homeX = e.x; e.homeY = e.y; }
    }
  }
  return g;
}

export function setInput(g, playerId, input = {}) {
  const p = g.players.find(p => p.id === playerId);
  if (!p || g.status !== 'playing') return false;
  const x = clamp(finite(input.x), -1, 1), y = clamp(finite(input.y), -1, 1);
  const length = Math.hypot(x, y);
  const dash = input.dash === true;
  if (dash && !p.input.dash && !p.dead) p.dashQueued = true;
  p.input = { x: length > 1 ? x / length : x, y: length > 1 ? y / length : y, dash };
  if(input.attack===true&&!p.attackInputHeld&&!p.dead&&!p.choices.length&&!inSanctuary(p)){
    const starterSkill={shade:'shadowOrb',bloom:'flower',gale:'bat',blade:'blade'}[p.character];
    const skill=p.skills.find(candidate=>candidate.id===starterSkill);
    if(skill&&skill.cooldown<=0)attackSkill(g,p,skill,0);
  }
  p.attackInputHeld=input.attack===true;
  if (Number.isFinite(input.aimX) && Number.isFinite(input.aimY)) {
    p.aimX = clamp(input.aimX, 0, WORLD.width);
    p.aimY = clamp(input.aimY, 0, WORLD.height);
  }
  return true;
}

function makeChoices(g, p) {
  const pool = [];
  for(const pet of petBranches){const level=p.petLevels[pet.id];if(level<PET_RULES.maxLevel)pool.push({id:`pet:${pet.id}:${level+1}`,kind:'pet',petId:pet.id,petLevel:level+1,name:level?`${pet.name} → ${level+1}级`:`召唤 · ${pet.name}`,icon:pet.icon,description:pet.description+' 死亡30秒复活，不占自动技能槽。'});}

  for (const definition of SKILLS) {
    if(definition.character&&definition.character!==p.character)continue;
    const owned = p.skills.find(s => s.id === definition.id);
    if (!owned && p.skills.length < 6) pool.push({ id: `learn:${definition.id}`, name: `学习 · ${definition.name}`, description: definition.description, icon: definition.icon, kind: 'learn', skillId: definition.id });
    else if (owned && owned.level < 5) {
      if (owned.level === 2) {
        for (const branch of definition.branches) pool.push({ id: `branch:${definition.id}:${branch.id}`, name: `${definition.name} · ${branch.name}`, description: `${branch.description} 升至 3 级。`, icon: definition.icon, kind: 'branch', skillId: definition.id, branch: branch.id });
      } else pool.push({ id: `level:${definition.id}`, name: `${definition.name} → ${owned.level + 1} 级`, description: owned.level === 1 ? '伤害与效果提升，下一级可选择专属强化方向。' : '强化伤害、范围或弹数，继续完善你的流派。', icon: definition.icon, kind: 'level', skillId: definition.id });
    }
  }
  if (pool.length < 3) {
    pool.push({ id: 'perk:power', name: '星火之心', description: '所有技能伤害提高 4%。', icon: '✧', kind: 'perk' });
    pool.push({ id: 'perk:vitality', name: '生生不息', description: '最大生命增加 20，立即恢复 35 点生命。', icon: '♥', kind: 'perk' });
    pool.push({ id: 'perk:haste', name: '轻风祝福', description: '技能冷却缩短，移动速度增加 8。', icon: '↟', kind: 'perk' });
  }
  // A shuffle without replacement; two mutually exclusive branches may be offered together.
  for (let i = pool.length - 1; i > 0; i--) {
    const j = Math.floor(random(g) * (i + 1));
    [pool[i], pool[j]] = [pool[j], pool[i]];
  }
  const paths=characters.find(c=>c.id===p.character).paths;
  const pathChoices=[];
  // Every third level offers both directions together; a deferred choice returns.
  if(!p.characterPath&&p.level>=3&&p.level%3===0){
    for(const path of paths)pathChoices.push({id:`path:${path.id}:1`,name:`角色路线 · ${path.name}`,description:path.levels[0],icon:path.icon,kind:'characterPath',pathId:path.id,pathLevel:1});
  }else if(p.characterPath&&p.pathLevel<3&&p.level>=(p.pathLevel===1?5:8)){
    const path=paths.find(path=>path.id===p.characterPath),level=p.pathLevel+1;
    pathChoices.push({id:`path:${path.id}:${level}`,name:`${path.name} → ${level} 阶`,description:path.levels[level-1],icon:path.icon,kind:'characterPath',pathId:path.id,pathLevel:level});
  }
  p.choices = [...pathChoices,...pool.slice(0,3-pathChoices.length)];
  // This is a wall-clock deadline: the simulation is paused while the choice is open.
  // Keeping an absolute deadline prevents frequent snapshots from restarting the delay.
  p.choicesReadyAt = p.isBot ? 0 : Date.now() + (g.rules?.choicesLockMs ?? 450);
}
function levelIfReady(g, p) {
  if (p.choices.length || p.xp < p.nextXp) return;
  // Bank XP until the rescue ends so a downed solo player never pauses the rescuer.
  if (g.preset === 'standard' && p.dead && !p.isBot && g.players.some(a => a.isBot)) return;
  p.xp -= p.nextXp;
  p.level++;
  p.nextXp = nextXp(p.level);
  if (!p.dead) healPlayer(g,p,12);
  makeChoices(g, p);
  effect(g, 'heal', p.x, p.y, 65, .7);
}
function addXp(g, amount) {
  const scaled = amount * (g.rules?.xpMul || 1);
  for (const p of g.players) { p.xp += scaled; levelIfReady(g, p); }
}
export function choose(g, playerId, choiceId, now) {
  if (g.status !== 'playing') return false;
  const p = g.players.find(p => p.id === playerId);
  if (!p?.isBot && now !== undefined && p?.choices.length && p.choicesReadyAt > now) return false;
  const choice = p?.choices.find(c => c.id === choiceId);
  if (!choice) return false;
  const owned = p.skills.find(s => s.id === choice.skillId);
  if(choice.kind==='characterPath'){
    const path=characters.find(c=>c.id===p.character).paths.find(path=>path.id===choice.pathId);
    if(!path||choice.pathLevel!==p.pathLevel+1||choice.pathLevel>3||(p.characterPath&&p.characterPath!==path.id))return false;
    p.characterPath=path.id;p.pathLevel=choice.pathLevel;
    effect(g,p.character==='bloom'?'bloomCast':'shadowShield',p.x,p.y,85,.8);
  }
  else if(choice.kind==='pet'){if(!petBranches.some(pet=>pet.id===choice.petId)||choice.petLevel!==p.petLevels[choice.petId]+1||choice.petLevel>PET_RULES.maxLevel)return false;p.petLevels[choice.petId]=choice.petLevel;syncPets(g,p);}
  else if (choice.kind === 'learn') p.skills.push({ id: choice.skillId, level: 1, branch: null, cooldown: .1 });
  else if (choice.kind === 'level' || choice.kind === 'branch') { owned.level++; if (choice.branch) owned.branch = choice.branch; }
  else if (choice.id === 'perk:power') p.power *= 1.04;
  else if (choice.id === 'perk:vitality') { p.maxHp += 20; healPlayer(g,p,35); }
  else if (choice.id === 'perk:haste') { p.haste = Math.min(2, p.haste * 1.06); p.speed = Math.min(330, p.speed + 8); }
  p.choices = [];
  p.choicesReadyAt = 0;
  p.dashQueued = false;
  levelIfReady(g, p);
  return true;
}

export function rerollChoices(g,playerId,now){
 const p=g.players.find(p=>p.id===playerId),cost=25;
 if(!p||g.status!=='playing'||!p.choices.length)return '当前没有可刷新的技能选择';
 if(now!==undefined&&p.choicesReadyAt>now)return '技能选择出现后需等待2秒才能刷新';
 if(p.gold<cost)return `金币不足，需要 ${cost} 金币`;
 p.gold=money(p.gold-cost);const starterSpend=Math.min(p.starterGold||0,cost);p.starterGold=money(Math.max(0,(p.starterGold||0)-starterSpend));p.earnedGold=money(Math.max(0,(p.earnedGold||0)-(cost-starterSpend)));makeChoices(g,p);return null;
}

function makeEnemyRoom(g, priority) {
  if (g.enemies.length < enemyCap(g)) return true;
  if (!priority) return false;
  // Leave dead actors for collectDeaths so their drops and credit are not lost.
  const remove = g.enemies.findIndex(e => e.hp > 0 && e.kind !== 'mini' && e.kind !== 'boss');
  if (remove < 0) return false;
  g.enemies.splice(remove, 1);
  return true;
}
export function spawnEnemy(g, kind = null, options = {}) {
  if (!makeEnemyRoom(g, kind === 'mini' || kind === 'boss' || options.force)) return null;
  const difficulty = DIFFICULTIES[g.difficulty], minute = Math.min(12,g.time/60);
  const adventurers=activeAdventurers(g),anchors=adventurers.length?adventurers:living(g);
  const anchor = anchors[Math.floor(random(g) * anchors.length)] || g.players[0];
  let angle=0,distance=0,spawnX=anchor.x,spawnY=anchor.y,spawnPoint=null,foundSpawnPoint=false;
  if (Number.isFinite(options.x) && Number.isFinite(options.y)) {
    spawnPoint = { x: options.x, y: options.y };
    constrainActor(spawnPoint, gameArena(g), SPAWN_RADIUS);
    foundSpawnPoint = true;
  } else {
    for(let attempt=0;attempt<32;attempt++){
      angle=random(g)*TAU;distance=780+random(g)*220;
      spawnPoint={x:anchor.x+Math.cos(angle)*distance,y:anchor.y+Math.sin(angle)*distance};constrainActor(spawnPoint,gameArena(g),SPAWN_RADIUS);
      const hasPreferredGap=living(g).every(p=>Math.hypot(spawnPoint.x-p.x,spawnPoint.y-p.y)>=SPAWN_PREFERRED_PLAYER_GAP);
      if(spawnPointIsLegal(g,spawnPoint)&&hasPreferredGap){foundSpawnPoint=true;break;}
    }
    if(!foundSpawnPoint)spawnPoint=fallbackSpawnPoint(g,anchor,spawnPoint);
  }
  if(!spawnPoint)return null;
  spawnX=spawnPoint.x;spawnY=spawnPoint.y;
  const region=options.region||mixedSeason(spawnX,spawnY,random(g));
  const theme=SEASONS[region.index],scaling=1;
  const deck=g.encounterDecks[region.id]||=([]);
  if(!deck.length){deck.push(0,1,2,3);for(let i=3;i>0;i--){const j=Math.floor(random(g)*(i+1));[deck[i],deck[j]]=[deck[j],deck[i]];}}
  const encounter=encounters[options.encounterId??(region.index*4+deck[0])];
  const humanCount = humans(g).length;
  const hasBot = g.players.some(p => p.isBot);
  const coOp = humanCount >= 2 ? 1.6 : hasBot ? 1.05 : 1;
  const mobCoop = humanCount >= 2 ? 1.16 : 1;
  if (!kind) {
    // Introduce readable new behaviors early; season and stage change the mix.
    const weights = [['grunt', 44], ['fast', 22], ['tank', minute >= .4 ? 10 : 0],
      ['ranged', minute >= .7 ? 16 : 0],
      ['charger', minute >= .5 ? 13 + (theme.id === 'summer' ? 8 : 0) : 0],
      ['bomber', minute >= 1.2 ? 11 + (theme.id === 'spring' ? 7 : 0) : 0],
      ['summoner', minute >= 2 ? 5 + (theme.id === 'autumn' ? 4 : 0) : 0],
      ['warden', minute >= 1 ? 9 : 0], ['hexer', minute >= 1.5 ? 8 : 0]];
    const roster=[...new Set(encounters.slice(region.index*4,region.index*4+4).flatMap(e=>e.roster))];for(const item of weights)if(!roster.includes(item[0]))item[1]=item[0]==='grunt'?8:0;
    weights.push(['special',minute>=.75?14:0],['laser',minute>=2?6:0],['venom',minute>=1?7:0]);
    let roll = random(g) * weights.reduce((sum, item) => sum + item[1], 0);
    kind = 'grunt';
    for (const [candidate, weight] of weights) { roll -= weight; if (roll < 0) { kind = candidate; break; } }
  }
  const base = {
    grunt: { hp: 18, speed: 73, radius: 16, damage: 8, xp: 5 },
    fast: { hp: 12, speed: 127, radius: 12, damage: 6, xp: 4 },
    tank: { hp: 62, speed: 47, radius: 25, damage: 13, xp: 12 },
    ranged: { hp: 24, speed: 56, radius: 17, damage: 10, xp: 8 },
    warden: { hp: 55, speed: 52, radius: 24, damage: 10, xp: 10 },
    hexer: { hp: 30, speed: 57, radius: 19, damage: 8, xp: 8 },
    charger: { hp: 36, speed: 78, radius: 20, damage: 13, xp: 7 },
    bomber: { hp: 24, speed: 90, radius: 17, damage: 15, xp: 6 },
    summoner: { hp: 58, speed: 48, radius: 23, damage: 8, xp: 12 },
    special: { hp: 34, speed: 65, radius: 20, damage: 10, xp: 9 },
    laser: {hp:48,speed:48,radius:20,damage:14,xp:12},
    venom: {hp:38,speed:59,radius:19,damage:11,xp:10},
    mini: { hp: 6500, speed: 69, radius: 49, damage: 20, xp: 220 },
    boss: { hp: 26000, speed: 57, radius: 72, damage: 28, xp: 500 },
  }[kind];
  const boss = kind === 'mini' || kind === 'boss';
  const lateBossHp=kind==='boss'&&g.time>=450?1+Math.min(3,Math.floor((g.time-450)/90))*.2:1;
  const bossPresetMul = boss ? (g.rules?.bossHpMul || 1) : 1;
  const growth=enemyGrowth(g,kind),baseMaxHp=base.hp*lateBossHp*difficulty.hp*(boss?coOp*bossPresetMul:mobCoop);
  const maxHp = Math.round(baseMaxHp*growth.hp);
  const e = {
    id: id(g, 'e'), kind, season: theme.id, name: boss ? (kind === 'mini' ? theme.mini : theme.boss) : ({warden:{spring:'苔盾卫士',summer:'熔甲盾卫',autumn:'木盾守卫',winter:'冰镜守卫'}[theme.id],hexer:{spring:'缚藤术士',summer:'焰锁巫师',autumn:'荆棘祭司',winter:'霜缚巫灵'}[theme.id],charger:{spring:'棘角冲锋兽',summer:'焰角蜥',autumn:'枯枝野猪',winter:'冰牙突袭者'}[theme.id],bomber:{spring:'爆裂孢子',summer:'熔芯火球',autumn:'南瓜炸弹',winter:'碎冰球'}[theme.id],summoner:{spring:'花冠巫灵',summer:'焰祭师',autumn:'提灯唤鸦人',winter:'雪铃召唤师'}[theme.id]})[kind] || theme.mob[['grunt', 'fast', 'tank', 'ranged'].indexOf(kind)],
    x: spawnX, y: spawnY,
    hp:maxHp,maxHp,baseMaxHp,baseDamage:base.damage*difficulty.damage,baseSpeed:base.speed,baseRadius:base.radius,growthKey:growth.key,tier:growth.tier,radius:enemyRadiusForTier(base.radius,growth.tier),speed:base.speed*growth.speed,
    damage:base.damage*difficulty.damage*growth.damage, xp: base.xp,
    attackCd: cooldown(boss ? 2.3 : 1.8 + random(g) * 2), phase: 0, slow: 0, frozen: 0, vulnerable: 0,
    angle: angle + Math.PI, orbitHits: {}, charge: null,
    ...(boss ? { bossName: kind === 'mini' ? theme.mini : theme.boss } : {}),
  };
  if(kind==='laser')e.name='棱光射手';if(kind==='venom')e.name='毒囊投手';
  if(boss){e.name=e.bossName=kind==='mini'?encounter.miniBoss:encounter.boss;e.encounterId=encounter.id;e.x=region.x;e.y=region.y;e.homeX=e.x;e.homeY=e.y;e.dormant=false;}
  if(options.fieldBoss){
    e.fieldBoss=true;e.name=e.bossName='野外首领 · '+encounter.miniBoss;
    e.baseMaxHp=1800*(1+Math.min(24,g.time/60)*.35)*difficulty.hp*coOp*bossPresetMul;e.hp=e.maxHp=Math.round(e.baseMaxHp*growth.hp);e.baseRadius=39;e.radius=enemyRadiusForTier(39,growth.tier);e.xp=80;
    const point=centralBossPoint(g,e.radius);if(!point)return null;e.x=point.x;e.y=point.y;
    e.homeX=e.x;e.homeY=e.y;
  }
  if(boss&&!options.fieldBoss&&!(Number.isFinite(options.x)&&Number.isFinite(options.y))){const point=centralBossPoint(g,e.radius);if(!point)return null;e.x=point.x;e.y=point.y;e.homeX=e.x;e.homeY=e.y;}
  if(boss&&Number.isFinite(options.x)&&Number.isFinite(options.y)){e.x=spawnX;e.y=spawnY;e.homeX=spawnX;e.homeY=spawnY;}
  if(e.homeX===undefined){e.homeX=e.x;e.homeY=e.y;}
  if(kind==='special'){e.name=encounter.featured.name;e.featuredId=encounter.featured.id;e.style=encounter.featured.style;e.variant=encounter.id;deck.shift();}
  constrainActor(e,gameArena(g),e.radius);
  e.homeX=e.x;e.homeY=e.y;
  g.enemies.push(e); g.stats.spawned++; g.stats.maxEnemies = Math.max(g.stats.maxEnemies, g.enemies.length);
  if (boss) effect(g, 'spawn', e.x, e.y, e.radius * 2, 1.4);
  return e;
}
function hurtEnemy(g, enemy, damage, p, source = '') {
  if(enemy.dead&&g.players.includes(enemy)){rescueHit(g,enemy,damage,p);return;}
  if (enemy.hp <= 0 || (p && inSanctuary(p))) return;
  const guard=g.enemies.find(e=>e.kind==='warden'&&e.hp>0&&e.frozen<=0&&(e.guardBrokenUntil||0)<=g.elapsed&&dist2(e,enemy)<145**2);
  if(guard&&p&&source==='star'){
    const angle=Math.atan2(p.y-guard.y,p.x-guard.x);
    if(Math.cos(angle-guard.angle)>.45){effect(g,'shieldBlock',enemy.x,enemy.y,26,.25);return;}
  }
  if(enemy.kind==='warden'&&source==='wind'){enemy.guardBrokenUntil=g.elapsed+2.5;effect(g,'guardBreak',enemy.x,enemy.y,45,.6);}
  const critical=!!p&&(p.crit||0)>0&&random(g)<p.crit;
  // 季克制倍率必须和实际结算用同一个 outgoing()，否则 UI 会吹嘘一个没打出去的 ×2.00。
  const seasonMultiplier = p ? outgoing(p, enemy) : 1;
  const amount = (critical?damage*1.6:damage) * (enemy.vulnerable > 0 ? 1.2 : 1) * seasonMultiplier;
  enemy.hp -= amount;
  enemy.lastHitBy = p?.id;
  g.stats.damage += amount;
  if(p?.equipment.includes('frostSeal')){enemy.slow=Math.max(enemy.slow,.4);if(p.gearFxCd<=0){effect(g,'gearFrost',enemy.x,enemy.y,22,.3);p.gearFxCd=.25;}}
  if(p)resolvePlayerCombo(g,enemy,p,source);
  if (random(g) < .24 || enemy.kind === 'boss' || enemy.kind === 'mini') {
    // 打中 Boss/精英且本次实际克制倍率 ≥1.99 时打 counter 标记，驱动客户端的金色共振环。
    const counter = (enemy.kind === 'boss' || enemy.kind === 'mini') && seasonMultiplier >= 1.99;
    effect(g, 'hit', enemy.x, enemy.y, enemy.radius * .75, .16, { amount: Math.round(amount), source,critical, ...(counter ? { counter: true } : {}) });
  }
}
function hurtPlayer(g, p, amount, slow = 0, season = regionAt(p.x,p.y).id) {
  if (p.godMode || p.dead || p.invulnerable > 0 || p.hurtCd > 0 || inSanctuary(p)) return;
  amount*=incoming(p,season);
  if(amount>0&&p.equipment.includes('mossCloak')&&p.gearShieldCd<=0){p.gearShieldCd=cooldown(12);effect(g,'shieldBlock',p.x,p.y,40,.6);return;}
  const incomingDamage=amount;
  if(amount>0&&p.shield>0&&p.shieldTime>0){
    const absorbed=Math.min(amount,p.shield);p.shield-=absorbed;amount-=absorbed;
    effect(g,'shieldBlock',p.x,p.y,45,.5);
    if(p.shieldRetaliation>0){
      const owner=g.players.find(other=>other.id===p.shieldOwner)||p;
      for(const e of g.enemies)if(e.hp>0&&dist2(e,p)<(p.shieldRadius+e.radius)**2){hurtEnemy(g,e,p.shieldRetaliation,owner,'retaliation');interruptOrdinary(g,e,.3);}
      effect(g,'thornPulse',p.x,p.y,p.shieldRadius,.4,{floral:owner.character==='bloom'});
    }
  }
  const guardian = p.skills.some(s => s.id === 'orbit' && s.branch === 'guardian');
  p.hp = Math.max(0, p.hp - amount * (guardian ? .85 : 1));
  p.hurtCd = .6;
  p.slow = Math.max(p.slow, slow);
  if(amount>0)effect(g, 'hit', p.x, p.y, 30, .22, { enemy: true });
  if(incomingDamage>0&&p.equipment.includes('thornVest')){
    for(const e of g.enemies)if(e.hp>0&&dist2(e,p)<(110+e.radius)**2)hurtEnemy(g,e,18,p,'gear');
    effect(g,'thornPulse',p.x,p.y,110,.4,{floral:true});
  }
  if (p.hp <= 0) {
    p.dead = true;p.downCount=Math.min(10,(p.downCount||0)+1);p.reviveRequired=rescueRequirement(p.downCount); p.reviveProgress = 0; p.dashQueued = false; p.input = { x: 0, y: 0, dash: false };
    p.dashTime = 0; p.targetId = null;
    if (g.preset === 'standard' && !p.isBot && g.players.some(a => a.isBot && !a.dead)) {
      g.rescueUntil = g.elapsed + RESCUE_IDLE_LIMIT;
      setNotice(g, `同伴正在赶来救你 · 连续${RESCUE_IDLE_LIMIT}秒无救援进度则本局结束`, 6, 2);
    } else setNotice(g, `${p.name} 倒下了 · 队友攻击尸体累计${p.reviveRequired}伤害即可救起（第${p.downCount}/10次倒地）`, 8);
  }
}
function projectile(g, from, angle, damage, options = {}) {
  if (g.projectiles.length >= MAX_PROJECTILES) return;
  // Keep hostile bullet speed/damage; three times the flight time gives three times the range.
  if(options.enemy){const scale=enemyGrowth(g,'grunt').bulletSpeed;options={...options,speed:(options.speed??550)*scale,ttl:(options.ttl??1.1)*3/scale};}
  const speed = options.speed ?? 550, ttl = options.ttl ?? 1.1;
  if(!options.enemy&&['star','wind','shadowDart','shadowArrow'].includes(options.kind??'star')&&from.equipment?.includes('prism'))options={...options,pierce:(options.pierce??1)+1,gilded:true};
  g.projectiles.push({ id: id(g, 'p'), x: from.x, y: from.y, vx: Math.cos(angle) * speed, vy: Math.sin(angle) * speed, angle, damage, radius: options.radius ?? 6, kind: options.kind ?? 'star', enemy: options.enemy ?? false, ownerId: options.ownerId, ttl, pierce: options.pierce ?? 1, hit: new Set(), homing: options.homing ?? false, season:from.season,...(options.enemy && from.bossName ? { sourceId: from.id } : {}),...options });
}
function attackSkill(g, p, s, dt) {
  const L = s.level, P = p.power*1.2;
  s.cooldown -= dt * p.haste * (1+(p.castSpeed||0));
  if (s.id === 'orbit') {
    if (s.cooldown > 0) return;
    s.cooldown = cooldown(.16);
    const count = 2 + Math.floor(L / 2) + (s.branch === 'guardian' ? 2 : 0), radius = s.branch === 'reaper' ? 126 : 90;
    for (let i = 0; i < count; i++) {
      const angle = g.elapsed * 2.8 + i * TAU / count;
      const blade = { x: p.x + Math.cos(angle) * radius, y: p.y + Math.sin(angle) * radius };
      for (const e of attackTargets(g,p)) if (attackable(e) && dist2(blade, e) < (e.radius + 22) ** 2 && (e.orbitHits[p.id] ?? -1) < g.elapsed) {
        hurtEnemy(g, e, (12 + L * 5) * P * (s.branch === 'reaper' ? 1.65 : 1), p, 'orbit');
        e.orbitHits[p.id] = g.elapsed + .42;
      }
    }
    return;
  }
  if (s.cooldown > 0) return;
  const { target, angle } = aimTarget(g, p);
  const locked = !!p.targetId && !!target && target.id === p.targetId;
  if (['moon','lightning','bat','flower','blade'].includes(s.id) && !target) return;
  if(s.id==='blade'){
    const distance=Math.sqrt(dist2(p,target)),reach=112+L*7+(s.branch==='edge'?35:0)+target.radius;
    if(distance>reach){
      if(locked&&!(p.input.x||p.input.y)){
        const step=Math.min(38+L*2,distance-reach+8),dx=(target.x-p.x)/(distance||1),dy=(target.y-p.y)/(distance||1);
        p.x+=dx*step;p.y+=dy*step;p.facingX=dx;p.facingY=dy;constrainPlayer(p,gameArena(g));p.action='blade-chase';p.actionTime=.18;
      }
      s.cooldown=cooldown(.14);return;
    }
    s.cooldown=cooldown((.78-L*.045)*(s.branch==='tempo'?.75:1));p.attackPose=.22;p.attackSerial++;p.attackSound='blade';p.attackAngle=angle;p.action='blade';p.actionTime=.35;p.facingX=Math.cos(angle);p.facingY=Math.sin(angle);
    const damage=(28+L*10)*P*(s.branch==='edge'?1.25:1);
    for(const e of attackTargets(g,p))if(attackable(e)&&dist2(p,e)<reach**2)hurtEnemy(g,e,damage,p,'blade');
    effect(g,'bladeSlash',p.x,p.y,reach,.32,{angle,ownerId:p.id,move:'blade_auto'});return;
  }
  p.attackPose=.18;p.attackSerial++;p.attackSound=s.id;p.attackAngle=angle;
  effect(g,'muzzle',p.x,p.y,24,.18,{angle,floral:p.character==='bloom'});
  if(s.id==='flower'){
    s.cooldown=cooldown(2.8-L*.16);
    const cap=s.branch==='garden'?Math.min(4,L-1):1,ttl=s.branch==='garden'?10:8;
    const flowers=g.zones.filter(z=>z.kind==='flower'&&z.ownerId===p.id&&z.ttl>0);
    while(flowers.length>=cap){const oldest=flowers.shift();g.zones=g.zones.filter(z=>z!==oldest);}
    const reach=Math.min(450,Math.sqrt(dist2(p,target))),plantAngle=Math.atan2(target.y-p.y,target.x-p.x),phase=(p.flowerSerial??0)*2.4;
    p.flowerSerial=(p.flowerSerial??0)+1;
    const fx=clamp(p.x+Math.cos(plantAngle)*reach+(cap>1?Math.cos(phase)*42:0),20,WORLD.width-20),fy=clamp(p.y+Math.sin(plantAngle)*reach+(cap>1?Math.sin(phase)*42:0),20,WORLD.height-20),fr=90+L*10+(s.branch==='expanse'?(L-2)*40:0);
    g.zones.push({id:id(g,'flower'),kind:'flower',ownerId:p.id,x:fx,y:fy,radius:fr,ttl,maxTtl:ttl,pulse:0,damage:(12+L*5)*P});
    effect(g,'bloomCast',fx,fy,fr,.56,{ownerId:p.id,slot:'flower'});
  }else if(s.id==='shadowOrb'){
    s.cooldown=cooldown(1.2-L*.08);
    const echo=s.branch==='echo';
    projectile(g,p,angle,(29+L*11)*P*(s.branch==='dense'?1.5:1),{ownerId:p.id,kind:'shadowArrow',source:'shadowArrow',name:'穿影箭',speed:SHADOW_ARROW_SPEED,radius:shadowArrowRadius(s),ttl:echo?2*L:4,pierce:Infinity,echo,maxReturns:echo?Math.min(4,L-1):0,returns:0,travel:0,returning:false});
  }else if(s.id==='bat'){
    s.cooldown=cooldown(1.25-L*.05);const count=1+Math.floor(L/2)+(s.branch==='swarm'?2:0);
    const enduring=s.branch==='enduring';
    for(let i=0;i<count;i++)projectile(g,p,angle+(i-(count-1)/2)*.28,(18+L*6)*P*(s.branch==='fang'?1.2:1),{ownerId:p.id,kind:'bat',speed:390,radius:10,ttl:enduring?Math.min(20,8+(L-3)*6):3,pierce:Infinity,homing:true,targetId:target.id,enduring,hitTimes:enduring?new Map():null});
  } else if (s.id === 'star') {
    s.cooldown = cooldown(.78 - L * .055);
    const count = 1 + Math.floor(L / 2) + (s.branch === 'seeker' ? 2 : 0);
    for (let i = 0; i < count; i++) projectile(g, p, angle + (i - (count - 1) / 2) * .14, (16 + L * 7) * P * (s.branch === 'comet' ? 1.35 : 1), { ownerId: p.id, kind: 'star', pierce: s.branch === 'comet' ? 4 : 1, homing: s.branch === 'seeker' || locked, radius: 6 + L * .4, ttl: 1.5, ...(locked ? { targetId: target.id } : {}) });
  } else if (s.id === 'wind') {
    s.cooldown = cooldown(1.4 - L * .085);
    const count = s.branch === 'tempest' ? 5 : L >= 4 ? 2 : 1;
    for (let i = 0; i < count; i++) {
      const a = s.branch === 'tempest' ? angle + i * TAU / count : angle + (i - (count - 1) / 2) * .22;
      projectile(g, p, a, (23 + L * 9) * P * (s.branch === 'gale' ? 1.55 : 1), { ownerId: p.id, kind: 'wind', speed: 450, radius: 24 + L * 2, pierce: 8, ttl: s.branch === 'gale' ? 1.8 : 1.1, ...(locked ? { homing: true, targetId: target.id } : {}) });
    }
    effect(g, 'slash', p.x, p.y, 80, .25, { angle });
  } else if (s.id === 'moon') {
    s.cooldown = cooldown(3.8 - L * .16);
    const targets = [target];
    if (s.branch === 'lunar') { const second = nearest(g, p, 850, new Set([target.id])); if (second) targets.push(second); }
    for (const t of targets) {
      const radius = 90 + L * 11 + (s.branch === 'lunar' ? 45 : 0);
      g.hazards.push({ kind: 'moon', x: t.x, y: t.y, radius, ttl: .62, damage: (45 + L * 19) * P * (s.branch === 'eclipse' ? 2 : 1), ownerId: p.id, execute: s.branch === 'eclipse' });
      effect(g, 'moon', t.x, t.y, radius, .62, { warning: true });
    }
  } else if (s.id === 'lightning') {
    s.cooldown = cooldown(2.9 - L * .14);
    let from = p, current = target;
    const visited = new Set(), count = 2 + L + (s.branch === 'storm' ? 4 : 0);
    for (let i = 0; i < count && current; i++) {
      const damage = (19 + L * 9) * P * (s.branch === 'thunder' ? 1.75 : 1);
      hurtEnemy(g, current, damage * (s.branch === 'thunder' && i === 0 ? 1.5 : 1), p, 'lightning');
      effect(g, 'lightning', from.x, from.y, 5, .23, { x2: current.x, y2: current.y });
      if (s.branch === 'storm' && current.kind !== 'boss' && current.kind !== 'mini') current.frozen = .35;
      visited.add(current.id); from = current; current = nearest(g, from, 290, visited);
    }
  } else if (s.id === 'frost') {
    s.cooldown = cooldown(5.2 - L * .15);
    const reach = target ? Math.min(155, Math.sqrt(dist2(p, target))) : 155;
    g.zones.push({ id: id(g, 'z'), kind: 'frost', x: p.x + Math.cos(angle) * reach, y: p.y + Math.sin(angle) * reach, radius: 110 + L * 10 + (s.branch === 'glacier' ? 35 : 0), ttl: s.branch === 'glacier' ? 5 : 3.2, pulse: 0, damage: (8 + L * 4) * P * (s.branch === 'winter' ? 1.9 : 1), branch: s.branch, ownerId: p.id });
  }
}
// Lock the footprint at cast time. Ordinary walking can clear it without a dash.
// A new hazard can advance on its creation tick, while the cosmetic effect
// first ages on the next tick. Bind only the outgoing view to the hazard clock.
// Keep raw effects, including their nominal radii and timers, intact for AI.
const warningClocks = new WeakMap();
function warnHazard(g, hazard, kind, { radius = hazard.radius, ttl = hazard.ttl, ...detail }) {
  g.hazards.push(hazard);
  const fx = effect(g, kind, hazard.x, hazard.y, radius, ttl, detail);
  warningClocks.set(fx, hazard);
}
// Forecast only. Mirror the server's nominal 30 Hz movement on a private
// point. A charge consumes a full final step, even for a fractional ttl.
// Terrain can stop or deflect the actor. Other bodies may still push it,
// so rebuild the remainder from its authoritative position each snapshot.
function chargeView(g, actor, fx) {
  const c = actor.charge, r = actor.radius, step = 1 / 30;
  const point = { x: actor.x, y: actor.y, radius: r };
  const path = [[point.x, point.y]];
  let time = g.time + Math.ceil(Math.max(0, c.wait) / step) * step;
  for (let left = c.ttl; left > 0; left -= step) {
    const { x, y } = point;
    point.x += c.vx * step; point.y += c.vy * step;
    moveAgainstObstacles(point, x, y, r);
    keepEnemyOutsideCamp(point);
    time += step;
    constrainActor(point, playerArena(time, g.rules?.duration), r);
    const b = path.at(-1), a = path.at(-2);
    const dx = point.x - b[0], dy = point.y - b[1];
    if (Math.hypot(dx, dy) < 1e-6) continue;
    // Drop straight intermediate points, keep every turn.
    if (a && Math.abs((b[0]-a[0])*dy-(b[1]-a[1])*dx) < 1e-6 &&
        (b[0]-a[0])*dx+(b[1]-a[1])*dy > 0) path.pop();
    path.push([point.x, point.y]);
  }
  return { ...fx, attack: 'charge', enemy: true, sourceId: actor.id,
    ttl: c.wait > 0 ? c.wait : c.ttl, x: actor.x, y: actor.y,
    x2: point.x, y2: point.y, radius: r, chargePath: path.length > 2 ? path : undefined };
}
function chargeRoutes(g) {
  const routes = [];
  for (const actor of g.enemies) {
    if (actor.hp > 0 && actor.charge?.wait <= 0 && actor.charge.ttl > 0)
      routes.push(chargeView(g, actor, {kind:'chargeRoute', id:'route:'+actor.id}));
  }
  return routes;
}
function warningView(g, fx) {
  const h = warningClocks.get(fx);
  if (h) {
    if (h.cancelled || h.ttl <= 0) return null;
    return { ...fx, ttl: h.ttl, attack: h.kind, double: h.double };
  }
  // A moving bomber or a queued charge may be pushed by another body.
  if (fx.kind === 'telegraph' && fx.enemy && fx.sourceId) {
    const actor = g.enemies.find(e => e.id === fx.sourceId && e.hp > 0);
    if (!actor) return null;
    const c = actor.charge;
    if (c) return c.wait > 0 ? chargeView(g, actor, fx) : null;
    if (actor.fuse !== undefined) return { ...fx, attack: 'fuse', ttl: actor.fuse, x: actor.x, y: actor.y };
    return null; // Lost its target or was interrupted while winding up.
  }
  return { ...fx };
}
function warnAftershock(g, boss, point, dt) {
  if (g.preset !== 'standard' || g.difficulty === 'beginner' || g.time < 450 || boss.kind !== 'boss' || boss.isShowcaseBoss) return;
  const radius = 96, ttl = 1.4;
  const exposed = g.players.some(p => !p.isBot && !p.dead && !inCamp(p) && dist2(p, point) < (radius + 16) ** 2 &&
    (p.metaLevel > 1 || p.stars > 0) && SLOTS.every(slot => p.runGear[slot.id]));
  if (!exposed) return;
  const { x, y } = point, sourceId = boss.id, season = boss.season;
  // updateAreas visits newly appended hazards this frame. Keep impact in sync with the warning.
  warnHazard(g, { kind: 'blast', sourceId, season, x, y, radius, ttl: ttl + dt, damage: boss.damage * .9 }, 'telegraph', {ttl,  enemy: true, sourceId, season });
}
function bossAttack(g, e, target, dt) {
  const big = e.kind === 'boss', angry = e.hp < e.maxHp * .5;
  e.spriteAttackUntil=g.elapsed+.45;
  const angle = Math.atan2(target.y - e.y, target.x - e.x);
  const next = (e.phase + 1) % 5;
  if (next === 4 || next === 0) {
    // Keep the original pacing for stage presentations and beginner difficulty.
    const timer = g.preset === 'standard' && g.difficulty !== 'beginner' ? e : g;
    if (g.elapsed < (timer.bossSpecialReadyAt || 0)) { e.attackCd = cooldown(1); return; }
    timer.bossSpecialReadyAt = g.elapsed + cooldown(5);
  }
  e.phase++;
  e.attackCd = cooldown(big ? (angry ? 2.6 : 3.5) : 4.1);
  if(e.phase%5===4){
    const ttl=1.4,radius=big?180:140;
    e.airborneUntil=g.elapsed+ttl;e.castingUntil=e.airborneUntil;e.charge=null;
    warnHazard(g, {kind:'bossSlam',sourceId:e.id,season:e.season,x:target.x,y:target.y,radius,ttl,damage:e.damage*1.3}, 'slamWarning', {sourceId:e.id,enemy:true,season:e.season});
  }else if(e.phase%5===0){
    const ttl=1.4;e.castingUntil=g.elapsed+ttl;
    warnHazard(g, {kind:'bossWave',sourceId:e.id,season:e.season,x:e.x,y:e.y,radius:0,ttl,damage:e.damage*.85}, 'waveWarning', {radius:240, sourceId:e.id,enemy:true});
  } else if (e.phase % 5 === 1) {
    warnAftershock(g, e, target, dt);
    const summer = e.season === 'summer', winter = e.season === 'winter';
    const count = summer ? (big ? 11 : 7) : (big ? (angry ? 22 : 16) : 12) + (winter ? 4 : 0);
    for (let i = 0; i < count; i++) projectile(g, e, summer ? angle + (i - (count - 1) / 2) * .16 : i * TAU / count + e.phase * .24, e.damage * .65, { kind: 'enemy', enemy: true, speed: summer ? 230 : winter ? 122 : big ? 178 : 155, radius: winter ? 12 : big ? 9 : 7, ttl: winter ? 6 : 5, slow: winter ? 1.4 : 0, season: e.season });
    if (e.season === 'autumn') {
      for (let i = 0; i < (big ? 5 : 3); i++) {
        const summoned = spawnEnemy(g, i === 0 ? 'tank' : 'fast');
        if (summoned) { summoned.x = e.x + Math.cos(i * 2.1) * 100; summoned.y = e.y + Math.sin(i * 2.1) * 100;constrainActor(summoned,gameArena(g),summoned.radius);summoned.homeX=summoned.x;summoned.homeY=summoned.y;effect(g, 'spawn', summoned.x, summoned.y, 38, .6); }
      }
    }
    effect(g, 'spawn', e.x, e.y, e.radius * 1.3, .5, { enemy: true, season: e.season });
  } else if (e.phase % 5 === 2) {
    for (const p of living(g)) {
      const spring = e.season === 'spring', summer = e.season === 'summer', winter = e.season === 'winter';
      const radius = (big ? 125 : 85) * (spring ? .7 : winter ? 1.25 : 1), ttl = winter ? 1.5 : 1.15;
      const spots = spring ? [{ x: p.x - 90, y: p.y }, { x: p.x + 90, y: p.y }, { x: p.x, y: p.y + 110 }] : summer ? [{ x: p.x, y: p.y }, { x: p.x + p.facingX * 145, y: p.y + p.facingY * 145 }] : [p];
      for (const spot of spots) {
        warnHazard(g, { kind: 'blast', sourceId:e.id, season:e.season, x: spot.x, y: spot.y, radius, ttl, damage: e.damage * 1.1, slow: winter ? 1.8 : spring ? .9 : 0 }, 'telegraph', { enemy: true, sourceId:e.id, season: e.season });
      }
    }
  } else {
    e.charge = { wait: .85, waitTotal: .85, ttl: .72, vx: Math.cos(angle) * (big ? 650 : 540), vy: Math.sin(angle) * (big ? 650 : 540) };
    effect(g, 'telegraph', e.x, e.y, e.radius, .85, { enemy: true, sourceId:e.id, x2: e.x + Math.cos(angle) * 460, y2: e.y + Math.sin(angle) * 460 });
    if (big) for (let i = -2; i <= 2; i++) projectile(g, e, angle + i * .19, e.damage * .65, { enemy: true, kind: 'enemy', speed: 225, ttl: 4, radius: 8 });
  }
}
function specialAttack(g,e,target){
  const winter=e.season==='winter',angle=Math.atan2(target.y-e.y,target.x-e.x);
  e.attackCd=cooldown(5.5);
  if(e.style==='leaper'||e.style==='trap'){
    const count=e.style==='trap'?2:1;
    for(let i=0;i<count;i++){
      const x=clamp(target.x+(i?80:0),35,WORLD.width-35),y=clamp(target.y+(i?-60:0),35,WORLD.height-35),radius=e.style==='trap'?65:55;
      warnHazard(g, {kind:e.style==='leaper'?'leap':'blast',x,y,radius,ttl:1.1,damage:e.damage,slow:winter?1:0,season:e.season,sourceId:e.id}, 'telegraph', {enemy:true,season:e.season,sourceId:e.id,snare:winter});
    }
    e.castingUntil=g.elapsed+1.1;
  }else if(e.style==='sniper'){
    warnHazard(g, {kind:'snipe',x:e.x,y:e.y,angle,radius:5,ttl:1,damage:e.damage,season:e.season,sourceId:e.id,double:e.season==='autumn'}, 'telegraph', {radius:9, enemy:true,season:e.season,sourceId:e.id,x2:e.x+Math.cos(angle)*700,y2:e.y+Math.sin(angle)*700});e.castingUntil=g.elapsed+1;
  }else if(e.style==='healer'){
    for(const other of g.enemies)if(other.hp>0&&other.kind!=='boss'&&other.kind!=='mini'&&dist2(e,other)<190**2)other.hp=Math.min(other.maxHp,other.hp+12);
    effect(g,'enemyHeal',e.x,e.y,190,.7);e.castingUntil=g.elapsed+.5;e.attackCd=cooldown(7);
  }else if(e.style==='splitter'){
    e.speed=100;e.attackCd=cooldown(7);effect(g,'spawn',e.x,e.y,30,.35);
  }else{
    const count=e.style==='spiral'?(winter?10:8):e.style==='orbiter'?2:winter?5:3;
    e.phase++;
    for(let i=0;i<count;i++)projectile(g,e,e.style==='spiral'?i*TAU/count+e.phase*.35:angle+(i-(count-1)/2)*.2,e.damage*.7,{enemy:true,kind:'enemy',speed:winter?130:175,radius:6,ttl:4,slow:winter?.7:0});
    effect(g,'enemyCast',e.x,e.y,35,.4,{variant:e.variant});
  }
}
function updateEnemies(g, dt) {
  for (const e of g.enemies) {
    if (e.hp <= 0) continue;
    const moveStartX=e.x,moveStartY=e.y;
    refreshEnemyGrowth(g,e);
    if((e.airborneUntil||0)>g.elapsed)continue;
    keepEnemyOutsideCamp(e);
    e.slow = Math.max(0, e.slow - dt); e.frozen = Math.max(0, e.frozen - dt); e.vulnerable = Math.max(0, e.vulnerable - dt);
    const boss = e.kind === 'mini' || e.kind === 'boss';
    const aggroRange=boss?1500:1050;
    let target = activeAdventurers(g).filter(p=>dist2(p,e)<=aggroRange**2).sort((a,b)=>dist2(a,e)-dist2(b,e))[0]||null;
    if (!target) {
      e.charge=null;delete e.fuse;e.castingUntil=0;
      const homeDx=(e.homeX??e.x)-e.x,homeDy=(e.homeY??e.y)-e.y,homeDistance=Math.hypot(homeDx,homeDy);
      if(homeDistance>3){const returnSpeed=e.speed*.55;e.x+=homeDx/homeDistance*returnSpeed*dt;e.y+=homeDy/homeDistance*returnSpeed*dt;moveAgainstObstacles(e,moveStartX,moveStartY,e.radius);constrainActor(e,gameArena(g),e.radius);}
      continue;
    }
    const lure=g.decoys.find(d=>d.ttl>0&&dist2(d,e)<420**2);if(lure&&e.kind!=='mini'&&e.kind!=='boss')target=lure;
    const dx = target.x - e.x, dy = target.y - e.y, distance = Math.hypot(dx, dy) || 1;
    e.angle = Math.atan2(dy, dx);
    if(e.comboPartner&&!g.enemies.some(partner=>partner.id===e.comboPartner&&partner.hp>0&&partner.frozen<=0)){e.charge=null;e.comboPartner=null;e.attackCd=Math.max(e.attackCd,cooldown(1));g.effects=g.effects.filter(fx=>fx.sourceId!==e.id);}
    if (e.frozen > 0) {
      // Freezing interrupts a committed special attack; recovery gets a fresh warning.
      if (e.charge || e.fuse !== undefined) {
        e.charge=null;delete e.fuse;e.attackCd=Math.max(e.attackCd,cooldown(1));
        g.effects=g.effects.filter(fx=>fx.sourceId!==e.id);
      }
      continue;
    }
    let speed = e.speed * (e.slow > 0 ? .5 : 1) * (e.frozen > 0 ? 0 : 1);
    if ((['ranged','summoner','hexer','laser','venom'].includes(e.kind)) && distance < 310) speed *= distance < 205 ? -.5 : 0;
    if (e.fuse !== undefined) {
      e.fuse -= dt;
      if (e.fuse <= 0) {
        for(const pet of g.pets)if(dist2(e,pet)<(e.radius+pet.radius)**2)hurtPet(g,pet,e.damage,e.season);
    for (const p of g.players) if (!p.dead && dist2(e, p) < 116 ** 2) hurtPlayer(g, p, e.damage,0,e.season);
        effect(g, 'hit', e.x, e.y, 100, .45, {enemy:true}); e.hp = 0; e.selfDestructed = true;
      }
      continue;
    }
    if (e.charge) {
      if (e.charge.wait > 0) { e.charge.wait -= dt; speed = 0; }
      else { e.x += e.charge.vx * dt; e.y += e.charge.vy * dt; e.charge.ttl -= dt; speed = 0; if (e.charge.ttl <= 0) {e.charge = null;e.comboPartner=null;} }
    }
    if(e.kind==='special'&&e.style==='orbiter'){e.x+=Math.cos(e.angle+Math.PI/2)*85*dt;e.y+=Math.sin(e.angle+Math.PI/2)*85*dt;if(distance<280)speed*=.15;}
    if((e.castingUntil||0)>g.elapsed)speed=0;
    if (distance > e.radius + 15 || e.kind === 'ranged') { e.x += dx / distance * speed * dt; e.y += dy / distance * speed * dt; }
    moveAgainstObstacles(e,moveStartX,moveStartY,e.radius);
    keepEnemyOutsideCamp(e);
    e.x = clamp(e.x, e.radius, WORLD.width - e.radius); e.y = clamp(e.y, e.radius, WORLD.height - e.radius);
    constrainActor(e,gameArena(g),e.radius);
    e.attackCd -= dt;
    if (e.attackCd <= 0 && distance < 950) {
      e.spriteAttackUntil=g.elapsed+.35;
      if (boss) {if(distance<700&&!inCamp(target))bossAttack(g, e, target, dt);}
      else if(e.kind==='laser'){
        const x2=e.x+Math.cos(e.angle)*700,y2=e.y+Math.sin(e.angle)*700;
        warnHazard(g, {kind:'laser',x:e.x,y:e.y,x2,y2,radius:15,ttl:1.2,damage:e.damage,season:e.season,sourceId:e.id}, 'telegraph', {enemy:true,season:e.season,sourceId:e.id,x2,y2});e.attackCd=cooldown(5.5);e.castingUntil=g.elapsed+2.6;
      }else if(e.kind==='venom'){
        warnHazard(g, {kind:'poison',season:e.season,x:target.x,y:target.y,radius:72,ttl:1,damage:e.damage*.5}, 'telegraph', {enemy:true,poison:true});effect(g,'venomToss',e.x,e.y,12,1,{x2:target.x,y2:target.y});e.attackCd=cooldown(3.6);
      }
      else if(e.kind==='special')specialAttack(g,e,target);
      else if (e.kind === 'hexer') {
        const charger=g.enemies.find(other=>other.kind==='charger'&&other.hp>0&&!other.charge&&other.frozen<=0&&dist2(e,other)<440**2&&dist2(other,target)<600**2);
        const delay=charger?1.15:1.25;
        warnHazard(g, {kind:'snare',x:target.x,y:target.y,radius:82,ttl:delay,damage:0,slow:1.5,season:e.season,sourceId:e.id,partnerId:charger?.id}, 'telegraph', {enemy:true,season:e.season,sourceId:e.id,partnerId:charger?.id,snare:true});
        e.attackCd=cooldown(8);e.castingUntil=g.elapsed+delay;
        if(charger){
          const angle=Math.atan2(target.y-charger.y,target.x-charger.x);
          charger.charge={wait:1.65,waitTotal:1.65,ttl:.85,vx:Math.cos(angle)*340,vy:Math.sin(angle)*340};charger.comboPartner=e.id;charger.attackCd=cooldown(7);
          effect(g,'telegraph',charger.x,charger.y,24,1.65,{enemy:true,sourceId:charger.id,x2:charger.x+Math.cos(angle)*289,y2:charger.y+Math.sin(angle)*289});
          effect(g,'enemyLink',e.x,e.y,30,1.6,{x2:charger.x,y2:charger.y,label:'藤缚冲阵',season:e.season,sourceId:e.id});
        }
      } else if (e.kind === 'ranged') {
        const spread = e.season === 'summer' ? [-.18, 0, .18] : [0];
        for (const offset of spread) projectile(g, e, e.angle + offset, e.damage, { enemy: true, kind: 'enemy', speed: e.season === 'winter' ? 155 : 205, radius: 6, ttl: 3.8, slow: e.season === 'winter' ? .7 : 0 });
        const warden=g.enemies.find(other=>other.kind==='warden'&&other.hp>0&&other.frozen<=0&&(other.guardBrokenUntil||0)<=g.elapsed&&dist2(e,other)<140**2);
        if(warden){
          const angle=e.angle;effect(g,'enemyLink',warden.x,warden.y,25,1,{x2:e.x,y2:e.y,label:'护阵齐射',season:e.season,sourceId:e.id});
          warnHazard(g, {kind:'volley',x:e.x,y:e.y,angle,ttl:1,damage:e.damage,season:e.season,sourceId:e.id,partnerId:warden.id}, 'telegraph', {radius:14, enemy:true,season:e.season,sourceId:e.id,x2:e.x+Math.cos(angle)*430,y2:e.y+Math.sin(angle)*430});
        }
        e.attackCd = cooldown(3.8);
      } else if (e.kind === 'charger' && !e.charge && distance < 540) {
        e.charge = {wait:.95, waitTotal:.95, vx:Math.cos(e.angle)*340, vy:Math.sin(e.angle)*340, ttl:.85};
        effect(g, 'telegraph', e.x, e.y, 24, .95, {enemy:true,season:e.season,sourceId:e.id,x2:e.x+Math.cos(e.angle)*289,y2:e.y+Math.sin(e.angle)*289});
        e.attackCd = cooldown(5.5);
      } else if (e.kind === 'bomber' && distance < 135) {
        e.fuse = 1.25;
        effect(g, 'telegraph', e.x, e.y, 100, 1.25, {enemy:true,season:e.season,sourceId:e.id});
      } else if (e.kind === 'summoner' && distance < 750) {
        const children = g.enemies.filter(child => child.summonerId === e.id && child.hp > 0);
        for (let i=children.length; i<2; i++) {
          const child = spawnEnemy(g, 'fast');
          if(child) {const angle = i * Math.PI + e.angle;child.x=e.x+Math.cos(angle)*45;child.y=e.y+Math.sin(angle)*45;constrainActor(child,gameArena(g),child.radius);child.homeX=child.x;child.homeY=child.y;child.summonerId=e.id;child.xp=0;effect(g,'spawn',child.x,child.y,28,.8);}
        }
        effect(g, 'summon', e.x, e.y, 75, .8);e.attackCd=cooldown(9);
      }
    }
    for(const pet of g.pets)if(dist2(e,pet)<(e.radius+pet.radius)**2)hurtPet(g,pet,e.damage,e.season);
    for (const p of g.players) if (!p.dead && dist2(e, p) < (e.radius + 16) ** 2) hurtPlayer(g, p, e.damage,0,e.season);
  }
}
function updateProjectiles(g, dt) {
  for (const b of g.projectiles) {
    b.ttl -= dt;
    if (b.ttl <= 0) {if(b.kind==='seed')burstSeed(g,b);continue;}
    if(b.enduring)for(const [enemyId,until] of b.hitTimes)if(until<=g.elapsed){b.hit.delete(enemyId);b.hitTimes.delete(enemyId);}
    if(b.echo){
      const owner=g.players.find(p=>p.id===b.ownerId);
      if(!owner||owner.dead){b.ttl=0;continue;}
      const edge=b.x<=b.radius||b.y<=b.radius||b.x>=WORLD.width-b.radius||b.y>=WORLD.height-b.radius;
      if(!b.returning&&b.returns<b.maxReturns&&(b.travel>=360||edge)){b.returning=true;b.returns++;b.hit.clear();}
      if(b.returning){
        if(dist2(b,owner)<(420*dt+18)**2){b.returning=false;b.travel=0;b.hit.clear();b.x=owner.x;b.y=owner.y;b.angle=aimTarget(g,owner).angle;}
        else b.angle=Math.atan2(owner.y-b.y,owner.x-b.x);
        b.vx=Math.cos(b.angle)*420;b.vy=Math.sin(b.angle)*420;
      }
      if(!b.returning)b.travel+=Math.hypot(b.vx,b.vy)*dt;
    }
    if (b.homing && !b.enemy) {
      const owner=g.players.find(p=>p.id===b.ownerId);
      let target = b.targetId ? attackTargets(g,owner).find(e => e.id === b.targetId && attackable(e) && !b.hit.has(e.id)) : null;
      if (!target && b.targetId) b.targetId = null;
      if (!target) target = nearest(g, b, 340, b.hit);
      if (target) {
        const desired = Math.atan2(target.y - b.y, target.x - b.x), delta = Math.atan2(Math.sin(desired - b.angle), Math.cos(desired - b.angle));
        const turn = b.targetId ? 6.5 : 4.4;
        b.angle += clamp(delta, -dt * turn, dt * turn);
        const speed = Math.hypot(b.vx, b.vy); b.vx = Math.cos(b.angle) * speed; b.vy = Math.sin(b.angle) * speed;
      }else if(b.enduring){
        const owner=g.players.find(p=>p.id===b.ownerId);if(owner){const a=g.elapsed*1.6;b.angle=Math.atan2(owner.y+Math.sin(a)*80-b.y,owner.x+Math.cos(a)*80-b.x);b.vx=Math.cos(b.angle)*390;b.vy=Math.sin(b.angle)*390;}
      }
    }
    const previous={x:b.x,y:b.y};
    b.x += b.vx * dt; b.y += b.vy * dt;
    if(b.kind==='shadowArrow'||b.kind==='shadowOrb'||b.enduring){b.x=clamp(b.x,b.radius,WORLD.width-b.radius);b.y=clamp(b.y,b.radius,WORLD.height-b.radius);}
    if(b.enemy&&g.zones.some(z=>z.kind==='corridor'&&z.ttl>0&&segmentDistance(b,z,{x:z.x2,y:z.y2})<z.radius)){b.ttl=0;continue;}
    if (b.enemy) {
      if(segmentBlockedByObstacle(previous,b,b.radius))b.ttl=0;
      for (const p of g.players) if (b.ttl>0&&!p.dead && projectileHits(p,previous,b,b.radius+(p.radius||16))) { hurtPlayer(g, p, b.damage, b.slow || 0,b.season); b.ttl = 0; break; }
      if(b.ttl>0)for(const pet of g.pets)if(pet.hp>0&&projectileHits(pet,previous,b,b.radius+pet.radius)){hurtPet(g,pet,b.damage,b.season);b.ttl=0;break;}
    } else {
      if(stopFriendlyProjectileAtObstacle(previous,b)){
        b.ttl=0;
        if(b.kind==='seed')burstSeed(g,b);
        continue;
      }
      const p = g.players.find(p => p.id === b.ownerId);
      for (const e of attackTargets(g,p)) if (attackable(e) && !b.hit.has(e.id) && projectileHits(e,previous,b,b.radius+e.radius)) {
        if(b.kind==='seed'){burstSeed(g,b);break;}
        hurtEnemy(g, e, b.damage, p, b.kind); b.hit.add(e.id); b.pierce--;
        if(b.enduring)b.hitTimes.set(e.id,g.elapsed+1);
        if(b.freeze)interruptOrdinary(g,e,b.freeze);
        if (b.pierce <= 0) { b.ttl = 0; break; }
      }
    }
  }
  g.projectiles = g.projectiles.filter(b => b.ttl > 0 && b.x > -50 && b.y > -50 && b.x < WORLD.width + 50 && b.y < WORLD.height + 50);
}
function stopFriendlyProjectileAtObstacle(previous, projectile){
  if(projectile.kind==='bat'||projectile.enduring)return false;
  if(!segmentBlockedByObstacle(previous,projectile,projectile.radius))return false;
  const dx=projectile.x-previous.x,dy=projectile.y-previous.y;
  let low=0,high=1;
  for(let i=0;i<14;i++){
    const mid=(low+high)/2,point={x:previous.x+dx*mid,y:previous.y+dy*mid};
    if(segmentBlockedByObstacle(previous,point,projectile.radius))high=mid;else low=mid;
  }
  projectile.x=previous.x+dx*low;projectile.y=previous.y+dy*low;
  return true;
}
function updateAreas(g, dt) {
  for (const z of g.zones) {
    z.ttl -= dt;
    if ('pulse' in z) z.pulse -= dt;
    if(z.ttl<=0)continue;
    if(z.kind==='shockwave'){
      if(!g.enemies.some(e=>e.id===z.sourceId&&e.hp>0)){z.ttl=0;continue;}
      const previous=z.radius;z.sweepFrom=previous;z.radius+=900*dt;
      for(const p of g.players){const distance=Math.hypot(p.x-z.x,p.y-z.y);if(!p.dead&&!z.hit.has(p.id)&&distance>=previous-46&&distance<=z.radius+46){z.hit.add(p.id);hurtPlayer(g,p,z.damage,0,z.season);}}
      continue;
    }
    if(z.kind==='laserBeam'||z.kind==='poisonPool'){
      if(z.sourceId&&!g.enemies.some(e=>e.id===z.sourceId&&e.hp>0&&e.frozen<=0)){z.ttl=0;continue;}
      if(z.pulse<=0){z.pulse=.7;const hit=p=>z.kind==='laserBeam'?!segmentBlockedByObstacle(z,p,z.radius)&&segmentDistance(p,z,{x:z.x2,y:z.y2})<z.radius+(p.radius||16):dist2(p,z)<(z.radius+(p.radius||16))**2;
        for(const p of g.players)if(!p.dead&&hit(p))hurtPlayer(g,p,z.damage,z.kind==='poisonPool'?.8:0,z.season);
        for(const p of g.pets)if(hit(p))hurtPet(g,p,z.damage,z.season);
      }continue;
    }
    if(z.kind==='corridor'){
      const end={x:z.x2,y:z.y2};g.projectiles=g.projectiles.filter(b=>!b.enemy||segmentDistance(b,z,end)>z.radius);
      if(z.pulse<=0){z.pulse=.35;for(const e of g.enemies)if(e.hp>0&&segmentDistance(e,z,end)<z.radius+e.radius)interruptOrdinary(g,e,.25);}
      continue;
    }
    if(z.kind==='garden'){
      if(z.pulse<=0){z.pulse=.65;const owner=g.players.find(p=>p.id===z.ownerId);
        for(const p of g.players)if(!p.dead&&dist2(p,z)<z.radius**2)healPlayer(g,p,z.healing??5);
        for(const e of g.enemies)if(e.hp>0&&dist2(e,z)<(z.radius+e.radius)**2){e.slow=1;if(z.damage)hurtEnemy(g,e,z.damage,owner,'garden');else resolvePlayerCombo(g,e,owner,'garden');if(e.kind!=='mini'&&e.kind!=='boss')e.frozen=Math.max(e.frozen,.2);}
      }continue;
    }
    if(z.kind==='flower'){
      if(z.pulse<=0){z.pulse=.5;const owner=g.players.find(p=>p.id===z.ownerId);for(const e of attackTargets(g,owner))if(attackable(e)&&dist2(e,z)<(z.radius+e.radius)**2)hurtEnemy(g,e,z.damage,owner,'flower');}
      continue;
    }
    if(z.kind==='thorns'){
      if(z.pulse<=0){z.pulse=.5;const owner=g.players.find(p=>p.id===z.ownerId);for(const e of attackTargets(g,owner))if(attackable(e)&&dist2(e,z)<(z.radius+e.radius)**2){hurtEnemy(g,e,z.damage,owner,'thorns');e.slow=Math.max(e.slow,.6);}}
      continue;
    }
    if (z.pulse <= 0) {
      z.pulse = .5;
      const owner = g.players.find(p => p.id === z.ownerId);
      for (const e of attackTargets(g,owner)) if (attackable(e) && dist2(z, e) < (z.radius + e.radius) ** 2) {
        hurtEnemy(g, e, z.damage, owner, 'frost'); e.slow = 1;e.frostOwner=z.ownerId;e.frostUntil=g.elapsed+1.2;
        if (z.branch === 'glacier' && e.kind !== 'mini' && e.kind !== 'boss') e.frozen = .3;
        if (z.branch === 'winter') e.vulnerable = 1.2;
      }
    }
  }
  g.zones = g.zones.filter(z => z.ttl > 0);
  for (const h of g.hazards) {
    if(h.sourceId&&!g.enemies.some(e=>e.id===h.sourceId&&e.hp>0&&e.frozen<=0)){h.cancelled=true;g.effects=g.effects.filter(fx=>fx.sourceId!==h.sourceId);continue;}
    if(h.partnerId&&!g.enemies.some(e=>e.id===h.partnerId&&e.hp>0&&e.frozen<=0&&(e.kind!=='warden'||(e.guardBrokenUntil||0)<=g.elapsed))){h.cancelled=true;g.effects=g.effects.filter(fx=>fx.sourceId!==h.sourceId);continue;}
    h.ttl -= dt;
    if (h.ttl > 0) continue;
    if(h.kind==='bossWave'){
      g.zones.push({...h,id:id(g,'wave'),kind:'shockwave',radius:0,ttl:7,maxTtl:7,hit:new Set()});
    }else if(h.kind==='bossSlam'){
      const source=g.enemies.find(e=>e.id===h.sourceId);if(source){source.x=h.x;source.y=h.y;source.airborneUntil=0;source.attackCd=Math.max(source.attackCd,cooldown(1.2));}
      for(const p of g.players)if(dist2(p,h)<(h.radius+22)**2)hurtPlayer(g,p,h.damage,0,h.season);
      if (source?.hp > 0) warnAftershock(g, source, h, dt);
      effect(g,'landing',h.x,h.y,h.radius,.6);
    }else if(h.kind==='laser'||h.kind==='poison'){
      const duration=h.kind==='laser'?1.4:4;
      g.zones.push({...h,id:id(g,'hostile'),kind:h.kind==='laser'?'laserBeam':'poisonPool',ttl:duration,maxTtl:duration,pulse:0});
    }else if(h.kind==='leap'){for(const pet of g.pets)if(dist2(pet,h)<(h.radius+pet.radius)**2)hurtPet(g,pet,h.damage,h.season);const source=g.enemies.find(e=>e.id===h.sourceId&&e.hp>0);if(source){source.x=h.x;source.y=h.y;}for(const p of g.players)if(dist2(p,h)<(h.radius+16)**2)hurtPlayer(g,p,h.damage,h.slow||0,h.season);effect(g,'landing',h.x,h.y,h.radius,.5);
    }else if(h.kind==='snipe'){projectile(g,h,h.angle,h.damage,{enemy:true,kind:'enemy',speed:430,radius:5,ttl:2});if(h.double)projectile(g,h,h.angle+.09,h.damage,{enemy:true,kind:'enemy',speed:400,radius:5,ttl:2});
    }else if(h.kind==='volley'){
      for(const offset of [-.2,0,.2])projectile(g,h,h.angle+offset,h.damage,{enemy:true,kind:'enemy',speed:195,ttl:3.5,radius:7});
    } else if (h.kind === 'moon') {
      const p = g.players.find(p => p.id === h.ownerId);
      for (const e of attackTargets(g,p)) if (attackable(e) && dist2(h, e) < (h.radius + e.radius) ** 2) hurtEnemy(g, e, h.damage * (h.execute && e.hp / e.maxHp < .35 ? 1.65 : 1), p, 'moon');
      effect(g, 'moon', h.x, h.y, h.radius, .45);
    } else {
      for(const pet of g.pets)if(dist2(h,pet)<(h.radius+pet.radius)**2)hurtPet(g,pet,h.damage,h.season);
      for (const p of g.players) if (!p.dead && dist2(h, p) < (h.radius + 16) ** 2) hurtPlayer(g, p, h.damage, h.slow || 0,h.season);
      effect(g, 'hit', h.x, h.y, h.radius, .4, { enemy: true });
    }
  }
  g.hazards = g.hazards.filter(h => h.ttl > 0&&!h.cancelled);
}
function addPickup(g, x, y, kind, value) {
  if (g.pickups.length >= MAX_PICKUPS) {
    const existing = g.pickups.find(p => p.kind === kind);
    if (existing) { existing.value += value; return; }
    if (kind === 'xp') { addXp(g, value); return; }
    if (kind === 'coin') { awardGold(g,value); return; }
    return;
  }
  g.pickups.push({ id: id(g, 'l'), x, y, kind, value, age: 0 });
}
function finish(g, victory) {
  if (g.status !== 'playing') return;
  g.status = victory ? 'victory' : 'defeat';
  const diff = DIFFICULTIES[g.difficulty];
  const dur = g.rules?.duration || RUN_RULES.duration;
  const bossTotal = g.rules?.bossCount || RUN_RULES.bossCount;
  // A director close retains the existing end-state protocol but earns no completion bonus.
  g.reward = g.stageComplete ? 0 : money(victory ? g.coins + (300 + g.stage * 30) * diff.reward : g.coins * .65 + Math.min(g.time, dur) / 60 * 3);
  const message = g.stageComplete ? '舞台演示结束 · 进度不入档' : victory ? `已击败全部 ${bossTotal} 位主线首领，通关！` : '本局结束 · 欢迎再来一局';
  setNotice(g, message, Infinity, 3);
  for (const p of g.players) { p.choices = []; p.dashQueued = false; }
}
function collectDeaths(g) {
  for (const e of g.enemies) {
    if (e.hp > 0) continue;
    g.kills++;
    if(e.scheduledBoss){g.bossKills++;const entry=g.bossLog.find(b=>b.id===e.id);if(entry)entry.defeated=true;g.finalKilled=g.bossKills>=(g.rules?.bossCount||RUN_RULES.bossCount);}
    if(e.kind==='venom'){
      warnHazard(g, {kind:'venomDeath',season:e.season,x:e.x,y:e.y,radius:110,ttl:.9,damage:e.damage*1.6}, 'telegraph', {enemy:true,poison:true});
    }
    if(e.style==='splitter'&&!e.summonerId)for(let i=0;i<3;i++){const child=spawnEnemy(g,'fast');if(child){child.x=e.x+Math.cos(i*TAU/3)*30;child.y=e.y+Math.sin(i*TAU/3)*30;constrainActor(child,gameArena(g),child.radius);child.homeX=child.x;child.homeY=child.y;child.summonerId=e.id;child.xp=0;effect(g,'spawn',child.x,child.y,22,.5);}}
    if(e.monumentSiteId){
      const site=EXPLORATION_SITES.find(site=>site.id===e.monumentSiteId),gold=Math.round((site?.reward||90)*DIFFICULTIES[g.difficulty].reward);addPickup(g,e.x,e.y,'coin',gold);addXp(g,e.xp);
      setNotice(g,`${site?.name||'探索碑'}挑战完成 · 掉${gold}金币，全队每人同额`,6,1);
    } else if(e.fieldBoss){
      const gold=Math.round(50*DIFFICULTIES[g.difficulty].reward);addPickup(g,e.x,e.y,'coin',gold);addXp(g,e.xp);
      setNotice(g,`野外Boss已击败 · 掉${gold}金币，全队每人同额`,6,1);
    } else if (e.kind === 'mini') {
      g.miniKilled = true;
      addXp(g, e.xp);
      for (const p of g.players) if (!p.dead) healPlayer(g,p,p.maxHp*.4);
      setNotice(g, '击败小首领 · 全队获得220经验，并恢复生命！', 10);
      effect(g, 'heal', e.x, e.y, 200, 1);
    } else if (e.kind === 'boss') {
      addXp(g,e.xp);
    } else if (!e.selfDestructed && !e.summonerId) {
      addPickup(g, e.x, e.y, 'xp', e.xp);
      const goldByTier = [0.1, 0.2, 0.4];
      addPickup(g, e.x + 8, e.y - 6, 'coin', goldByTier[Math.max(0, Math.min(2, e.tier ?? 0))]);
      if (random(g) < .045) addPickup(g, e.x - 8, e.y + 6, 'heal', 12);
    }
    effect(g, 'hit', e.x, e.y, e.radius * 1.6, .3, { death: true });
  }
  g.enemies = g.enemies.filter(e => e.hp > 0);
}
function updatePickups(g, dt) {
  for (const item of g.pickups) {
    item.age += dt;
    const p = nearestPlayer(g, item);
    if (!p) continue;
    const distance = Math.sqrt(dist2(p, item));
    if (distance < (p.equipment.includes('gatherPendant')?(item.kind==='coin'?350:260):item.kind==='coin'?270:180) || item.age > 12) {
      const travel = (430 + item.age * 30) * dt;
      if (distance < 27 + travel) {
        if (item.kind === 'xp') addXp(g, item.value);
        else if (item.kind === 'coin') awardGold(g,item.value);
        else healPlayer(g,p,item.value);
        item.collected = true;
      } else { item.x += (p.x - item.x) / distance * travel; item.y += (p.y - item.y) / distance * travel; }
    }
  }
  g.pickups = g.pickups.filter(p => !p.collected);
}
function updatePlayers(g, dt) {
  for (const p of g.players) {
    if (p.dead) continue;
    const moveStartX=p.x,moveStartY=p.y;
    p.gearShieldCd=Math.max(0,p.gearShieldCd-dt);p.gearFxCd=Math.max(0,p.gearFxCd-dt);p.gearHealCd=Math.max(0,p.gearHealCd-dt);
    for(const slot of ['primary','secondary','utility'])p.abilityCooldowns[slot]=Math.max(0,p.abilityCooldowns[slot]-dt);
    p.shieldTime=Math.max(0,p.shieldTime-dt);if(!p.shieldTime)p.shield=0;
    p.signalCd=Math.max(0,p.signalCd-dt);p.actionTime=Math.max(0,p.actionTime-dt);p.attackPose=Math.max(0,p.attackPose-dt);if(p.input.x||p.input.y)p.walkTime+=dt;
    p.dashCd = Math.max(0, p.dashCd - dt); p.invulnerable = Math.max(0, p.invulnerable - dt); p.hurtCd = Math.max(0, p.hurtCd - dt); p.slow = Math.max(0, p.slow - dt);
    p.hp = Math.min(p.maxHp, p.hp + p.regen * dt);
    if (p.input.x || p.input.y) { p.facingX = p.input.x; p.facingY = p.input.y; }
    if (p.dashQueued) {
      if (p.dashCd <= 0) {
        if(p.equipment.includes('windBoots'))g.zones.push({id:id(g,'gearWind'),kind:'frost',x:p.x,y:p.y,radius:80,ttl:1.3,pulse:0,damage:0,branch:null,ownerId:p.id});
        p.dashTime = .19; p.dashCd = cooldown(3.8); p.invulnerable = Math.max(p.invulnerable,.8);
        const length = Math.hypot(p.facingX, p.facingY) || 1; p.dashX = p.facingX / length; p.dashY = p.facingY / length;
        effect(g, 'dash', p.x, p.y, 35, .35, { x2: p.x + p.dashX * 140, y2: p.y + p.dashY * 140 });
      }
      p.dashQueued = false;
    }
    if (p.dashTime > 0) { p.x += p.dashX * 900 * dt; p.y += p.dashY * 900 * dt; p.dashTime -= dt; }
    else { p.x += p.input.x * p.speed * dt * (p.slow > 0 ? .68 : 1); p.y += p.input.y * p.speed * dt * (p.slow > 0 ? .68 : 1); }
    p.x = clamp(p.x, 22, WORLD.width - 22); p.y = clamp(p.y, 22, WORLD.height - 22);constrainPlayer(p,gameArena(g));moveAgainstObstacles(p,moveStartX,moveStartY,p.radius||16);
    if (p.isBot && g.preset === 'standard' && inCamp(p)) continue;
    for (const s of p.skills) attackSkill(g, p, s, dt);
    if (p.isBot && g.preset === 'standard') continue;
    for(const site of EXPLORATION_SITES){
      const active=guardianActive(g,site.id),cooldown=g.monumentCooldowns[site.id]||0;
      if(active||cooldown>0){p.explorationProgress[site.id]=0;continue;}
      if(dist2(p,site)<=92**2){
        p.explorationProgress[site.id]=(p.explorationProgress[site.id]||0)+dt;
        if(p.explorationProgress[site.id]>=2){
          if(livingBosses(g).length>=bossCap(g)){p.explorationProgress[site.id]=0;setNotice(g,'Boss数量已达上限 · 击败一只后再开探索碑',4,1);continue;}
          const guardianPoint=monumentGuardianPoint(g,site);
          if(!guardianPoint){p.explorationProgress[site.id]=0;continue;}
          const region=REGIONS.find(r=>r.id===site.season),boss=spawnEnemy(g,'mini',{region,encounterId:region.index*4+Math.floor(random(g)*4),...guardianPoint});
          if(boss){boss.monumentSiteId=site.id;boss.bossName=`${site.name}守卫`;boss.name=boss.bossName;g.monumentCooldowns[site.id]=DIFFICULTIES[g.difficulty].monumentCooldown;if(!p.discoveries.includes(site.id))p.discoveries.push(site.id);for(const ally of g.players)ally.explorationProgress[site.id]=0;setNotice(g,`${p.name} 触发了${site.name} · 击败守卫掉大量金币`,6,2);effect(g,'explore',site.x,site.y,90,.8,{color:region.color,label:'守卫降临'});}
        }
      }else p.explorationProgress[site.id]=0;
    }
  }

}

function updateCampRestMovement(g,dt){
  // Keep enemy bodies outside the inner camp ring while players rest there.
  for(const e of g.enemies){if(e.hp<=0)continue;const fromX=e.x,fromY=e.y;keepEnemyOutsideCamp(e);moveAgainstObstacles(e,fromX,fromY,e.radius);keepEnemyOutsideCamp(e);}
  const leader = g.preset === 'standard' ? g.players.find(p => !p.isBot && !p.dead) : null;
  for(const p of g.players){if(p.dead)continue;const fromX=p.x,fromY=p.y;p.dashQueued=false;
    if (p.dashTime > 0 && inCamp(p)) p.dashTime = 0;
    if (p.isBot && leader) {
      const dx = leader.x - p.x, dy = leader.y - p.y, d = Math.hypot(dx, dy);
      p.dashTime = 0;
      p.input = d > 76 ? { x: dx / d, y: dy / d, dash: false } : { x: 0, y: 0, dash: false };
    }
    if(p.input.x||p.input.y){p.facingX=p.input.x;p.facingY=p.input.y;p.walkTime+=dt;p.x+=p.input.x*p.speed*dt*(p.slow>0?.68:1);p.y+=p.input.y*p.speed*dt*(p.slow>0?.68:1);}
    p.x=clamp(p.x,22,WORLD.width-22);p.y=clamp(p.y,22,WORLD.height-22);constrainPlayer(p,gameArena(g));moveAgainstObstacles(p,fromX,fromY,p.radius||16);
  }
}

function pickBotChoice(bot) {
  const choices = bot.choices || [];
  if (!choices.length) return null;
  const preferredPath = { bloom: 'verdant', shade: 'hunt', blade: 'duelist', gale: 'tempest' }[bot.character];
  const preferredBranch = { bloom: 'garden', shade: 'echo', gale: 'swarm', blade: 'edge' }[bot.character];
  return choices.find(c => c.kind === 'characterPath' && (!preferredPath || c.pathId === preferredPath))
    || choices.find(c => c.kind === 'characterPath')
    || choices.find(c => c.kind === 'branch' && c.branch === preferredBranch)
    || choices.find(c => c.kind === 'branch')
    || choices.find(c => c.kind === 'level')
    || choices.find(c => ['orbit', 'frost', 'lightning'].includes(c.skillId))
    || choices.find(c => c.kind === 'pet')
    || choices[0];
}

// AI 同伴的多形态危险场：圆心预警 / 线状激光与冲锋 / 自爆圈 / Boss 扩张波前。
// 返回推开合力 + 最深侵入度（panic 越接近 1，越该用闪避而不是走位解决）。
function botDangerField(g, bot) {
  let x = 0, y = 0, weight = 0, panic = 0;
  const note = depth => { weight = Math.max(weight, depth); panic = Math.max(panic, depth); };
  const push = (cx, cy, radius, strength) => {
    const dx = bot.x - cx, dy = bot.y - cy, d = Math.hypot(dx, dy);
    if (d >= radius) return;
    const depth = 1 - d / radius;
    x += (d ? dx / d : bot.facingX) * strength * (.6 + depth * 1.4);
    y += (d ? dy / d : bot.facingY) * strength * (.6 + depth * 1.4);
    note(depth);
  };
  // 线段危险（激光、冲锋线、Boss 直线预警）：按点到线段的垂距判断。
  const pushLine = (ax, ay, bx, by, radius, strength) => {
    const vx = bx - ax, vy = by - ay, length = Math.hypot(vx, vy);
    if (length < 1) { push(ax, ay, radius, strength); return; }
    const t = clamp(((bot.x - ax) * vx + (bot.y - ay) * vy) / (length * length), 0, 1);
    const px = ax + vx * t, py = ay + vy * t;
    const dx = bot.x - px, dy = bot.y - py, d = Math.hypot(dx, dy);
    if (d >= radius) return;
    const depth = 1 - d / radius;
    // 正好压在线上时没有法向，退化到线段左法向，别出现 NaN 或原地抖动。
    const nx = d > .01 ? dx / d : -vy / length, ny = d > .01 ? dy / d : vx / length;
    x += nx * strength * (.8 + depth * 1.6);
    y += ny * strength * (.8 + depth * 1.6);
    note(depth);
  };
  for (const h of g.hazards) {
    if (h.ownerId || h.cancelled) continue;
    if (Number.isFinite(h.x2) && Number.isFinite(h.y2)) pushLine(h.x, h.y, h.x2, h.y2, (h.radius || 15) + 46, 3);
    else push(h.x, h.y, (h.radius || 75) + 52, 2.6);
  }
  for (const fx of g.effects) {
    if (!fx.enemy) continue;
    if (fx.kind === 'telegraph' || fx.kind === 'slamWarning' || fx.kind === 'waveWarning') {
      if (Number.isFinite(fx.x2) && Number.isFinite(fx.y2)) pushLine(fx.x, fx.y, fx.x2, fx.y2, Math.max(16, fx.radius || 20) + 44, 2.8);
      else push(fx.x, fx.y, (fx.radius || 80) + 46, 2.8);
    }
  }
  for (const z of g.zones) {
    if (z.kind === 'poisonPool') push(z.x, z.y, (z.radius || 72) + 42, 2);
    else if (z.kind === 'laserBeam') pushLine(z.x, z.y, z.x2, z.y2, (z.radius || 15) + 40, 2.6);
    else if (z.kind === 'shockwave' && z.radius > 0) {
      // 扩张波前只躲"正在扫过自己的那一段"：贴着波前才值得闪避，远处不必乱跑。
      const d = Math.hypot(bot.x - z.x, bot.y - z.y) || 1, band = 56;
      if (!z.hit.has(bot.id) && Math.abs(d - z.radius) < band) {
        const depth = 1 - Math.abs(d - z.radius) / band;
        x += ((bot.x - z.x) / d) * 3.4 * (.6 + depth);
        y += ((bot.y - z.y) / d) * 3.4 * (.6 + depth);
        note(.55 + depth * .45);
      }
    }
  }
  for (const e of g.enemies) {
    if (e.hp <= 0) continue;
    if (e.fuse !== undefined) push(e.x, e.y, 116 + e.radius + 26, 2.8);
    if (e.charge) {
      const c = e.charge, speed = Math.hypot(c.vx, c.vy) || 1;
      const reach = Math.max(220, speed * Math.max(.3, c.ttl || .6) + e.radius * 2);
      pushLine(e.x, e.y, e.x + (c.vx / speed) * reach, e.y + (c.vy / speed) * reach, e.radius + 46, 3);
    }
  }
  return { x, y, weight, panic };
}

// Friendly shots test the entire last step against cover before hitting the body.
// The near edge can be hittable even when the centre is under a canopy.
function rescueShotClear(from, leader, radius, step) {
  const dx = leader.x - from.x, dy = leader.y - from.y, distance = Math.hypot(dx, dy) || 1;
  const frames = Math.max(1, Math.floor((distance - leader.radius - radius) / step) + 1);
  const scale = frames * step / distance;
  return !segmentBlockedByObstacle(from, { x: from.x + dx * scale, y: from.y + dy * scale }, radius);
}

// Search only around a blocked rescuer. Movement uses trunk radii, shots use canopy radii.
const RESCUE_SHOT_RANGE = 320;
function findRescuePath(bot, leader, arena, radius, step) {
  const stride = bot.radius, extent = Math.ceil(400 / stride), width = 2 * extent + 1;
  const cover = obstaclesNear(bot.x, bot.y, extent * stride + bot.radius + 24);
  const walkable = (a, b) => !projectileHits(leader, a, b, bot.radius + leader.radius + .5) &&
    !cover.some(o => projectileHits(o, a, b, bot.radius + o.radius));
  const queue = [{ x: bot.x, y: bot.y, col: 0, row: 0 }];
  const seen = new Uint8Array(width * width);
  seen[extent * width + extent] = 1;
  const canFire = point => !inCamp(point) && rescueShotClear(point, leader, radius, step);
  let end;
  for (let i = 0; i < queue.length; i++) {
    const from = queue[i];
    if (i && dist2(from, leader) <= 120 ** 2 && canFire(from)) { end = from; break; }
    for (let col = from.col - 1; col <= from.col + 1; col++) for (let row = from.row - 1; row <= from.row + 1; row++) {
      if (Math.abs(col) > extent || Math.abs(row) > extent) continue;
      const key = (row + extent) * width + col + extent;
      if (seen[key]) continue;
      const x = bot.x + col * stride, y = bot.y + row * stride;
      if (x < arena.left + bot.radius || x > arena.right - bot.radius ||
          y < arena.top + bot.radius || y > arena.bottom - bot.radius) continue;
      const point = { x, y, col, row, parent: from };
      if (!walkable(from, point)) continue;
      seen[key] = 1;
      queue.push(point);
    }
  }
  // Dense cover or a long projectile step can leave only a more distant shot.
  end ||= queue.find(p => p.parent && dist2(p, leader) <= RESCUE_SHOT_RANGE ** 2 && canFire(p));
  const path = [];
  while (end?.parent) {
    path.push({ x: end.x, y: end.y });
    let start = end.parent;
    while (start.parent && walkable(start.parent, end)) start = start.parent;
    end = start;
  }
  return path;
}

function updateAiCompanions(g, dt) {
  const team = humans(g);
  const leader = team.find(h => !h.dead) || (g.preset === 'standard' ? team.find(h => !h.isBot) : null);
  const rescuing = !!leader?.dead;
  // 真人按 G 留下的集合信号：effect 的 maxTtl 是 4 秒，剩余 ttl 最大的就是最新一条。
  const signal = leader && !rescuing
    ? (g.effects || []).filter(e => e.kind === 'signal' && e.ttl > 0 && e.ownerId === leader.id).sort((a, b) => b.ttl - a.ttl)[0] || null
    : null;
  for (const bot of g.players) {
    if (!bot.isBot) continue;
    levelIfReady(g, bot);
    let guard = 0;
    while (bot.choices.length && guard++ < 6) {
      const pick = pickBotChoice(bot);
      if (!pick || !choose(g, bot.id, pick.id)) break;
    }
    if (bot.dead) { bot.input = { x: 0, y: 0, dash: false }; continue; }
    if (!leader) { bot.input = { x: 0, y: 0, dash: false }; continue; }

    let mx = 0, my = 0;
    // 集合信号（4 秒有效）优先于跟随：先赶到 G 点，再在点附近小范围协防。
    const goal = signal ? { x: signal.x, y: signal.y } : { x: leader.x, y: leader.y };
    const arrowRescue = rescuing && bot.character === 'shade';
    const arrive = rescuing ? (arrowRescue ? 100 : 90) : signal ? 54 : 205;
    const dx = goal.x - bot.x, dy = goal.y - bot.y, dist = Math.hypot(dx, dy) || 1;
    const leavingCamp = g.preset === 'standard' && inCamp(bot) && !inCamp(goal);
    if (dist > arrive || leavingCamp) {
      mx += dx / dist; my += dy / dist;
    } else if (rescuing) {
      // Stay in reach of the body. Dodge hazards below, even during a rescue.
      mx = my = 0;
    } else if (!signal && dist < 118) {
      mx -= (dx / dist) * 0.9; my -= (dy / dist) * 0.9;
    } else {
      // Gentle tangential orbit: around the leader normally, a tighter sweep at the signal point.
      const tangent = (g.elapsed * (signal ? 1.6 : 0.7)) % TAU;
      const orbit = signal ? 0.85 : 0.45;
      mx += (-dy / dist) * Math.cos(tangent) * orbit;
      my += (dx / dist) * Math.cos(tangent) * orbit;
    }

    const danger = botDangerField(g, bot);
    let waypoint = null;
    const navigate = arrowRescue && !danger.weight && bot.dashTime <= 0 && bot.speed > 0;
    if (bot.rescueRoute && (!navigate || dist2(bot.rescueRoute, leader) > 1)) bot.rescueRoute = null;
    if (navigate) {
      const radius = shadowArrowRadius(bot.skills.find(s => s.id === 'shadowOrb'));
      const step = SHADOW_ARROW_SPEED * dt;
      const inRange = dist <= RESCUE_SHOT_RANGE;
      const local = inRange || !!bot.rescueRoute;
      const blocked = local ? !rescueShotClear(bot, leader, radius, step) :
        segmentBlockedByObstacle(bot, { x: bot.x + dx * 90 / dist, y: bot.y + dy * 90 / dist }, radius);
      if (bot.rescueRoute && inRange && !blocked && !inCamp(bot)) {
        waypoint = bot; // Hold the first clear shot reached on the detour.
        bot.rescueRoute.until = 0;
      } else if (local && (blocked || bot.rescueRoute)) {
        if (!bot.rescueRoute || g.elapsed >= bot.rescueRoute.until) {
          const path = findRescuePath(bot, leader, gameArena(g), radius, step);
          bot.rescueRoute = { x: leader.x, y: leader.y, path, until: g.elapsed + (path.length ? 3 : .5) };
        }
        const { path } = bot.rescueRoute;
        while (path.length && dist2(bot, path.at(-1)) < .01) path.pop();
        waypoint = path.at(-1);
      }
      if (blocked && !waypoint) {
        // Keep steering on long approaches or while waiting to retry a failed search.
        const side = g.rescueUntil && g.rescueUntil - g.elapsed <= RESCUE_IDLE_LIMIT - 4 ? -1 : 1;
        const approach = dist < 160 ? (dist - 92) / 35 : 1;
        mx = (dx * approach - dy * side) / dist;
        my = (dy * approach + dx * side) / dist;
      }
    }

    // Repulsion on the opposite side used to pin the companion behind camp.
    if (!inCamp(leader)) {
      const cdx = bot.x - CAMP.x, cdy = bot.y - CAMP.y, cd = Math.hypot(cdx, cdy) || 1;
      const sameSide = cdx * (goal.x - CAMP.x) + cdy * (goal.y - CAMP.y) > 0;
      if (cd < CAMP.radius + 65 && (g.preset !== 'standard' || (sameSide && !leavingCamp))) {
        const push = (CAMP.radius + 65 - cd) / 30 + 1.2;
        mx += (cdx / cd) * push;
        my += (cdy / cd) * push;
      }
      // Camp repulsion and a companion still leaving camp can both oppose the returning player.
      if (g.preset === 'standard' && !rescuing && !signal && cd < CAMP.radius + 65 + bodyRadius(bot)) {
        const { x, y } = leader.input, speed = Math.hypot(x, y) || 1;
        const ahead = -(dx * x + dy * y) / speed, side = (dx * y - dy * x) / speed;
        const gap = bodyRadius(leader) + bodyRadius(bot) + .5;
        if (cdx * x + cdy * y < 0 && ahead > 0 && ahead < gap + (leader.speed * speed + bot.speed) * dt && Math.abs(side) < gap) {
          const turn = side < 0 ? -1 : 1;
          mx = -y * turn / speed; my = x * turn / speed;
        }
      }
    }

    // Obstacles and arena edges: slide around trunks early instead of grinding into them.
    for (const obstacle of obstaclesNear(bot.x, bot.y, 96)) {
      const odx = bot.x - obstacle.x, ody = bot.y - obstacle.y, od = Math.hypot(odx, ody) || 1;
      const gap = obstacle.radius + 34;
      if (od >= gap) continue;
      const push = (gap - od) / 14 + 0.6;
      mx += (odx / od) * push; my += (ody / od) * push;
    }
    {
      const arena = gameArena(g), inset = 64;
      if (bot.x - arena.left < inset) mx += (inset - (bot.x - arena.left)) / 26;
      if (arena.right - bot.x < inset) mx -= (inset - (arena.right - bot.x)) / 26;
      if (bot.y - arena.top < inset) my += (inset - (bot.y - arena.top)) / 26;
      if (arena.bottom - bot.y < inset) my -= (inset - (arena.bottom - bot.y)) / 26;
    }

    // 危险避让压过跟随/集合：先压低队形分量，再叠加危险合力，绝不为了跟队冲进红圈。
    if (danger.weight > 0) {
      mx = mx * 0.35 + danger.x;
      my = my * 0.35 + danger.y;
      // 走位已经来不及（危险压到身上）才动闪避，避免 AI 一路乱滚。
      if (danger.panic > 0.45 && bot.dashCd <= 0) bot.dashQueued = true;
    }

    if (waypoint) {
      // Use normal movement and shorten the last step to avoid overshooting a turn.
      mx = waypoint.x - bot.x; my = waypoint.y - bot.y;
      const length = Math.max(Math.hypot(mx, my), bot.speed * dt);
      bot.input = { x: mx / length, y: my / length, dash: false };
    } else {
      if (g.preset === 'standard' && !signal && dist > 410 && danger.weight === 0 && bot.dashCd <= 0) bot.dashQueued = true;
      const mLen = Math.hypot(mx, my);
      bot.input = mLen > 0.15 ? { x: mx / mLen, y: my / mLen, dash: false } : { x: 0, y: 0, dash: false };
    }

    if (g.preset === 'standard' && inCamp(bot)) continue;
    if (rescuing) {
      // The same target, damage, cooldowns and down-count scaling as a human rescuer.
      bot.targetId = leader.id;
      bot.aimX = leader.x; bot.aimY = leader.y;
      if (dist < 440 && (bot.character === 'shade' || bot.character === 'bloom') && bot.abilityCooldowns.secondary <= 0) {
        activateAbility(g, bot.id, 'secondary');
      }
      if (bot.abilityCooldowns.utility <= 0 && (bot.character === 'gale' || bot.hp < bot.maxHp * .75)) activateAbility(g, bot.id, 'utility');
      continue;
    }
    // Target selection: prioritize marked enemies for combo triggers when non-shade.
    let target = null, bestScore = Infinity, nearbyCount = 0;
    for (const e of g.enemies) {
      if (e.hp <= 0) continue;
      const d2 = dist2(bot, e);
      if (d2 < 280 ** 2) nearbyCount++;
      if (d2 > 680 ** 2) continue;
      const markedBonus = (bot.character !== 'shade' && (e.shadowUntil || 0) > g.elapsed) ? 0.35 : 1;
      const score = Math.sqrt(d2) * markedBonus;
      if (score < bestScore) { bestScore = score; target = e; }
    }
    if (target) {
      bot.aimX = target.x; bot.aimY = target.y;
    } else {
      bot.aimX = bot.x + leader.facingX * 220;
      bot.aimY = bot.y + leader.facingY * 220;
    }

    if (!inCamp(leader) && !humans(g).some(h => h.choices.length)) {
      const needSupport = leader.hp < leader.maxHp * 0.82 || bot.hp < bot.maxHp * 0.8 || nearbyCount >= 2;
      if (bot.character === 'bloom') {
        if (needSupport && bot.abilityCooldowns.primary <= 0) activateAbility(g, bot.id, 'primary');
        if ((leader.hp < leader.maxHp * 0.78 || bot.hp < bot.maxHp * 0.78 || nearbyCount >= 3) && bot.abilityCooldowns.utility <= 0) activateAbility(g, bot.id, 'utility');
        if (target && dist2(bot, target) < 540 ** 2 && bot.abilityCooldowns.secondary <= 0) activateAbility(g, bot.id, 'secondary', { x: target.x, y: target.y });
      } else {
        if (target && dist2(bot, target) < 540 ** 2 && bot.abilityCooldowns.secondary <= 0) activateAbility(g, bot.id, 'secondary', { x: target.x, y: target.y });
        if (nearbyCount >= 2 && bot.abilityCooldowns.primary <= 0) activateAbility(g, bot.id, 'primary', target ? { x: target.x, y: target.y } : null);
        if ((bot.hp < bot.maxHp * 0.78 || nearbyCount >= 3) && bot.abilityCooldowns.utility <= 0) activateAbility(g, bot.id, 'utility');
      }
    }

    // 花医主动铺花庭：自身安全、附近有怪或刚响应集合、影猎确实站在覆盖半径内留有余量、
    // 且当前位置还没被己方花庭覆盖时才展开，让真人影猎按 Q 穿庭自然形成“花影回廊”。
    if (bot.character === 'bloom' && bot.abilityCooldowns.primary <= 0 && danger.weight <= 0 && !inCamp(leader)) {
      const shade = g.players.find(ally => ally.id !== bot.id && ally.character === 'shade' && !ally.dead);
      const verdant = bot.characterPath === 'verdant' ? (bot.pathLevel || 0) : 0;
      const gardenRadius = 175 + verdant * 25;
      const covered = g.zones.some(z => z.kind === 'garden' && z.ownerId === bot.id && dist2(bot, z) < z.radius ** 2);
      const shadeInRange = !!shade && dist2(shade, bot) < (gardenRadius - 35) ** 2;
      const worthPlanting = nearbyCount > 0 || !!signal || leader.hp < leader.maxHp * 0.9;
      if (shadeInRange && !covered && worthPlanting) activateAbility(g, bot.id, 'primary');
    }
  }
}

export function tick(g, dt) {
  if (g.status !== 'playing') return;
  const rules = g.rules || RUN_RULES;
  if (g.time >= rules.duration) { finish(g, g.finalKilled); return; }
  if (humans(g).some(p => p.choices.length)) return;
  dt = Math.min(clamp(finite(dt), 0, .1), rules.duration - g.time);
  if (!dt) return;
  // Entering the inner camp ring freezes the entire simulation (human players only).
  const resting = humans(g).some(p => !p.dead && inCamp(p));
  if (resting) updateCampRestMovement(g, dt);
  if (g.preset === 'standard' && g.players.length === 2) {
    const bot = g.players.find(p => p.isBot);
    if (bot) syncCompanionGear(bot, g.players.find(p => p !== bot));
  }
  if (resting) return;
  const livingHumans = humans(g).filter(p => !p.dead);
  const sanctuaryIdle = livingHumans.length > 0 && livingHumans.every(p => inSanctuary(p));
  for (const decoy of g.decoys) decoy.ttl -= dt; g.decoys = g.decoys.filter(d => d.ttl > 0);
  g.elapsed += dt; if (!sanctuaryIdle) g.time += dt;
  g.comboBeams = (g.comboBeams || []).filter(b => b.until > g.elapsed);
  if (!sanctuaryIdle) for (const site of EXPLORATION_SITES) g.monumentCooldowns[site.id] = Math.max(0, (g.monumentCooldowns[site.id] || 0) - dt);
  const arena = gameArena(g);
  for (const p of g.players) constrainPlayer(p, arena);
  for (const e of g.effects) e.ttl -= dt;
  g.effects = g.effects.filter(e => e.ttl > 0);
  if (g.elapsed > g.noticeUntil) { g.notice = ''; g.noticePriority = 0; }

  const firstBossAt = rules.miniAt ?? rules.bossInterval;
  const miniCount = rules.bossCount === 4 ? 3 : Math.floor(rules.bossCount / 2);
  while (!sanctuaryIdle && g.bossSpawnCount < rules.bossCount && g.time + 1e-7 >= firstBossAt + g.bossSpawnCount * rules.bossInterval) {
    const live = livingBosses(g);
    let paused = null;
    if (live.length >= bossCap(g)) {
      if (g.preset !== 'standard' || live.length > bossCap(g)) break;
      paused = live.find(e => e.fieldBoss) || live.find(e => e.monumentSiteId);
      if (!paused) break; // All slots are occupied by the main encounter or a director summon.
      pauseSideBoss(g, paused);
    }
    const index = g.bossSpawnCount, region = REGIONS[index % 4], kind = index < miniCount ? 'mini' : 'boss';
    const boss = spawnEnemy(g, kind, { region, encounterId: region.index * 4 + Math.floor(random(g) * 4) });
    if (!boss) break;
    boss.scheduledBoss = true; boss.wave = index + 1; g.bossSpawnCount++; g.miniSpawned = true; g.finalSpawned = g.bossSpawnCount === rules.bossCount;
    g.bossLog.push({ id: boss.id, name: boss.bossName, season: region.id, wave: index + 1, at: firstBossAt + index * rules.bossInterval, defeated: false });
    setNotice(g, `${region.corner}${region.name}区 · 第${index + 1}/${rules.bossCount}只Boss ${boss.bossName} 来了${paused ? ` · ${paused.bossName}暂退，保留血量` : ''}`, 10, 2);
  }
  while (!sanctuaryIdle && g.waitingBosses.length && livingBosses(g).length < bossCap(g)) {
    if (!resumeSideBoss(g)) break;
  }
  // A full minute is one attempt. Missed attempts never accumulate after a kill.
  if (!sanctuaryIdle && rules.fieldBossInterval > 0 && g.time < rules.duration - 1e-7) {
    const attempt = Math.floor((g.time + 1e-7) / rules.fieldBossInterval);
    if (attempt > g.fieldAttempt) {
      g.fieldAttempt = attempt;
      const live = livingBosses(g);
      if (!g.waitingBosses.length && live.length < bossCap(g) && !live.some(e => e.fieldBoss)) {
        const region = REGIONS[Math.floor(random(g) * 4)];
        if (spawnEnemy(g, 'mini', { region, fieldBoss: true })) {
          g.fieldBossCount++;
          const gold = Math.round(50 * DIFFICULTIES[g.difficulty].reward);
          setNotice(g, `${region.corner}${region.name}区出现野外Boss · 击败掉${gold}金币（金色菱形标记）`, 7, 1);
        }
      }
    }
  }
  const minute = Math.min(12, g.time / 60), diff = DIFFICULTIES[g.difficulty];
  const seasonalWave = g.time > 60 && g.time % 90 < 18 ? 2 : 1;
  const humanCount = humans(g).length, hasBot = g.players.some(p => p.isBot);
  const spawnCoopMul = humanCount >= 2 ? 1.35 : hasBot ? 1.1 : 1;
  const rate = (3.8 + minute * .34) * diff.spawn * spawnCoopMul * seasonalWave;
  if (!sanctuaryIdle) { g.spawnBudget = Math.min(diff.spawnBurst, g.spawnBudget + rate * dt); while (g.spawnBudget >= 1) { if (!spawnEnemy(g)) break; g.spawnBudget--; } }
  updateAiCompanions(g, dt);
  updatePlayers(g, dt);
  updatePets(g, dt, { hurtEnemy, effect, shadowPetCombo, gardenPetCombo });
  updateEnemies(g, dt);
  updateProjectiles(g, dt);
  updateAreas(g, dt);
  collectDeaths(g);
  resolveBodies(g);
  updatePickups(g, dt);
  const postArena = gameArena(g);
  for (const enemy of g.enemies) { constrainActor(enemy, postArena, enemy.radius || 16); if (Number.isFinite(enemy.homeX)) enemy.homeX = clamp(enemy.homeX, postArena.left + (enemy.radius || 16) + 24, postArena.right - (enemy.radius || 16) - 24); if (Number.isFinite(enemy.homeY)) enemy.homeY = clamp(enemy.homeY, postArena.top + (enemy.radius || 16) + 24, postArena.bottom - (enemy.radius || 16) - 24); }
  for (const pet of g.pets) constrainActor(pet, postArena, pet.radius || 17);
  // A simultaneous final kill and last-player death is a victory.
  if (g.finalKilled) finish(g, true);
  else if (humans(g).every(p => p.dead)) {
    const canRescue = g.preset === 'standard' && g.players.some(p => p.isBot && !p.dead);
    if (canRescue && !g.rescueUntil) g.rescueUntil = g.elapsed + RESCUE_IDLE_LIMIT;
    if (!canRescue || g.elapsed >= g.rescueUntil || g.time >= rules.duration) finish(g, false);
  }
  else if (g.time >= rules.duration) finish(g, false);
}

function safePointInRegion(g, targetRegion, radius = 24) {
  const arena = gameArena(g);
  const sx = targetRegion.x < CAMP.x ? -1 : 1;
  const sy = targetRegion.y < CAMP.y ? -1 : 1;
  const anchorX = clamp(CAMP.x + sx * 760, arena.left + 140, arena.right - 140);
  const anchorY = clamp(CAMP.y + sy * 540, arena.top + 140, arena.bottom - 140);
  for (let attempt = 0; attempt < 24; attempt++) {
    const ang = attempt * 0.9, rad = attempt === 0 ? 0 : 45 + attempt * 18;
    const pt = {
      x: clamp(anchorX + Math.cos(ang) * rad, arena.left + 90, arena.right - 90),
      y: clamp(anchorY + Math.sin(ang) * rad, arena.top + 90, arena.bottom - 90),
    };
    moveAgainstObstacles(pt, pt.x, pt.y, radius);
    constrainPlayer(pt, arena, radius);
    if (!inCamp(pt) && Math.hypot(pt.x - CAMP.x, pt.y - CAMP.y) >= CAMP.radius + 70) return pt;
  }
  return { x: anchorX, y: anchorY };
}

function safeFrontPoint(g, p, dist = 210, radius = 48) {
  const arena = gameArena(g);
  const len = Math.hypot(p.facingX, p.facingY) || 1;
  const baseAngle = Math.atan2(p.facingY / len, p.facingX / len);
  for (let i = 0; i < 16; i++) {
    const a = baseAngle + (i === 0 ? 0 : (i % 2 ? 1 : -1) * Math.ceil(i / 2) * (Math.PI / 8));
    const pt = {
      x: clamp(p.x + Math.cos(a) * dist, arena.left + radius + 24, arena.right - radius - 24),
      y: clamp(p.y + Math.sin(a) * dist, arena.top + radius + 24, arena.bottom - radius - 24),
    };
    moveAgainstObstacles(pt, pt.x, pt.y, radius);
    constrainActor(pt, arena, radius);
    if (Math.hypot(pt.x - CAMP.x, pt.y - CAMP.y) >= CAMP.wardRadius + radius + 20) return pt;
  }
  return { x: clamp(p.x + dist, arena.left + radius + 24, arena.right - radius - 24), y: p.y };
}

export function directorAction(g, playerId, action, payload = {}) {
  const p = g.players.find(a => a.id === playerId) || humans(g)[0];
  if (!p || g.status !== 'playing') return { ok: false, error: '当前不在对局中' };
  const validActions = ['teleportSeason', 'grantLevel', 'equipSeasonSet', 'summonSeasonBoss', 'triggerCoopCombo', 'toggleGod', 'showcaseVictory', 'addGold', 'advanceTime', 'spawnWave', 'healFull'];
  if (!validActions.includes(action)) return { ok: false, error: '未知导演指令' };

  // Any director / debug intervention marks the run as non-persisted sandbox.
  g.persistProgress = false;

  if (action === 'teleportSeason') {
    const order = ['spring', 'summer', 'autumn', 'winter'];
    const curId = regionAt(p.x, p.y).id;
    const nextId = order.includes(payload?.season) ? payload.season : order[(order.indexOf(curId) + 1) % 4];
    const nextRegion = REGIONS.find(r => r.id === nextId) || REGIONS[0];
    const dest = safePointInRegion(g, nextRegion, p.radius || 22);
    const arena = gameArena(g);
    g.players.forEach((pl, idx) => {
      const pt = idx === 0 ? { ...dest } : { x: dest.x + 85, y: dest.y + 35 };
      moveAgainstObstacles(pt, pt.x, pt.y, pl.radius || 22);
      constrainPlayer(pt, arena, pl.radius || 22);
      pl.x = pt.x; pl.y = pt.y;
      pl.targetId = null; pl.dashTime = 0; pl.dashQueued = false;
      pl.input = { x: 0, y: 0, dash: false };
    });
    for (const pet of g.pets) {
      const owner = g.players.find(pl => pl.id === pet.ownerId) || p;
      pet.x = owner.x + 40; pet.y = owner.y + 40;
      constrainActor(pet, arena, pet.radius || 17);
    }
    g.tpSeq = (g.tpSeq || 0) + 1;
    setNotice(g, `四季巡游 · 抵达${nextRegion.corner}${nextRegion.name}域（克制属性：${nextRegion.element}）`, 5, 3);
    return { ok: true, season: nextRegion.id, tpSeq: g.tpSeq };
  }

  if (action === 'grantLevel') {
    if (p.choices.length) return { ok: false, error: '请先选择当前升级强化卡' };
    p.xp = Math.max(p.xp, p.nextXp);
    levelIfReady(g, p);
    setNotice(g, `导演指令 · ${p.name} 升至 Lv.${p.level}`, 4, 2);
    return { ok: true, level: p.level };
  }

  if (action === 'equipSeasonSet') {
    const curRegion = regionAt(p.x, p.y);
    const season = REGIONS.some(r => r.id === payload?.season) ? payload.season : curRegion.id;
    const targetRegion = REGIONS.find(r => r.id === season);
    const before = gearStats(p);
    for (const s of SLOTS) {
      const item = merchantItems.find(i => i.slot === s.id && i.season === season);
      if (item) p.runGear[s.id] = { ...item, level: Math.max(1, p.runGear[s.id]?.level || 1) };
    }
    const after = gearStats(p);
    p.maxHp += after.hp - before.hp;
    p.hp = Math.min(p.maxHp, p.hp + Math.max(0, after.hp - before.hp));
    p.power += after.power - before.power;
    p.speed += after.speed - before.speed;
    for (const key of ['castSpeed', 'armor', 'crit', 'regen']) p[key] = (p[key] || 0) + (after[key] - before[key]);
    setNotice(g, `已配齐【${targetRegion.element}】六件套 · 对${targetRegion.name}季首领伤害倍率 2.0×`, 5, 3);
    return { ok: true, season, bossAttack: affinity(p, season).bossAttack };
  }

  if (action === 'summonSeasonBoss') {
    const region = regionAt(p.x, p.y);
    const frontPoint = safeFrontPoint(g, p, 220, 72);
    const existingIdx = g.enemies.findIndex(e => e.hp > 0 && e.isShowcaseBoss);
    if (existingIdx >= 0 && g.enemies[existingIdx].season === region.id) {
      const existing = g.enemies[existingIdx];
      existing.x = frontPoint.x; existing.y = frontPoint.y;
      existing.homeX = frontPoint.x; existing.homeY = frontPoint.y;
      constrainActor(existing, gameArena(g), existing.radius);
      effect(g, 'spawn', existing.x, existing.y, existing.radius * 1.8, 1.0);
      setNotice(g, `${region.name}季展示首领「${existing.bossName}」已移至身前迎战！`, 5, 3);
      return { ok: true, bossId: existing.id, season: region.id, moved: true };
    }
    if (existingIdx >= 0) g.enemies.splice(existingIdx, 1);
    // Choose the matching tree, dragon, stag or wolf for the stage. Standard encounter decks are unchanged.
    const showcaseEncounter = { spring: 0, summer: 7, autumn: 11, winter: 12 }[region.id];
    const boss = spawnEnemy(g, 'boss', { region, encounterId: showcaseEncounter, x: frontPoint.x, y: frontPoint.y, force: true });
    if (!boss) return { ok: false, error: '当前位置无法召唤展示首领' };
    boss.isShowcaseBoss = true;
    boss.scheduledBoss = false;
    boss.x = frontPoint.x; boss.y = frontPoint.y;
    boss.homeX = frontPoint.x; boss.homeY = frontPoint.y;
    constrainActor(boss, gameArena(g), boss.radius);
    setNotice(g, `${region.name}季展示首领「${boss.bossName}」降临前方！`, 5, 3);
    return { ok: true, bossId: boss.id, season: region.id };
  }

  if (action === 'triggerCoopCombo') {
    let ally = g.players.find(a => a.id !== p.id);
    if (!ally) {
      const companionChar = p.character === 'bloom' ? 'shade' : 'bloom';
      const companionDef = characters.find(c => c.id === companionChar);
      const maxHp = 140;
      ally = {
        id: 'bot-companion', name: `同行伙伴·${companionDef?.name || '花医'}`, character: companionChar, metaLevel: 1,
        isBot: true, godMode: false, x: p.x + 95, y: p.y, hp: maxHp, maxHp, level: p.level, xp: 0, nextXp: nextXp(p.level),
        skills: [{ id: companionChar === 'shade' ? 'shadowOrb' : 'flower', level: 1, branch: null, cooldown: .1 }],
        choices: [], dead: false, dashCd: 0, dashTime: 0, invulnerable: 0, hurtCd: 0, reviveProgress: 0, slow: 0,
        facingX: 1, facingY: 0, input: { x: 0, y: 0, dash: false }, aimX: null, aimY: null, targetId: null, dashQueued: false,
        power: g.preset === 'standard' ? 1 : p.power, haste: 1, speed: 230, regen: 1, castSpeed: 0, armor: 0, crit: 0, stars: 0,
        gold: 0, starterGold: 0, earnedGold: 0, runGear: {}, equipment: [], gearShieldCd: 0, gearFxCd: 0, gearHealCd: 0,
        attackSerial: 0, attackSound: '', attackAngle: 0, castSerial: 0, castKey: '', castAngle: 0, downCount: 0, reviveRequired: 200, radius: 22, orbitHits: {},
        petLevels: { dragon: 0, dog: 0, spirit: 0 }, spiritCount: 0, petBuffUntil: 0,
        abilityCooldowns: { primary: 0, secondary: 0, utility: 0 }, characterPath: null, pathLevel: 0,
        shield: 0, shieldMax: 0, shieldTime: 0, shieldOwner: null, shieldRetaliation: 0, shieldRadius: 120,
        dashX: 1, dashY: 0, killHeal: 0, signalCd: 0, actionTime: 0, action: null, walkTime: 0, attackPose: 0,
        recoveryTraining: 0, discoveries: [], explorationProgress: {},
      };
      Object.defineProperty(ally, 'abilityCd', { enumerable: true, get() { return this.abilityCooldowns.primary; }, set(v) { this.abilityCooldowns.primary = Math.max(0, finite(v)); } });
      g.players.push(ally);
    }
    if (p.dead) { p.dead = false; p.hp = Math.max(1, Math.round(p.maxHp * 0.8)); p.reviveProgress = 0; }
    if (ally.dead) { ally.dead = false; ally.hp = Math.round(ally.maxHp * 0.8); ally.reviveProgress = 0; }
    // Offset the partner to one side so the corridor does not hide behind the boss.
    const side = {x:p.x,y:p.y,facingX:-p.facingY-.4*p.facingX,facingY:p.facingX-.4*p.facingY};
    const allyPt = safeFrontPoint(g, side, 138, 22);
    ally.x = allyPt.x; ally.y = allyPt.y;
    let targetEnemy = g.enemies.find(e => e.hp > 0 && dist2(p, e) < 280 ** 2);
    if (!targetEnemy) {
      const foePt = safeFrontPoint(g, p, 155, 20);
      targetEnemy = spawnEnemy(g, 'grunt', { region: regionAt(foePt.x, foePt.y), x: foePt.x, y: foePt.y, force: true });
    }
    const bloomActor = p.character === 'bloom' || (p.character !== 'shade' && ally.character === 'shade') ? p : ally;
    const shadeActor = bloomActor === p ? ally : p;
    delete g.comboCooldowns.bloomEcho;
    delete g.comboCooldowns.corridor;
    if (targetEnemy) {
      targetEnemy.shadowOwner = shadeActor.id;
      targetEnemy.shadowUntil = g.elapsed + 4;
      const origChar = bloomActor.character;
      bloomActor.character = 'bloom';
      resolvePlayerCombo(g, targetEnemy, bloomActor, 'flower');
      bloomActor.character = origChar;
    }
    // Garden + Shadow Step corridor showcase
    g.zones.push({ id: id(g, 'garden'), kind: 'garden', x: bloomActor.x, y: bloomActor.y, radius: 175, ttl: 5, maxTtl: 5, pulse: 0, healing: 6, damage: 0, ownerId: bloomActor.id });
    effect(g, 'bloomCast', bloomActor.x, bloomActor.y, 175, .8);
    const corridorEnd = { x2: shadeActor.x, y2: shadeActor.y };
    g.zones.push({ id: id(g, 'corridor'), kind: 'corridor', x: bloomActor.x, y: bloomActor.y, ...corridorEnd, radius: 65, ttl: 3, pulse: 0, ownerId: shadeActor.id });
    announceCombo(g, '花影回廊', bloomActor.x, bloomActor.y, 65, { fromX: bloomActor.x, fromY: bloomActor.y, ...corridorEnd, color: '#f3d08a' });
    return { ok: true, comboBeams: g.comboBeams.length };
  }

  if (action === 'toggleGod') {
    p.godMode = !p.godMode;
    if (p.godMode) p.hp = p.maxHp;
    setNotice(g, `无敌护体：${p.godMode ? '已开启' : '已关闭'}`, 4, 2);
    return { ok: true, godMode: p.godMode };
  }

  if (action === 'showcaseVictory') {
    g.stageComplete = true;
    g.persistProgress = false;
    finish(g, true);
    return { ok: true, status: g.status };
  }

  if (action === 'addGold') {
    const amt = clamp(Number(payload?.amount) || 500, 1, 50000);
    awardGold(g, amt);
    setNotice(g, `开发调试 · 增加 ${amt} 金币`, 3, 2);
    return { ok: true, gold: p.gold };
  }

  if (action === 'advanceTime') {
    const sec = clamp(Number(payload?.seconds) || 60, 1, 300);
    const dur = g.rules?.duration || RUN_RULES.duration;
    g.time = Math.min(dur - 1, g.time + sec);
    setNotice(g, `开发调试 · 推进时间 +${sec}s`, 3, 2);
    return { ok: true, time: g.time };
  }

  if (action === 'spawnWave') {
    const count = clamp(Math.floor(Number(payload?.count) || 8), 1, 24);
    let spawned = 0;
    for (let i = 0; i < count; i++) {
      const a = (i / count) * TAU;
      const pt = safeFrontPoint(g, { x: p.x, y: p.y, facingX: Math.cos(a), facingY: Math.sin(a) }, 230, 22);
      if (spawnEnemy(g, i % 3 === 0 ? 'fast' : 'grunt', { region: regionAt(pt.x, pt.y), x: pt.x, y: pt.y, force: true })) spawned++;
    }
    setNotice(g, `开发调试 · 已生成 ${spawned} 只敌人`, 3, 2);
    return { ok: true, spawned };
  }

  if (action === 'healFull') {
    for (const pl of g.players) {
      if (pl.dead) { pl.dead = false; pl.reviveProgress = 0; }
      pl.hp = pl.maxHp;
      pl.dashCd = 0;
      for (const slot of ['primary', 'secondary', 'utility']) pl.abilityCooldowns[slot] = 0;
    }
    for (const pet of g.pets) { pet.reviveLeft = 0; pet.hp = pet.maxHp; }
    setNotice(g, '开发调试 · 全队满血且技能冷却已重置', 3, 2);
    return { ok: true };
  }

  return { ok: false, error: '未实现的指令' };
}

// Keep every positive cooldown above the HUD/input ready threshold (.05 s).
const abilityTimeLeft = seconds => Math.ceil(seconds * 10) / 10;

export function snapshot(g) {
  const humanList = humans(g);
  const boss = g.enemies.filter(e => (e.kind === 'boss' || e.kind === 'mini') && !e.dormant).sort((a, b) => Math.min(...humanList.map(p => dist2(p, a))) - Math.min(...humanList.map(p => dist2(p, b))))[0];
  return {
    status: g.status, time: Math.floor(g.time), elapsed: round(g.elapsed), stage: g.stage, difficulty: g.difficulty,
    preset: g.preset || 'standard', rules: { ...(g.rules || RUN_RULES) }, persistProgress: g.persistProgress !== false, stageComplete: !!g.stageComplete,
    tpSeq: g.tpSeq || 0, comboBeams: (g.comboBeams || []).filter(b => b.until > g.elapsed).map(b => ({ ...b })),
    world: { ...WORLD }, arena: gameArena(g),
    threat: enemyGrowth(g, 'grunt'), fieldBossCount: g.fieldBossCount, bossSpawnCount: g.bossSpawnCount, bossKills: g.bossKills, bossLog: g.bossLog.map(b => ({ ...b })), camp: CAMP, monuments: EXPLORATION_SITES.map(site => ({ id: site.id, cooldown: Math.ceil(g.monumentCooldowns[site.id] || 0), active: guardianActive(g, site.id) })),
    pets: g.pets.map(p => ({ ...p, hp: round(p.hp), maxHp: round(p.maxHp), reviveLeft: Math.ceil(p.reviveLeft) })),
    players: g.players.map(p => ({ id: p.id, name: p.name, character: p.character, isBot: !!p.isBot, godMode: !!p.godMode, x: round(p.x), y: round(p.y), hp: round(p.hp), maxHp: p.maxHp, level: p.level, xp: p.xp, nextXp: p.nextXp, skills: p.skills.map(({ id, level, branch }) => ({ id, level, branch })), choices: p.choices.map(c => ({ id: c.id, name: c.name, description: c.description, icon: c.icon, kind: c.kind, pathId: c.pathId, pathLevel: c.pathLevel })), dead: p.dead, dashCd: abilityTimeLeft(p.dashCd), reviveProgress: round(p.reviveProgress), reviveRequired: rescueRequirement(p.downCount), downCount: p.downCount, facingX: p.facingX, facingY: p.facingY, invulnerable: p.invulnerable > 0, abilityCd: abilityTimeLeft(p.abilityCd), abilityCooldowns: Object.fromEntries(Object.entries(p.abilityCooldowns).map(([slot, cd]) => [slot, abilityTimeLeft(cd)])), characterPath: p.characterPath, pathLevel: p.pathLevel, shield: round(p.shield), shieldMax: p.shieldMax, shieldTime: round(p.shieldTime), action: p.actionTime > 0 ? p.action : null, actionTime: p.actionTime, walkTime: p.walkTime, movementSpeed: p.speed * (p.slow > 0 ? .68 : 1), equipment: p.equipment, moving: !!(p.input.x || p.input.y), attackPose: p.attackPose, dashTime: Math.round(p.dashTime * 1000) / 1000, targetId: p.targetId, attackSerial: p.attackSerial, attackSound: p.attackSound, attackAngle: Math.round((p.attackAngle || 0) * 1000) / 1000, castSerial: p.castSerial || 0, castKey: p.castKey || '', castAngle: Math.round((p.castAngle || 0) * 1000) / 1000, dashX: Math.round((p.dashX || 0) * 1000) / 1000, dashY: Math.round((p.dashY || 0) * 1000) / 1000, petLevels: { ...p.petLevels }, gold: money(p.gold), earnedGold: money(p.earnedGold), runGear: p.runGear, stars: p.stars, recoveryTraining: p.recoveryTraining, discoveries: [...p.discoveries], explorationProgress: { ...p.explorationProgress }, inCamp: inCamp(p), affinities: Object.fromEntries(REGIONS.map(r => [r.id, affinity(p, r.id)])) })),
    enemies: g.enemies.map(e => ({ id: e.id, airborne: (e.airborneUntil || 0) > g.elapsed, airTime: Math.max(0, (e.airborneUntil || 0) - g.elapsed), x: round(e.x), y: round(e.y), hp: Math.max(0, round(e.hp)), maxHp: e.maxHp, radius: e.radius, kind: e.kind, tier: e.tier ?? 0, fieldBoss: !!e.fieldBoss, isShowcaseBoss: !!e.isShowcaseBoss, style: e.style, featuredId: e.featuredId, variant: e.variant, season: e.season, name: e.name, bossName: e.bossName, encounterId: e.encounterId, dormant: e.dormant, slow: e.slow > 0, frozen: e.frozen > 0, angle: e.angle, charging: !!e.charge, chargePhase: e.charge && e.charge.waitTotal > 0 ? Math.max(0, Math.min(1, 1 - e.charge.wait / e.charge.waitTotal)) : 1, fuse: e.fuse !== undefined, attacking: (e.spriteAttackUntil || 0) > g.elapsed, marked: (e.shadowUntil || 0) > g.elapsed, guardBroken: (e.guardBrokenUntil || 0) > g.elapsed, casting: (e.castingUntil || 0) > g.elapsed })),
    projectiles: g.projectiles.map(b => ({ id: b.id, x: round(b.x), y: round(b.y), vx: round(b.vx), vy: round(b.vy), angle: b.angle, radius: b.radius, kind: b.kind, source: b.source, name: b.name, gilded: !!b.gilded, enemy: b.enemy, ownerId: b.ownerId })),
    pickups: g.pickups.map(i => ({ id: i.id, x: round(i.x), y: round(i.y), kind: i.kind, value: i.value })),
    effects: [...g.effects.map(e => warningView(g,e)).filter(Boolean), ...chargeRoutes(g), ...g.zones.map(z => ({ id: z.id, kind: z.kind, sweepFrom: z.sweepFrom, x: z.x, y: z.y, x2: z.x2, y2: z.y2, radius: z.radius, ttl: z.ttl, maxTtl: z.maxTtl ?? (z.kind === 'garden' ? 5 : z.branch === 'glacier' ? 5 : 3.2), branch: z.branch, ownerId: z.ownerId }))],
    kills: g.kills, coins: money(g.coins), reward: g.reward, paused: humanList.some(p => p.choices.length > 0), notice: g.notice,
    choiceDeadlines: Object.fromEntries(g.players.map(p => [p.id, p.choices.length ? p.choicesReadyAt : 0])),
    teamCue: g.teamCue && g.teamCue.until > g.elapsed ? g.teamCue.label : '',
    miniSpawned: g.miniSpawned, miniKilled: g.miniKilled, finalSpawned: g.finalSpawned,
    ...(boss ? { boss: { name: boss.bossName, fieldBoss: !!boss.fieldBoss, isShowcaseBoss: !!boss.isShowcaseBoss, encounterId: boss.encounterId, season: boss.season, hp: Math.max(0, round(boss.hp)), maxHp: boss.maxHp, kind: boss.kind } } : {}),
  };
}

// Guide entries are sampled from the same factory used in combat, without exposing instance IDs.
const behavior={grunt:'靠近后接触攻击。',fast:'快速追击，保持移动并留出闪避空间。',tank:'生命高、移速慢，避免被堵住退路。',ranged:'远程发射弹幕，与盾卫配合时会蓄力齐射。',warden:'正面盾牌抵挡星弹；从侧后攻击或用风刃破盾。',hexer:'预警后缠绕玩家，可与冲锋怪配合。',charger:'先显示冲锋路线，再沿直线突进；冰冻可打断。',bomber:'停下蓄力自爆，及时离开爆炸圈。',summoner:'召唤最多两只随从；随从没有掉落。',laser:'预警后释放持续激光，冰冻或击杀可打断。',venom:'投掷毒液形成毒池，死后仍有0.9秒预警自爆。'};
catalog.bestiary=REGIONS.flatMap(region=>{
 const g=createGame({players:[{id:'guide'}],seed:region.index+1}),entries=[];
 const add=(kind,options,category,description)=>{g.enemies=[];const e=spawnEnemy(g,kind,{region,...options});entries.push({kind,season:e.season,name:e.name,radius:e.radius,style:e.style,variant:e.variant,fieldBoss:!!e.fieldBoss,category,description,hp:e.maxHp,damage:e.damage,speed:e.speed});};
 for(const [kind,description] of Object.entries(behavior))add(kind,{},'普通怪',description+' 不掉金币。');
 for(const encounter of encounters.slice(region.index*4,region.index*4+4)){
  add('special',{encounterId:encounter.id},'季节异种',encounter.featured.description+' 不掉金币。');
  for(const kind of ['mini','boss'])add(kind,{encounterId:encounter.id},'流程Boss','弹幕、地面爆炸、冲锋、飞天下砸与全屏冲击波轮换；红圈预警1.4秒，波纹到达时可闪避。属性伤害倍率65%～200%，最终Boss半血后加快施法。'+(kind==='boss'?'标准局非简单难度下，7分30秒后，生涯等级超过1级或已升星且穿齐六件的角色需留意弹幕与落地后的余震，1.4秒内走出红圈。':''));
 }
 add('mini',{fieldBoss:true},'野外Boss','每分钟尝试出现，野外首领最多一只。流程首领到场时可能暂退，返回时保留血量比例。普通难度掉落50金币，全队同额获得，不计入流程进度。');
 return entries;
});
