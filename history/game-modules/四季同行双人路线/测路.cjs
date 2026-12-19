const vm=require('node:vm'),fs=require('node:fs'),path=require('node:path').posix,assert=require('node:assert/strict');
const {files,points,hashes}=JSON.parse(fs.readFileSync(0,'utf8'));
const context=vm.createContext({}, {codeGeneration:{strings:false,wasm:false}});
const mods={};for(let [id,code] of Object.entries(files)){
 if(id==='game.js')code+='\nexport {gameArena,rescueHit,monumentGuardianPoint};';
 mods[id]=new vm.SourceTextModule(code,{identifier:id,context});
}
(async()=>{
for(let mod of Object.values(mods))if(mod.status==='unlinked')await mod.link((key,ref)=>mods[path.join(path.dirname(ref.identifier),key)]);
for(let mod of Object.values(mods))await mod.evaluate({timeout:2000});
const w=mods['public/world.js'].namespace,c=mods['public/collision.js'].namespace,g=mods['game.js'].namespace,ca=mods['campaign.js'].namespace;
const xy=({x,y})=>[x,y],pt=([x,y])=>({x,y}),dist=(a,b)=>Math.hypot(a[0]-b[0],a[1]-b[1]),round=x=>+x.toFixed(2),camp=xy(w.CAMP);
const obs=[...w.TREE_OBSTACLES,...w.ROCK_OBSTACLES],sites=g.EXPLORATION_SITES.map(xy),checks={trees:w.TREE_OBSTACLES.length,rocks:w.ROCK_OBSTACLES.length,sweeps:0,reverse:0,escapes:0,revivals:0,rest:0};
const make=preset=>g.createGame({preset,players:[{id:'p1',character:'shade'},{id:'p2',character:'bloom'}],seed:13});
const step=(a,b,t)=>[a[0]+(b[0]-a[0])*t,a[1]+(b[1]-a[1])*t];
const gap=(a,b,o)=>{let x=b[0]-a[0],y=b[1]-a[1];return dist(xy(o),step(a,b,Math.min(1,Math.max(0,((o.x-a[0])*x+(o.y-a[1])*y)/(x*x+y*y||1)))))-o.radius-22};
const clearance=(a,b)=>Math.min(...obs.map(o=>gap(a,b,o)));
const size=p=>p.slice(1).reduce((n,b,i)=>n+dist(p[i],b),0);
function avoid(a,b,h=0){
 const block=obs.find(o=>gap(a,b,o)<3);
 if(!block)return [a,b];
 if(h>10)throw Error('route '+a+' / '+b);
 let cand=[];for(let i=0;i<32;i++)for(let r of [block.radius+30,block.radius+45,block.radius+75,block.radius+110]){
 let x=[Math.round(block.x+r*Math.cos(i*Math.PI/16)),Math.round(block.y+r*Math.sin(i*Math.PI/16))];
 if(gap(a,x,block)>=3&&gap(x,b,block)>=3&&clearance(x,x)>=3)cand.push(x)}
 let x=cand.sort((u,v)=>dist(a,u)+dist(u,b)-dist(a,v)-dist(v,b))[0];assert(x,'no bypass '+a+' / '+b+' '+block.id);
 return [...avoid(a,x,h+1),...avoid(x,b,h+1).slice(1)]
}
function route(a,...stops){let p=[a];for(let b of stops)if(dist(p.at(-1),b)>0)p.push(...avoid(p.at(-1),b).slice(1));return p}
function verify(p,game,time,field=false){
 const arena=g.gameArena({...game,time});let min=1e5;
 for(let i=0;i<p.length;i++){
 let a=p[Math.max(0,i-1)],b=p[i],q=pt(b);w.constrainPlayer(q,arena,22);assert(dist(xy(q),b)<1e-5,'bounds '+b+' '+time);
 if(field)assert(gap(a,b,w.CAMP)>-22,'cross camp '+a+' '+b);
 c.moveAgainstObstacles(q,...a,22);checks.sweeps++;assert(dist(xy(q),b)<1e-4,'collision '+b);min=Math.min(min,clearance(a,b));
 }return round(min)
}
const samples=points.map((at,i)=>{
 let o=obs.slice().sort((a,b)=>gap(at,at,a)-gap(at,at,b))[0],q=pt(at);c.moveAgainstObstacles(q,...at,22);
 let l=dist(at,xy(o)),b=step(xy(o),at,(o.radius+34)/l).map(Math.round),target=xy(w.REGIONS[[0,1,1,2,3,3][i]]),p=route(camp,b,target),game=make('standard');
 let min=verify(p,game,60);verify([...p].reverse(),game,60);checks.reverse++;
 console.error(i+1,o.id,at,round(gap(at,at,o)),b,min);return {at,rawGap:round(gap(at,at,o)),object:o.id,offset:round(dist(xy(q),at)),bypass:b,min,path:p}
});
const runs=[];
for(let kind of ['ring','branch'])for(let mode of ['standard','stage'])for(let down of [0,1]){
 let game=make(mode),r=game.players,other=1-down,ring=kind==='ring',here=r.map(xy),time=0,total=0,steps=[],min=1e4,threshold=g.rescueRequirement(1),rescue=0;
 let home=[[2355,1600],[2445,1600]],north=[[2350,1300],[2450,1300]],south=[[2350,1900],[2450,1900]];
 function add(name,stops,hold=0,field=false){
 const paths=here.map((a,i)=>route(a,...stops[i])),lens=paths.map(size);
 time+=Math.max(...lens)/230+hold;total+=lens[0]+lens[1];here=paths.map(p=>p.at(-1));
 const exits=here.map((a,i)=>route(a,home[i]));
 for(let i=0;i<2;i++){min=Math.min(min,verify(paths[i],game,time,field));verify(exits[i],game,time+size(exits[i])/230);checks.escapes++;
 Object.assign(r[i],pt(here[i]))}
 steps.push({name,paths,exits,time:round(time),len:lens.map(round),at:here,hold,arena:g.gameArena({...game,time})});
 }
 add('起点',[[],[]]);
 add('分流',sites.slice(0,2).map((s,i)=>ring?[s]:[north[i],s]));
 r[down].dead=true;r[down].downCount=1;r[down].hp=0;
 add('倒地',[[],[]],0,true);
 let dest=[sites[down][0]+(down?-70:70),1230],to=ring?[dest]:[north[other],north[down],dest];
 add('绕行救援',down?[to,[]]:[[],to],0,true);rescue=steps.at(-1).len[other];
 assert(!c.segmentBlockedByObstacle(r[other],r[down],4));assert(dist(...here)===70);
 for(let k=1;k<=2;k++){g.rescueHit(game,r[down],threshold/2,r[other]);assert.equal(r[down].dead,k===1);add(k===1?'首次命中':'救起',[[],[]],1,true)}
 assert.equal(r[down].hp,r[down].maxHp*.55);assert.equal(r[down].invulnerable,3);checks.revivals++;
 add('北口会合',north.map(s=>[s]),0,true);
 add('再分流',ring?[[[1400,1600],sites[3]],[[3400,1600],sites[2]]]:[[[2120,1600],south[0],sites[3]],[[2680,1600],south[1],sites[2]]],0,true);
 add('南口集结',south.map(s=>[s]),0,true);
 add('首领前沿',[[[2280,2090]],[[2520,2090]]],0,true);
 let sampleBoss=[2400,2350];assert(clearance(sampleBoss,sampleBoss)>26);
 add('先行回营',[[home[0]],[]]);assert(w.inCamp(r[0])&&!w.inCamp(r[1]));
 let before=game.time;g.setInput(game,r[1].id,{x:0,y:-1});let yy=r[1].y;g.tick(game,.04);assert(game.time===before&&r[1].y<yy);assert(ca.campAction(game,r[0].id,{action:'heal'}));checks.rest++;
 add('双人回营',[[],[home[1]]]);assert(r.every(w.inCamp));r[0].hp=1;assert.equal(ca.campAction(game,r[0].id,{action:'heal'}),null);
 assert(time<game.rules.duration);runs.push({kind,mode,down,length:round(total),rescue,finish:round(time),min,steps,sampleBoss});
}
process.stdout.write(JSON.stringify({hashes,checks,samples,runs,sites:g.EXPLORATION_SITES,obs:obs.map(o=>[round(o.x),round(o.y),round(o.radius),o.id[0]]),rules:g.RUN_PRESETS}));
})().catch(e=>{console.error(e);process.exitCode=1})
