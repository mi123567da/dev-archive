import {REGIONS,inCamp} from './public/world.js';
export const SLOTS=[
 {id:'head',name:'头',price:50,hp:12,power:.035,speed:7,armor:.025,castSpeed:.08,bias:[.25,.25,.5],passive:'施法速度',passiveStat:'castSpeed',passiveUnit:'%'},
 {id:'chest',name:'胸',price:85,hp:36,power:.025,speed:3,armor:.10,bias:[.15,.7,.15],passive:'防御减伤',passiveStat:'armor',passiveUnit:'%'},
 {id:'legs',name:'腿',price:70,hp:22,power:.04,speed:9,armor:.07,bias:[.2,.6,.2],passive:'防御减伤',passiveStat:'armor',passiveUnit:'%'},
 {id:'boots',name:'鞋',price:45,hp:8,power:.025,speed:25,armor:.03,bias:[.15,.2,.65],passive:'移动速度',passiveStat:'speed',passiveUnit:'点/秒'},
 {id:'charm',name:'饰品',price:65,hp:12,power:.05,speed:8,armor:.04,regen:.7,bias:[.34,.33,.33],passive:'生命回复',passiveStat:'regen',passiveUnit:'点/秒'},
 {id:'weapon',name:'武器',price:105,hp:0,power:.22,speed:0,armor:0,crit:.08,bias:[1,0,0],passive:'暴击概率',passiveStat:'crit',passiveUnit:'%'}
];
export const STAR_COSTS=[30,65,110,170,250];
export const CAMP_RULES={startingGold:420,forgeCost:8,upgradeCosts:[35,60,95],maxGearLevel:4,healPrice:25};
export const PERMANENT_RULES=Object.freeze({gearMultiplier:10,recoveryCosts:[250,600,1000],recoveryPerLevel:.35,maxRecoveryLevel:3,abandonBankRate:.5});
export const merchantItems=SLOTS.flatMap(slot=>REGIONS.map(region=>({...slot,id:`${slot.id}-${region.id}`,slot:slot.id,name:`${region.element}·${{head:'兜帽',chest:'护甲',legs:'护腿',boots:'行靴',charm:'护符',weapon:'战刃'}[slot.id]}`,season:region.id,price:slot.price,hp:slot.hp,power:slot.power,speed:slot.speed})));
export function gearStats(p){const stats={hp:0,power:0,speed:0,castSpeed:0,armor:0,crit:0,regen:0};for(const item of Object.values(p.runGear||{})){const slot=SLOTS.find(s=>s.id===item.slot);if(!slot)continue;const scale=1+(item.level-1)*.3;for(const key of Object.keys(stats))stats[key]+=(slot[key]||0)*scale;}return stats;}
export function affinity(p,season){const matches=Object.values(p.runGear||{}).filter(i=>i.season===season),n=matches.length,rank=matches.reduce((s,i)=>s+i.level-1,0),attack=.65+n*.28+rank*.035;return {count:n,attack,bossAttack:Math.max(.65,Math.min(2,attack)),mitigation:Math.min(.65,n*.08+rank*.004)};}
export function outgoing(p,e){const a=affinity(p,e.season);return e.kind==='boss'||e.kind==='mini'?a.bossAttack:a.attack;}
export function incoming(p,season){return 1.8*(1-affinity(p,season).mitigation)*(1-Math.min(.4,p.armor||0));}
export function money(value){return Math.round((Number(value)||0)*100)/100;}
export function awardGold(g,amount){const value=money(amount);g.coins=money(g.coins+value);for(const p of g.players){p.gold=money(p.gold+value);p.earnedGold=money((p.earnedGold||0)+value);}}
export function permanentAction(profile,action={}){
 profile.coins=Number.isFinite(profile.coins)?Math.max(0,money(profile.coins)):0;profile.permanentGear||={};profile.recoveryTraining=Math.max(0,Math.min(PERMANENT_RULES.maxRecoveryLevel,Math.floor(profile.recoveryTraining||0)));
 const slot=SLOTS.find(s=>s.id===action.slot),season=REGIONS.find(r=>r.id===action.season);
 if(action.action==='buyGear'){
  if(!slot||!season)return '请选择有效的装备部位和属性';if(profile.permanentGear[slot.id])return '这个部位已永久解锁';
  const cost=slot.price*PERMANENT_RULES.gearMultiplier;if(profile.coins<cost)return `金币不够，需要 ${cost} 金币`;
  profile.coins-=cost;profile.permanentGear[slot.id]=season.id;return null;
 }
 if(action.action==='setSeason'){
  if(!slot||!season)return '请选择有效的装备部位和属性';if(!profile.permanentGear[slot.id])return '这个部位尚未解锁';profile.permanentGear[slot.id]=season.id;return null;
 }
 if(action.action==='recoveryUpgrade'){
  if(profile.recoveryTraining>=PERMANENT_RULES.maxRecoveryLevel)return '恢复训练已满级';const cost=PERMANENT_RULES.recoveryCosts[profile.recoveryTraining];if(profile.coins<cost)return `金币不够，需要 ${cost} 金币`;
  profile.coins-=cost;profile.recoveryTraining++;return null;
 }
 return '未知的永久培养操作';
}
export function bankRunGold(profile,player,rate=1){const earned=Math.max(0,money(player?.earnedGold||0)),amount=money(earned*Math.max(0,Math.min(1,Number(rate)||0)));profile.coins=money((Number.isFinite(profile.coins)?Math.max(0,money(profile.coins)):0)+amount);if(player)player.earnedGold=0;return amount;}
const humans = g => {
 const list = (g.players || []).filter(a => !a.isBot);
 return list.length ? list : (g.players || []);
};
function spendPlayerGold(p, cost, apply) {
 const before = gearStats(p);
 p.gold = money(p.gold - cost);
 const starterSpend = Math.min(p.starterGold || 0, cost);
 p.starterGold = money(Math.max(0, (p.starterGold || 0) - starterSpend));
 p.earnedGold = money(Math.max(0, (p.earnedGold || 0) - (cost - starterSpend)));
 apply();
 applyGearDelta(p, before);
}
function applyGearDelta(p, before, preserveFraction = false) {
 const after = gearStats(p);
 const oldMax = p.maxHp;
 p.maxHp += after.hp - before.hp;
 p.hp = preserveFraction ? (p.dead ? 0 : p.hp / oldMax * p.maxHp) : Math.min(p.maxHp, p.hp + after.hp - before.hp);
 p.power += after.power - before.power;
 p.speed += after.speed - before.speed;
 for (const key of ['castSpeed', 'armor', 'crit', 'regen']) p[key] = (p[key] || 0) + (after[key] - before[key]);
}
// Only the six run slots follow the leader. Keep the bot's own progression and wallet.
export function syncCompanionGear(bot, leader) {
 if (!bot.isBot || leader.isBot || inCamp(leader)) return;
 const changed = SLOTS.some(({ id }) => {
  const a = bot.runGear[id], b = leader.runGear[id];
  return a?.id !== b?.id || a?.level !== b?.level || a?.season !== b?.season;
 });
 if (!changed) return;
 const before = gearStats(bot);
 bot.runGear = structuredClone(leader.runGear);
 applyGearDelta(bot, before, true);
}
function checkCampPreconditions(g, id) {
 const p = g.players.find(player => player.id === id && !player.isBot);
 if (g.status !== 'playing' || !p || p.dead || !inCamp(p)) return { error: '请先回到地图中央营地' };
 const h = humans(g);
 if (h.some(a => a.dead || !inCamp(a))) return { error: '所有人都要活着回到中央营地才能交易' };
 if (h.some(a => a.choices.length)) return { error: '请先选择升级' };
 return { player: p };
}
export function campAction(g,id,action){
 const { player: p, error } = checkCampPreconditions(g, id);
 if (error) return error;
 let cost=0,apply;const owned=SLOTS.some(s=>s.id===action.slot)&&Object.hasOwn(p.runGear,action.slot)?p.runGear[action.slot]:null;
 if(action.action==='buy'){const item=merchantItems.find(i=>i.id===action.itemId);if(!item)return '装备不存在';if(p.runGear[item.slot])return '该部位已有装备，请使用锻造更换属性';cost=item.price;apply=()=>{p.runGear[item.slot]={...item,level:1};};}
 else if(action.action==='forge'){const region=REGIONS.find(r=>r.id===action.season);if(!owned||!region)return '请选择已有装备及有效属性';if(owned.season===region.id)return '装备已是该属性';cost=CAMP_RULES.forgeCost;apply=()=>{const item=merchantItems.find(i=>i.slot===owned.slot&&i.season===region.id);p.runGear[owned.slot]={...item,level:owned.level};};}
 else if(action.action==='upgrade'){if(!owned||owned.level>=CAMP_RULES.maxGearLevel)return '装备已满级或不存在';cost=CAMP_RULES.upgradeCosts[owned.level-1];apply=()=>owned.level++;}
 else if(action.action==='heal'){if(p.hp>=p.maxHp)return '生命已满';cost=CAMP_RULES.healPrice;apply=()=>{p.hp=p.maxHp;for(const pet of g.pets.filter(a=>a.ownerId===p.id&&a.hp>0))pet.hp=pet.maxHp;};}
 else return '未知营地操作';
 if(p.gold<cost)return `金币不足，需要 ${cost} 金币`;
 spendPlayerGold(p, cost, apply);
 return null;
}
export function buySeasonSet(g, id, season) {
 const { player: p, error } = checkCampPreconditions(g, id);
 if (error) return error;
 const region = REGIONS.find(r => r.id === season);
 if (!region) return '请选择有效季节属性';
 const missing = SLOTS.filter(s => !Object.hasOwn(p.runGear || {}, s.id));
 if (!missing.length) return '六个部位均已有装备，可使用全套重铸更换属性';
 const totalCost = money(missing.reduce((sum, s) => sum + s.price, 0));
 if (p.gold < totalCost) return `金币不足，买齐剩余 ${missing.length} 件需要 ${totalCost} 金币（还差 ${money(totalCost - p.gold)} 金币）`;
 spendPlayerGold(p, totalCost, () => {
  for (const s of missing) {
   const item = merchantItems.find(i => i.slot === s.id && i.season === region.id);
   if (item) p.runGear[s.id] = { ...item, level: 1 };
  }
 });
 return null;
}
export function reforgeAllEquipment(g, id, season) {
 const { player: p, error } = checkCampPreconditions(g, id);
 if (error) return error;
 const region = REGIONS.find(r => r.id === season);
 if (!region) return '请选择有效季节属性';
 const ownedList = Object.values(p.runGear || {}).filter(Boolean);
 if (!ownedList.length) return '尚未拥有任何装备，请先购买';
 const toReforge = ownedList.filter(item => item.season !== region.id);
 if (!toReforge.length) return '当前已拥有的装备已全部是该季节属性';
 const totalCost = money(toReforge.length * CAMP_RULES.forgeCost);
 if (p.gold < totalCost) return `金币不足，重铸 ${toReforge.length} 件装备需要 ${totalCost} 金币（还差 ${money(totalCost - p.gold)} 金币）`;
 spendPlayerGold(p, totalCost, () => {
  for (const oldItem of toReforge) {
   const nextItem = merchantItems.find(i => i.slot === oldItem.slot && i.season === region.id);
   if (nextItem) p.runGear[oldItem.slot] = { ...nextItem, level: oldItem.level };
  }
 });
 return null;
}
export function runeReward(g,victory,aborted=false){const earned=Math.floor(g.kills/30)+(g.bossKills||0)*15+(victory?40:0);return Math.max(0,Math.floor(earned*(aborted?.5:1)));}
export function upgradeStar(profile,character){if(!['shade','bloom','gale','blade'].includes(character))return '角色不存在';profile.stars||={};const level=profile.stars[character]||0;if(level>=5)return '该角色已达到五星';const cost=STAR_COSTS[level];if((profile.runes||0)<cost)return `铭文不足，需要 ${cost} 枚`;profile.runes-=cost;profile.stars[character]=level+1;return null;}

