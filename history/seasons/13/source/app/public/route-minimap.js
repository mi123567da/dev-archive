// All anchors use the last decoded server snapshot. Camera and DPR never move them.
import {CAMP,REGIONS,regionAt} from './world.js';

const W=168,H=112,PAD=9,TAU=2*Math.PI;
const INK='#111e25',SELF='#fff3b4',ALLY='#69f3ff',DANGER='#ff7867';

export function projection(world){
  const scale=Math.min((W-2*PAD)/world.width,(H-2*PAD)/world.height);
  const left=(W-world.width*scale)/2,top=(H-world.height*scale)/2;
  return {scale,left,top,x:v=>left+v*scale,y:v=>top+v*scale};
}

function disk(c,x,y,r,fill,stroke=INK,line=1.3){
  c.beginPath();c.arc(x,y,r,0,TAU);
  if(fill){c.fillStyle=fill;c.fill();}
  c.strokeStyle=stroke;c.lineWidth=line;c.stroke();
}

function diamond(c,x,y,r,color){
  c.beginPath();c.moveTo(x,y-r);c.lineTo(x+r,y);c.lineTo(x,y+r);c.lineTo(x-r,y);c.closePath();
  c.strokeStyle=INK;c.lineWidth=2;c.stroke();c.fillStyle=color;c.fill();
}

// Preserve the exact target anchor even when players cover its centre.
function targetBrackets(c,x,y,locked){
  c.beginPath();
  for(let i=0;i<4;i++){
    const a=TAU*(i+.5)/4;
    c.moveTo(x+10.5*Math.cos(a-.39),y+10.5*Math.sin(a-.39));
    c.arc(x,y,10.5,a-.39,a+.39);
  }
  c.lineWidth=3.6;c.strokeStyle=INK;c.stroke();
  c.lineWidth=2;c.strokeStyle=locked?'#fff9cd':DANGER;c.stroke();
}

function playerMark(c,p,own,near){
  const color=own?SELF:ALLY;
  c.save();
  if(p.dead){
    // Keep the cross visible when the rescuer stands exactly over the casualty.
    disk(c,0,0,near?7:4.5,near?null:DANGER,INK,2.5);
    if(near){disk(c,0,0,7,null,DANGER,1.5);c.translate(0,-7);disk(c,0,0,3.5,DANGER);}
    c.fillStyle='#fff';c.fillRect(-2.6,-.9,5.2,1.8);c.fillRect(-.9,-2.6,1.8,5.2);
  }else{
    if(!own){
      const r=near?6.8:3.5;
      disk(c,0,0,r,near?null:ALLY,INK,near?3.3:1.7);
      if(near)disk(c,0,0,r,null,ALLY,1.6);
    }
    if(p.facingX||p.facingY){
      c.rotate(Math.atan2(p.facingY,p.facingX));
      c.beginPath();
      if(own){
        c.moveTo(6,0);c.lineTo(-4.2,4.25);c.lineTo(-2.3,0);c.lineTo(-4.2,-4.25);
      }else{
        const tip=near?9:7;c.moveTo(tip,0);c.lineTo(tip-3.8,2.6);c.lineTo(tip-3.8,-2.6);
      }
      c.closePath();c.strokeStyle=INK;c.lineWidth=2;c.stroke();c.fillStyle=color;c.fill();
    }else if(own)disk(c,0,0,4,SELF);
  }
  c.restore();
}

