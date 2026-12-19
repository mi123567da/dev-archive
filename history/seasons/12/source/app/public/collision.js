import {WORLD,CAMP,TREE_OBSTACLES,ROCK_OBSTACLES,playerArena,constrainPlayer} from './world.js';
const clamp=(v,a,b)=>Math.max(a,Math.min(b,v));
export const bodyRadius=body=>body.radius||22;
const obstacles=[...TREE_OBSTACLES,...ROCK_OBSTACLES],obstacleCell=160,obstacleGrid=new Map();
for(const obstacle of obstacles){const key=`${Math.floor(obstacle.x/obstacleCell)},${Math.floor(obstacle.y/obstacleCell)}`;if(!obstacleGrid.has(key))obstacleGrid.set(key,[]);obstacleGrid.get(key).push(obstacle);}
function nearbyObstacles(x,y,radius){const found=[];for(let cx=Math.floor((x-radius)/obstacleCell);cx<=Math.floor((x+radius)/obstacleCell);cx++)for(let cy=Math.floor((y-radius)/obstacleCell);cy<=Math.floor((y+radius)/obstacleCell);cy++)found.push(...(obstacleGrid.get(`${cx},${cy}`)||[]));return found;}
// 只读的邻域查询：AI 同伴用它提前绕开树干和岩石，不必先撞上去再被纠正。
export function obstaclesNear(x,y,radius=64){return nearbyObstacles(x,y,radius);}
function resolveObstaclesAt(position,radius){
 for(let pass=0;pass<3;pass++){let moved=false;for(const obstacle of nearbyObstacles(position.x,position.y,radius+24)){const dx=position.x-obstacle.x,dy=position.y-obstacle.y,gap=radius+obstacle.radius,d=Math.hypot(dx,dy);if(d>=gap)continue;const angle=d?Math.atan2(dy,dx):((obstacle.id.length%8)*Math.PI/4);position.x=obstacle.x+Math.cos(angle)*gap;position.y=obstacle.y+Math.sin(angle)*gap;moved=true;}if(!moved)break;}
 return position;
}
// Sweep movement in short segments so a dash cannot tunnel through a trunk;
// radial correction lets actors slide around its edge instead of snagging.
export function moveAgainstObstacles(position,fromX=position.x,fromY=position.y,radius=bodyRadius(position)){
 const dx=position.x-fromX,dy=position.y-fromY,distance=Math.hypot(dx,dy),steps=Math.max(1,Math.ceil(distance/Math.max(5,radius*.4))),current={x:fromX,y:fromY};
 for(let i=0;i<steps;i++){current.x+=dx/steps;current.y+=dy/steps;resolveObstaclesAt(current,radius);}
 position.x=current.x;position.y=current.y;return position;
}
export function segmentBlockedByObstacle(a,b,padding=0){
 const dx=b.x-a.x,dy=b.y-a.y,length2=dx*dx+dy*dy||1,mx=(a.x+b.x)/2,my=(a.y+b.y)/2,reach=Math.hypot(dx,dy)/2+42+padding;
 for(const obstacle of nearbyObstacles(mx,my,reach)){const t=clamp(((obstacle.x-a.x)*dx+(obstacle.y-a.y)*dy)/length2,0,1),x=a.x+t*dx,y=a.y+t*dy;if(Math.hypot(obstacle.x-x,obstacle.y-y)<obstacle.projectileRadius+padding)return true;}
 return false;
}
function constrain(body,enemy=false){
 const r=bodyRadius(body);body.x=clamp(body.x,r,WORLD.width-r);body.y=clamp(body.y,r,WORLD.height-r);
 if(enemy){const dx=body.x-CAMP.x,dy=body.y-CAMP.y,d=Math.hypot(dx,dy),clearance=CAMP.wardRadius+r;if(d<clearance){const a=d?Math.atan2(dy,dx):0;body.x=CAMP.x+Math.cos(a)*clearance;body.y=CAMP.y+Math.sin(a)*clearance;}}
}
export function resolveBodies(game){
 const bodies=[...game.players,...game.enemies.filter(e=>e.hp>0&&!(e.airborneUntil>game.elapsed)),...game.pets.filter(p=>p.hp>0&&p.reviveLeft<=0)];
 const players=new Set(game.players),enemies=new Set(game.enemies),cell=160;
 const arena=playerArena(game.time,game.rules?.duration);const bound=(b,enemy)=>{constrain(b,enemy);if(players.has(b))constrainPlayer(b,arena,bodyRadius(b));resolveObstaclesAt(b,bodyRadius(b));constrain(b,enemy);if(players.has(b))constrainPlayer(b,arena,bodyRadius(b));};
 const weight=b=>b.dead?0:players.has(b)?.25:1;
 for(const b of bodies)bound(b,enemies.has(b));
 for(let pass=0;pass<3;pass++){
  const grid=new Map();for(let i=0;i<bodies.length;i++){const b=bodies[i],key=`${Math.floor(b.x/cell)},${Math.floor(b.y/cell)}`;if(!grid.has(key))grid.set(key,[]);grid.get(key).push(i);}
  let overlap=0;
  for(let i=0;i<bodies.length;i++){
   const a=bodies[i],cx=Math.floor(a.x/cell),cy=Math.floor(a.y/cell);
   for(let x=cx-1;x<=cx+1;x++)for(let y=cy-1;y<=cy+1;y++)for(const j of grid.get(`${x},${y}`)||[]){
    if(j<=i)continue;const b=bodies[j],gap=bodyRadius(a)+bodyRadius(b)+.5,dx=b.x-a.x,dy=b.y-a.y,d=Math.hypot(dx,dy);
   if(d>=gap)continue;const wa=weight(a),wb=weight(b);if(wa+wb===0)continue;
    overlap=Math.max(overlap,gap-d);const angle=d?Math.atan2(dy,dx):(i*2.399+j*.73),nx=Math.cos(angle),ny=Math.sin(angle),push=(gap-d)/(wa+wb);
    a.x-=nx*push*wa;a.y-=ny*push*wa;b.x+=nx*push*wb;b.y+=ny*push*wb;bound(a,enemies.has(a));bound(b,enemies.has(b));
   }
  }
  if(overlap<.1)break;
 }
 // Resolve remaining dense piles with a spatially indexed placement pass.
 // Earlier bodies are fixed, so a later placement cannot reintroduce overlap.
 const placed=new Map();
 const obstruction=b=>{
  const cx=Math.floor(b.x/cell),cy=Math.floor(b.y/cell);
  for(let x=cx-1;x<=cx+1;x++)for(let y=cy-1;y<=cy+1;y++)for(const a of placed.get(`${x},${y}`)||[])
   if(Math.hypot(a.x-b.x,a.y-b.y)<bodyRadius(a)+bodyRadius(b)+.1)return a;
  return null;
 };
 for(const b of bodies){resolveObstaclesAt(b,bodyRadius(b));bound(b,enemies.has(b));
  const origin={x:b.x,y:b.y};let blocked=obstruction(b),attempt=0;
   // Hard cap: crowded piles (many enemies spawning on one spot) could previously
   // spiral forever when bound() kept pushing the body back into a placed neighbour.
   while(blocked&&attempt<64){
   if(attempt<12){const angle=Math.atan2(b.y-blocked.y,b.x-blocked.x)||attempt*2.4;const gap=bodyRadius(b)+bodyRadius(blocked)+.3;b.x=blocked.x+Math.cos(angle)*gap;b.y=blocked.y+Math.sin(angle)*gap;}
   else{const step=attempt-11,angle=step*2.399963,range=Math.sqrt(step)*12;b.x=origin.x+Math.cos(angle)*range;b.y=origin.y+Math.sin(angle)*range;}
   bound(b,enemies.has(b));blocked=obstruction(b);attempt++;
  }
  const key=`${Math.floor(b.x/cell)},${Math.floor(b.y/cell)}`;if(!placed.has(key))placed.set(key,[]);placed.get(key).push(b);
 }
}
// Conservative local prediction uses the last known nearby bodies as obstacles.
export function projectMovement(position,self,bodies){
 for(let pass=0;pass<3;pass++)for(const other of bodies){
  if(other.airborne||other.id===self.id||other.hp<=0&&!other.dead)continue;
  const dx=position.x-other.x,dy=position.y-other.y,d=Math.hypot(dx,dy),gap=bodyRadius(self)+bodyRadius(other);
  if(d<gap){const angle=d?Math.atan2(dy,dx):0;position.x=other.x+Math.cos(angle)*gap;position.y=other.y+Math.sin(angle)*gap;}
 }
 resolveObstaclesAt(position,bodyRadius(self));constrain(position);return position;
}
