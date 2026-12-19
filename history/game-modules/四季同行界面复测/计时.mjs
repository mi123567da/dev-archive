import {writeFileSync} from 'node:fs';
const results=[];
for (const source of ['备份-修改前','副本']){
 const {createSeasonHint}=await import('./'+source+'/source/app/public/hud.js');
 for(const id of ['spring','summer','autumn','winter']){
  for(const mode of ['pause','choice']) for(const point of [0.8,3.5,6.6]){
   const update=createSeasonHint();
   const player={affinities:{[id]:{bossAttack:0.7}},runGear:{weapon:{season:id==='summer'?'winter':'summer'}},choices:[]};
   const state={status:'playing',preset:'standard',persistProgress:true};
   let count=0,blocked=0,transitions=0,prev=false;
   for(let i=0;i<2000;i++){
    state.time=i/100;
    const stop=i>=point*100&&i<point*100+800;
    state.paused=stop&&mode==='pause';
    player.choices=stop&&mode==='choice'?[{}]:[];
    const shown=update(state,player,{id},true);
    if(shown){count++;if(stop)blocked++;if(!prev)transitions++;}
    prev=shown;
   }
   results.push({source,id,mode,point,seconds:count/100,blocked,transitions,ok:count===500&&!blocked&&transitions===(point===3.5?2:1)});
  }
 }
}
writeFileSync('实测/计时.json',JSON.stringify(results,null,2));
for(const source of ['备份-修改前','副本']) console.log(source,results.filter(x=>x.source===source&&x.ok).length,'/24');
if(results.some(x=>x.source==='副本'&&!x.ok))process.exitCode=1;