// Growth is monotonic within a run: one time tier per minute, plus the strongest
// player's mean paid upgrades across six slots. Reforging alone never raises it.
export function enemyGrowth(g,kind){
 const minute=Math.min(12,Math.floor(g.time/60));
 const tier=Math.min(2,Math.floor(minute/4));
 const gearRank=Math.max(0,...g.players.map(p=>Object.values(p.runGear||{}).reduce((n,item)=>n+item.level-1,0)/6));
 const boss=kind==='mini'||kind==='boss';
 const late=Math.max(0,minute-8);
 const health=boss?1+minute*.025+minute*minute*.0015:(1+minute*.16+minute*minute*.009)*(1+late*late*.018);
 return {minute,tier,gearRank,hp:health*(1+gearRank*.08),damage:(1+minute*.025+minute*minute*.0008)*(1+gearRank*.03),speed:1+minute*.008,bulletSpeed:1+minute*.025+minute*minute*.0015,key:`${minute}:${gearRank}`};
}
export function enemyRadiusForTier(baseRadius,tier=1){
 const index=Math.max(0,Math.min(2,Number.isInteger(tier)?tier:1));
 // Regular mobs grow/shrink visibly; large boss bodies keep the older restrained scale.
 const scales=baseRadius>=39?[1,1.04,1.08]:[.92,1,1.12];
 return Math.round(baseRadius*scales[index]*10)/10;
}
export function refreshEnemyGrowth(g,e){
 if(e.baseMaxHp===undefined)return;
 const growth=enemyGrowth(g,e.kind);if(e.growthKey===growth.key)return;
 const fraction=Math.max(0,e.hp/e.maxHp);e.maxHp=Math.round(e.baseMaxHp*growth.hp);e.hp=Math.min(e.maxHp,fraction*e.maxHp);e.damage=e.baseDamage*growth.damage;e.speed=e.baseSpeed*growth.speed;e.tier=growth.tier;e.radius=enemyRadiusForTier(e.baseRadius??e.radius,growth.tier);e.growthKey=growth.key;
}