export function drawRouteMap(c,state,catalog,playerId,terrain,campIcon,view){
  const canvas=c.canvas;
  if(canvas.width!==2*W||canvas.height!==2*H){
    canvas.width=2*W;canvas.height=2*H;
    canvas.setAttribute('role','img');
    canvas.setAttribute('aria-label','小地图，上北下南。浅金箭头是自己，青色为队友，十字为救援，菱形为探索点，红弧为近身首领，准星为集合点。');
  }
  const {world,arena,players,enemies}=state;
  const {x,y,scale,left,top}=projection(world);
  const w=world.width*scale,h=world.height*scale;
  const own=players.find(p=>p.id===playerId);
  const local=own&&!own.inCamp?regionAt(own.x,own.y).id:null;
  c.save();c.setTransform(2,0,0,2,0,0);c.lineJoin='round';c.lineCap='round';
  c.fillStyle='#14232a';c.fillRect(0,0,W,H);
  if(terrain)c.drawImage(terrain,left,top,w,h);
  c.fillStyle='#11222b73';c.fillRect(left,top,w,h);
  c.strokeStyle='#d5c8a0a6';c.lineWidth=.8;c.strokeRect(left,top,w,h);
  if(arena?.progress>0){
    const a=x(arena.left),b=y(arena.top),aw=(arena.right-arena.left)*scale,ah=(arena.bottom-arena.top)*scale;
    c.beginPath();c.rect(left,top,w,h);c.rect(a,b,aw,ah);
    c.fillStyle='#101822aa';c.fill('evenodd');
    c.strokeStyle='#ecc5ff';c.lineWidth=1.1;c.strokeRect(a,b,aw,ah);
  }
  c.save();c.beginPath();c.rect(left,top,w,h);c.clip();
  c.strokeStyle='#f9ffef80';c.lineWidth=.8;
  c.strokeRect(x(view.x-view.width/2),y(view.y-view.height/2),view.width*scale,view.height*scale);
  // One fill keeps a crowd from darkening the camp or covering a target.
  c.beginPath();
  for(const e of enemies){
    if(e.hp<=0||e.dormant||e.fieldBoss||e.kind==='boss'||e.kind==='mini')continue;
    c.rect(x(e.x)-1,y(e.y)-1,2,2);
  }
  c.fillStyle='#ff9a7bbc';c.fill();c.restore();

  // The 2.1.0 catalog has seasonal waystones but no explicit gates.
  const regions=catalog.regions??REGIONS;
  c.font='bold 10px "Microsoft YaHei",sans-serif';c.textAlign='center';c.textBaseline='middle';
  for(const gate of catalog.entrances??regions){
    const id=gate.season??gate.id,region=regions.find(r=>r.id===id);
    const gx=x(gate.x),gy=y(gate.y),active=local===id;
    const blocked=arena&&(gate.x<arena.left||gate.x>arena.right||gate.y<arena.top||gate.y>arena.bottom);
    c.save();c.translate(gx,gy);
    c.globalAlpha=blocked ? .55 : 1;
    c.beginPath();c.arc(0,0,4,Math.PI,TAU);c.lineTo(4,3.5);c.lineTo(-4,3.5);c.closePath();
    c.fillStyle=INK;c.fill();c.strokeStyle=active?SELF:'#e1dac1';c.lineWidth=active?1.8:1;c.stroke();
    const dx=gx<W/2?11:-11;
    c.strokeStyle=INK;c.lineWidth=2.5;c.fillStyle=active?SELF:'#fffae4';
    const label=region?.name??gate.name;
    if(label){c.strokeText(label,dx,0);c.fillText(label,dx,0);}
    c.restore();
  }
  for(const site of catalog.explorationSites??[]){
    const status=state.monuments?.find(m=>m.id===site.id);
    diamond(c,x(site.x),y(site.y),3.6,status?.active?DANGER:status?.cooldown?'#86968f':'#ffda73');
  }
  const camp=state.camp??catalog.camp??CAMP,cx=x(camp.x),cy=y(camp.y);
  disk(c,cx,cy,8.2,INK,own?.inCamp?SELF:'#a2ddbc',1.3);
  if(campIcon)c.drawImage(campIcon.image,...campIcon.crop,cx-7,cy-7,14,14);
  else{c.fillStyle=SELF;c.fillText('营',cx,cy);}
  if(players.some(p=>Math.hypot(p.x-camp.x,p.y-camp.y)*scale<9)){
    c.lineWidth=2.8;c.strokeStyle=INK;c.strokeText('营',cx,cy-14);
    c.fillStyle='#c9ffe3';c.fillText('营',cx,cy-14);
  }
  for(const e of enemies){
    if(e.hp<=0||e.dormant)continue;
    const boss=e.fieldBoss||e.kind==='boss'||e.kind==='mini',locked=e.id===own?.targetId;
    if(!boss&&!locked)continue;
    const ex=x(e.x),ey=y(e.y);
    if(e.fieldBoss)diamond(c,ex,ey,4.5,'#ff9960');
    else disk(c,ex,ey,boss?4:2.6,DANGER);
    disk(c,ex,ey,locked?6.5:5.3,null,locked?'#fff9cd':'#ffc58b',1.3);
    if(players.some(p=>Math.hypot(e.x-p.x,e.y-p.y)*scale<12))targetBrackets(c,ex,ey,locked);
  }
  for(const s of state.effects??[]){
    if(s.kind!=='signal'||s.ttl<=0)continue;
    const sx=x(s.x),sy=y(s.y);
    disk(c,sx,sy,5,null,INK,3);disk(c,sx,sy,5,null,'#e1ff90',1.5);
    c.fillStyle='#e1ff90';c.fillRect(sx-1,sy-8,2,5);c.fillRect(sx-1,sy+3,2,5);
    c.fillRect(sx-8,sy-1,5,2);c.fillRect(sx+3,sy-1,5,2);
  }
  for(const p of players){
    if(p===own)continue;
    const near=own&&Math.hypot(own.x-p.x,own.y-p.y)*scale<9;
    c.save();c.translate(x(p.x),y(p.y));playerMark(c,p,false,near);c.restore();
  }
  if(own){c.translate(x(own.x),y(own.y));playerMark(c,own,true,false);}
  c.restore();
}
