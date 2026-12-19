import {createGame,tick,setInput,directorAction,activateAbility} from './copy/app/game.js';
export function winter({seed=505,hero='shade',difficulty='hard',angle=2.7,hold=85}={}){
 const g=createGame({seed,preset:'standard',difficulty,players:[{id:'lead',name:'旅人甲',character:hero},{id:'partner',name:'同行伙伴·花医',character:'bloom',isBot:true}]});
 const [p,b]=g.players;
 directorAction(g,p.id,'teleportSeason',{season:'winter'});
 directorAction(g,p.id,'summonSeasonBoss');
 let down=-1,revive=-1,first=-1,vis=0,near=0,exposed=0,bodyClear=0;
 function step(f){
  const boss=g.enemies.find(e=>e.isShowcaseBoss);
  const dx=boss.x-p.x,dy=boss.y-p.y;
  let x=dx/Math.max(105,Math.hypot(dx,dy)),y=dy/Math.max(105,Math.hypot(dx,dy));
  if(f<hold){x=Math.cos(angle+f*.028);y=Math.sin(angle+f*.028);}
  if(revive>=0){x=revive+30>f?-1:0.6;y=revive+30>f?0.32:1;}
  setInput(g,p.id,{x,y,aimX:boss.x,aimY:boss.y,dash:f===revive+12&&revive>=0});
  if(f===26||revive>=0&&f===revive+5)activateAbility(g,p.id,'primary');
  if(revive>=0&&f===revive+34)activateAbility(g,p.id,'secondary');
  tick(g,1/30);
  if(p.dead){
   if(down<0)down=f;
   if(p.reviveProgress>0&&first<0)first=f;
   if(Math.abs(p.x-b.x)<365&&Math.abs(p.y-b.y)<166)vis++;
   if(Math.hypot(p.x-b.x,p.y-b.y)<82)near++;
   if(Math.hypot(p.x-boss.x,p.y-boss.y)>99)exposed++;
   if(Math.abs(p.x-b.x)>90&&Math.abs(p.y-b.y)<120)bodyClear++;
  }
  if(down>=0&&!p.dead&&revive<0)revive=f;
 }
 function stats(){return {down,revive,first,vis,near,exposed,bodyClear,hp:Math.round(b.hp),kills:g.kills,choices:p.choices.length,x:Math.round(p.x),y:Math.round(p.y)}}
 return {g,step,stats};
}
if(process.argv.includes('--find')){
 for(let i=0;i<34;i++) {
 const o={angle:Math.round((i%12)*.524*100)/100,hold:60+Math.floor(i/12)*20,difficulty:i%3===2?'nightmare':'hard'};
 const w=winter(o);for(let f=0;f<440;f++){w.step(f);if(w.g.status!=='playing'||w.g.players[0].choices.length||w.stats().revive>=0&&f>w.stats().revive+65) break;}
 const s=w.stats();if(!s.choices&&s.revive>s.down&&s.down>=85&&s.revive<=370)console.log(i,JSON.stringify(o),JSON.stringify(s));
 }
}