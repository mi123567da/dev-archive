import fs from 'node:fs';
import {catalog,RUN_PRESETS} from './备份-修改前/app/game.js';
import {enemyVisualHeight,monsterSpriteKey} from './备份-修改前/app/public/sprite-art.js';
import {enemyRadiusForTier} from './备份-修改前/app/campaign.js';
const csv=(file,rows)=>fs.writeFileSync('运行记录/1218/'+file+'.csv','\ufeff'+rows.map(r=>r.map(s=>'"'+String(s).replaceAll('"','""')+'"').join(',')).join('\r\n')+'\r\n');
const ordinary=catalog.bestiary.filter(e=>!['mini','boss'].includes(e.kind)).map(e=>({...e,featuredId:e.kind==='special'?catalog.encounters[e.variant].featured.id:undefined}));
const byKey=Object.groupBy(ordinary,e=>monsterSpriteKey(e,0));
csv('S23/物种与尺寸',[['栖息区','名称','类型','异种','旧图键','共用数量','判定半径 0/1/2','绘制高度 0/1/2','行为'],...ordinary.map(e=>[e.season,e.name,e.kind,e.style||'-',monsterSpriteKey(e,0),byKey[monsterSpriteKey(e,0)].length,[e.radius,...[1,2].map(i=>enemyRadiusForTier(Math.round(e.radius/.92),i))].join('/'),[0,1,2].map(tier=>enemyVisualHeight({...e,tier})).join('/'),e.description])]);
csv('S24/原始动作映射',[['区','名','行为','帧0','帧1','帧2','攻击','素材帧数'],...ordinary.map(e=>{const keys=[...[0,1,2].map(i=>monsterSpriteKey(e,i)),monsterSpriteKey({...e,attacking:true})];return [e.season,e.name,e.style||e.kind,...keys,new Set(keys).size]})]);
const seats=[];
for(const [mode,rule] of Object.entries(RUN_PRESETS))for(let i=0;i<rule.bossCount;i++){
 const region=catalog.regions[i%4],kind=i<(rule.bossCount===4?3:rule.bossCount/2)?'mini':'boss';
 for(const enc of catalog.encounters.slice(region.index*4,region.index*4+4))seats.push([mode,i+1,rule.miniAt+i*rule.bossInterval,region.id,kind,enc.id,enc[kind==='mini'?'miniBoss':'boss'],kind+'-'+enc.id,monsterSpriteKey({kind,season:region.id,encounterId:enc.id},0)]);
}
csv('S25/席位与抽选池',[['模式','序号','计划秒','区','类型','遭遇ID','候选','复用键','原图键'],...seats]);
console.log(ordinary.length,Object.keys(byKey).length,seats.length,new Set(seats.map(row=>row[7])).size);

