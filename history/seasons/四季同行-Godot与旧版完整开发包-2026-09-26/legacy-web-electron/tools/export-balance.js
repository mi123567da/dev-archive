import {REGIONS,WORLD} from '../public/world.js';
// Exports authoritative catalog and sampled boss stats for the Excel workbook.
import fs from 'node:fs';
import vm from 'node:vm';
import {catalog,createGame,spawnEnemy,RUN_RULES} from '../game.js';
import {careerThreshold} from '../content.js';
import {PET_RULES,syncPets} from '../pets.js';
import {musicTracks} from '../public/music-score.js';
const source=fs.readFileSync('game.js','utf8');
const difficulties=vm.runInNewContext('('+source.match(/const DIFFICULTIES = (\{[\s\S]*?\n\});/)[1]+')');
const enemies=vm.runInNewContext('('+source.match(/const base = (\{[\s\S]*?\n  \})\[kind\]/)[1]+')');
const bosses=[];
for(const encounter of catalog.encounters)for(const difficulty of Object.keys(difficulties))for(const count of [1,2])for(const kind of ['mini','boss']){
 const region=REGIONS[Math.floor(encounter.id/4)],stage=catalog.stages[0];
 const g=createGame({stage:0,difficulty,players:Array.from({length:count},(_,i)=>({id:String(i),metaLevel:1})),seed:1});
 const at=(region.index+1+(kind==='boss'?4:0))*180;g.time=at;
 const e=spawnEnemy(g,kind,{region,encounterId:encounter.id});
 bosses.push({stage:stage.id+1,stageName:stage.name,season:region.name,name:e.bossName,kind,difficulty:difficulties[difficulty].name,players:count,time:at,hp:e.maxHp,damage:+e.damage.toFixed(4),speed:+e.speed.toFixed(4),radius:e.radius,xp:e.xp,bgm:`boss-${encounter.id}-${kind}`});
}
const petStats=[];for(const kind of ['dragon','dog','spirit'])for(let level=1;level<=(kind==='spirit'?1:5);level++){const g=createGame({players:[{id:'p',character:'gale'}]});g.players[0].petLevels[kind]=level;syncPets(g,g.players[0]);const p=g.pets[0];petStats.push({kind,level,count:g.pets.length,hp:p.maxHp,radius:p.radius,damage:PET_RULES[kind].damage*(kind==='dragon'?1+(level-1)*.38:1+(level-1)*.12),cooldown:PET_RULES[kind].cooldown,range:PET_RULES[kind].range+(kind==='dragon'?(level-1)*15:0)});}
fs.mkdirSync('exports',{recursive:true});
fs.writeFileSync('exports/balance-data.json',JSON.stringify({world:WORLD,petStats,rules:RUN_RULES,catalog,difficulties,enemies,bosses,musicTracks,career:Array.from({length:30},(_,i)=>({level:i+1,xp:careerThreshold(i+1)}))},null,2));
console.log('Exported 256 boss configurations, 36 scores and catalog.');
