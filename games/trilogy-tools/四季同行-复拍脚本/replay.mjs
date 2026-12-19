import {blade} from './blade.mjs';
import {createGame,tick,setInput,directorAction,activateAbility,snapshot} from './copy/app/game.js';
import {regionAt} from './copy/app/public/world.js';
import {winter} from './winter.mjs';
import fs from 'node:fs';
import assert from 'node:assert/strict';
const plan=[
  {name:'roster',length:144},
  {name:'spring',seed:1219,hero:'shade',ally:'bloom',length:174,skip:20},
  {name:'blade',seed:2,hero:'blade',ally:null,difficulty:'hard',length:102,skip:18,tickStart:1783},
  {name:'summer',seed:1220,hero:'blade',ally:'gale',length:111,skip:16,boss:true},
  {name:'autumn',seed:1221,hero:'bloom',ally:'shade',length:123,skip:20,boss:true},
  {name:'winter',seed:505,hero:'shade',ally:'bloom',length:252,skip:8,boss:true,angle:5.76,hold:60,difficulty:'nightmare'}
];
function scene(o){
 if(o.name==='winter')return winter(o);
 const g=createGame({seed:o.seed,preset:'standard',difficulty:'normal',players:[
   {id:'lead',name:'旅人甲',character:o.hero},{id:'partner',name:'同行伙伴·'+{bloom:'花医',gale:'风伴',shade:'影猎'}[o.ally],character:o.ally,isBot:true}
 ]});
 const [p,b]=g.players;
 assert.ok(directorAction(g,p.id,'teleportSeason',{season:o.name}).ok);
 if(o.boss)assert.ok(directorAction(g,p.id,'summonSeasonBoss').ok);
 function step(f){
    const boss=g.enemies.find(e=>e.isShowcaseBoss);
    let x=0,y=0,dash=false;
    if(o.name==='spring'){
      const angle=3.67-f*.009;x=Math.cos(angle);y=Math.sin(angle);
      if(f>101){x=.7;y=.57;}
      if(f===54)dash=true;
      if(f===93)assert.ok(directorAction(g,p.id,'triggerCoopCombo').ok);
    }else if(o.name==='summer'){
      const a=f<45?.35:f<94?2.1:3.9;x=Math.cos(a);y=Math.sin(a);
      if(f===79)dash=true;
    }else{
      const a=1.25+f*.022;x=Math.cos(a);y=Math.sin(a);
      if(f===94)dash=true;
    }
    const aimX=boss?.x??p.x+x*240,aimY=boss?.y??p.y+y*240;
    setInput(g,p.id,{x,y,dash,aimX,aimY});
    const slots=({spring:{68:'primary',153:'secondary'},summer:{25:'utility',46:'primary',89:'secondary'},autumn:{38:'primary',65:'secondary',98:'utility'}})[o.name];
    if(slots[f])activateAbility(g,p.id,slots[f],{x:aimX,y:aimY});
    tick(g,1/30);
 }
 return {g,step};
}
fs.mkdirSync('replay',{recursive:true});
for(const o of plan.slice(1)){
 if(o.name==='blade'){blade(o);continue;}
 const sim=scene(o),g=sim.g,p=g.players[0],arr=[],facts=[];
 for(let f=0;f<o.length+o.skip;f++){
   sim.step(f);
   const state=snapshot(g);
   const stats={f,hp:Math.round(p.hp),x:Math.round(p.x),y:Math.round(p.y),season:regionAt(p.x,p.y).id,move:state.players[0].moving,dead:p.dead,rescue:p.reviveProgress,bloomX:Math.round(g.players[1].x-p.x),bloomY:Math.round(g.players[1].y-p.y),allyHP:Math.round(g.players[1].hp),kills:g.kills,foes:g.enemies.length,combo:state.comboBeams.map(b=>b.title),boss:state.boss?.name,choices:p.choices.length};
   if(f%30===0)console.log(o.name,f,stats.season,stats.x,stats.y,stats.hp,stats.dead,stats.rescue,stats.foes,stats.combo,stats.choices);
   facts.push(stats);arr.push({state,input:{x:p.input.x,y:p.input.y,dash:p.input.dash}});
 }
 if(sim.stats)console.log('winter',sim.stats());
 fs.writeFileSync('replay/'+o.name+'.json',JSON.stringify(arr));
 fs.writeFileSync('replay/'+o.name+'-events.json',JSON.stringify(facts));
 assert.ok(!facts.some(s=>s.choices>0||s.allyHP===0));
 assert.equal(g.status,'playing');
 if(o.name==='winter')assert.ok(sim.stats().revive>sim.stats().down&&sim.stats().down>0);
}
fs.writeFileSync('replay/plan.json',JSON.stringify(plan,null,2));
