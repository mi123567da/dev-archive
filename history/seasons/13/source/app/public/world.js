// Shared continuous world coordinates, used by renderer and authoritative server.
export const WORLD = Object.freeze({width:4800,height:3200});
// radius/wardRadius are the only gameplay camp boundary. safeRadius is retained
// solely as terrain-placement clearance so scenery does not crowd the camp.
export const CAMP = Object.freeze({x:2400,y:1600,radius:155,safeRadius:620,wardRadius:155});
// Shared deterministic scenery keeps visible forest props and server collision
// geometry in lockstep in solo and network play.
// Keep two exits open in the grove west of the camp. Apply the offset to
// the shared scenery point so the rendered tree and both collision grids agree.
const groveOffsets=new Map([[2254,36]]);
export const WORLD_DECORATIONS=Object.freeze(Array.from({length:2720},(_,i)=>{const random=n=>{const v=Math.sin((i+1)*127.1+n*311.7)*43758.5453;return v-Math.floor(v);};return{x:random(1)*WORLD.width+(groveOffsets.get(i)??0),y:random(2)*WORLD.height,r:random(3),kind:Math.floor(random(4)*8),rotation:random(5)*Math.PI*2};}));
export const TREE_OBSTACLES=Object.freeze(WORLD_DECORATIONS.filter(d=>d.kind===7&&d.r>=.56&&Math.hypot(d.x-CAMP.x,d.y-CAMP.y)>=230).map((d,index)=>Object.freeze({id:`tree-${index}`,x:d.x,y:d.y+7,radius:12+d.r*8,projectileRadius:25+d.r*13,size:22+d.r*20,rotation:d.rotation,r:d.r})));
export const ARENA_RULES=Object.freeze({start:60,end:720,minWidth:1400,minHeight:900});
export function playerArena(time=0,duration=ARENA_RULES.end){
 const end=Number.isFinite(duration)&&duration>0?duration:ARENA_RULES.end;
 const start=Math.min(ARENA_RULES.start,Math.round(end*0.15));
 const progress=Math.max(0,Math.min(1,(time-start)/Math.max(1,end-start)));
 const left=(WORLD.width-ARENA_RULES.minWidth)*progress/2,top=(WORLD.height-ARENA_RULES.minHeight)*progress/2;
 return {left,top,right:WORLD.width-left,bottom:WORLD.height-top,progress};
}
export function constrainPlayer(p,arena=playerArena(),radius=22){
 p.x=Math.max(arena.left+radius,Math.min(arena.right-radius,p.x));p.y=Math.max(arena.top+radius,Math.min(arena.bottom-radius,p.y));return p;
}
// Keep the complete actor body inside the server's current arena. A small
// inner margin lets pursuers flow beside the edge instead of pinning to it.
export function constrainActor(actor,arena=playerArena(),radius=0,margin=24){
 const inset=Math.max(0,radius)+margin;
 actor.x=Math.max(arena.left+inset,Math.min(arena.right-inset,actor.x));
 actor.y=Math.max(arena.top+inset,Math.min(arena.bottom-inset,actor.y));
 return actor;
}
export const REGIONS = Object.freeze([
 {id:'spring',name:'春',corner:'左上',x:480,y:440,index:0,element:'破芽',color:'#7d9362'},
 {id:'summer',name:'夏',corner:'右上',x:4320,y:440,index:1,element:'寒潮',color:'#ab975d'},
 {id:'autumn',name:'秋',corner:'右下',x:4320,y:2760,index:2,element:'燎原',color:'#9c7d56'},
 {id:'winter',name:'冬',corner:'左下',x:480,y:2760,index:3,element:'暖阳',color:'#b7c9c6'}
]);
// Only the larger procedurally scattered boulders block movement and attacks.
// Keep clear the camp/spawn area, seasonal waystones and the closing arena.
const finalArena=playerArena(ARENA_RULES.end),waystoneClearance=250,finalArenaClearance=100;
export const ROCK_OBSTACLES=Object.freeze(WORLD_DECORATIONS.filter(d=>d.kind===3&&d.r>=.9&&Math.hypot(d.x-CAMP.x,d.y-CAMP.y)>=CAMP.safeRadius&&REGIONS.every(region=>Math.hypot(d.x-region.x,d.y-region.y)>=waystoneClearance)&&!(d.x>=finalArena.left-finalArenaClearance&&d.x<=finalArena.right+finalArenaClearance&&d.y>=finalArena.top-finalArenaClearance&&d.y<=finalArena.bottom+finalArenaClearance)).map((d,index)=>Object.freeze({id:`rock-${index}`,x:d.x,y:d.y,radius:8+d.r*4,projectileRadius:10+d.r*4,r:d.r})));
const smooth = t => {t=Math.max(0,Math.min(1,t));return t*t*(3-2*t);};
export function seasonWeights(x,y){const u=smooth((x-1980)/840),v=smooth((y-1240)/720);return [(1-u)*(1-v),u*(1-v),u*v,(1-u)*v];}
export function regionAt(x,y){const w=seasonWeights(x,y);return REGIONS[w.indexOf(Math.max(...w))];}
export function mixedSeason(x,y,roll){const w=seasonWeights(x,y);for(let i=0;i<4;i++){roll-=w[i];if(roll<=0)return REGIONS[i];}return REGIONS[3];}
export function inCamp(p){return Math.hypot(p.x-CAMP.x,p.y-CAMP.y)<=CAMP.radius;}
// Only the inner camp circle is a sanctuary; safeRadius never affects combat.
export function inSanctuary(p){return inCamp(p);}
export function mixColor(x,y,colors){const w=seasonWeights(x,y),rgb=[0,0,0];colors.forEach((hex,i)=>{for(let c=0;c<3;c++)rgb[c]+=parseInt(hex.slice(1+c*2,3+c*2),16)*w[i];});return '#'+rgb.map(c=>Math.round(c).toString(16).padStart(2,'0')).join('');}
