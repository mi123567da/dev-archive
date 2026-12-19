import {projectMovement} from './collision.js';
import {WORLD,constrainPlayer} from './world.js';
const clamp=(n,a,b)=>Math.max(a,Math.min(b,n));
const direction=input=>{const x=Number.isFinite(input?.x)?input.x:0,y=Number.isFinite(input?.y)?input.y:0,length=Math.max(1,Math.hypot(x,y));return {x:x/length,y:y/length};};

// Prediction changes drawing only. Damage, movement speed and all progression stay on the server.
export class MotionWorld {
  constructor(){this.rtt=100;this.clear();}
  clear(){this.arena=undefined;this.bodies=[];this.tracks=new Map();this.inputs=[];this.localId=null;this.interval=1000/30;this.jitter=0;this.lastArrival=null;this.lastServerTime=null;this.snapshotId=-1;this.correctionPx=0;}
  setBodies(bodies){this.bodies=bodies;}
  setLatency(ms){if(Number.isFinite(ms)&&ms>=0)this.rtt=clamp(ms,0,3000);}
  networkStats(){return {rtt:Math.round(this.rtt),jitter:Math.round(this.jitter),interpolationMs:Math.round(this.delay()),predictionMs:this.predictionLimit(),bufferedInputs:this.inputs.length,correctionPx:Math.round(this.correctionPx)};}
  delay(){return clamp(this.interval+this.jitter*1.5,30,150);}
  predictionLimit(){return clamp(this.rtt*1.3+80,180,500);}
  recordInput(command,now){
    if(!Number.isSafeInteger(command?.seq)||command.seq<0||!Number.isFinite(now))return;
    if(this.inputs.length&&command.seq<=this.inputs[this.inputs.length-1].seq)return;
    this.inputs.push({...direction(command),seq:command.seq,at:now});
    while(this.inputs.length>160||this.inputs.length>1&&now-this.inputs[0].at>4000)this.inputs.shift();
  }
  replay(e,now){
    const ack=this.inputs.find(command=>command.seq===e.inputAck);
    if(!ack||!Number.isFinite(e.inputAgeMs))return {x:0,y:0};
    // Age is simulated time, never a client-supplied dt. Replay only the part the
    // authoritative snapshot has not simulated, including changes after ack.
    const from=clamp(ack.at+Math.max(0,e.inputAgeMs),now-this.predictionLimit(),now);
    let cursor=from,active=ack,x=0,y=0;
    for(const command of this.inputs){
      if(command.seq<ack.seq)continue;
      if(command.at<=from){active=command;continue;}
      if(command.at>now)break;
      const duration=(command.at-cursor)/1000;x+=active.x*duration;y+=active.y*duration;cursor=command.at;active=command;
    }
    const tail=(now-cursor)/1000,speed=e.movementSpeed||230;
    return {x:(x+active.x*tail)*speed,y:(y+active.y*tail)*speed};
  }
  makeTrack(e,now,time){return {x:e.x,y:e.y,toX:e.x,toY:e.y,at:now,time,samples:[{x:e.x,y:e.y,time}],phase:0,blend:0,stamp:-1,correctionX:0,correctionY:0};}
  ingest(entities,now,{localId=this.localId,paused=false,net,arena}={}){
    if(net&&Number.isSafeInteger(net.snapshotId)&&net.snapshotId<=this.snapshotId)return false;
    if(net&&Number.isSafeInteger(net.snapshotId))this.snapshotId=net.snapshotId;
    this.localId=localId;this.arena=arena;
    const time=Number.isFinite(net?.serverTime)?net.serverTime:now;
    if(this.lastArrival!==null){
      const gap=now-this.lastArrival,serverGap=time-this.lastServerTime;
      if(serverGap>0&&serverGap<300){this.interval+=((net?.snapshotHz?1000/net.snapshotHz:serverGap)-this.interval)*.25;this.jitter+=(Math.abs(gap-serverGap)-this.jitter)*.15;}
    }
    this.lastArrival=now;this.lastServerTime=time;
    if(paused)this.inputs=[];
    const live=new Set();
    for(const e of entities){
      live.add(e.id);let t=this.tracks.get(e.id),fresh=!t;
      if(!t){t=this.makeTrack(e,now,time);this.tracks.set(e.id,t);}
      const jump=Math.hypot(e.x-t.toX,e.y-t.toY)>180;
      t.toX=e.x;t.toY=e.y;t.at=now;t.time=time;
      if(!fresh)t.samples.push({x:e.x,y:e.y,time});
      while(t.samples.length>12)t.samples.shift();
      if(jump||paused||e.dead){t.samples=[{x:e.x,y:e.y,time}];t.x=e.x;t.y=e.y;t.correctionX=0;t.correctionY=0;}
      if(e.id===localId&&!paused&&!e.dead){
        const replay=e.dashTime>0||e.action==='shade'?{x:0,y:0}:this.replay(e,now);
        const goalX=clamp(e.x+replay.x,22,WORLD.width-22),goalY=clamp(e.y+replay.y,22,WORLD.height-22);
        if(jump||Math.hypot(goalX-t.x,goalY-t.y)>180){t.x=goalX;t.y=goalY;t.correctionX=0;t.correctionY=0;}
        else {t.correctionX=goalX-t.x;t.correctionY=goalY-t.y;}
        this.correctionPx=Math.hypot(t.correctionX,t.correctionY);
      }
      t.stamp=-1;
    }
    for(const id of this.tracks.keys())if(!live.has(id))this.tracks.delete(id);
    return true;
  }
  remotePosition(t,e,now){
    const target=t.time+(now-t.at)-this.delay(),samples=t.samples;
    if(target<=samples[0].time)return samples[0];
    for(let i=1;i<samples.length;i++){
      const a=samples[i-1],b=samples[i];if(target>b.time)continue;
      const alpha=clamp((target-a.time)/Math.max(1,b.time-a.time),0,1);
      return {x:a.x+(b.x-a.x)*alpha,y:a.y+(b.y-a.y)*alpha};
    }
    const last=samples[samples.length-1],before=samples[samples.length-2];
    if(!before||e.moving===false)return last;
    const age=clamp(target-last.time,0,80)/1000,span=Math.max(16,last.time-before.time)/1000;
    let vx=(last.x-before.x)/span,vy=(last.y-before.y)/span;
    const speed=Math.hypot(vx,vy),limit=e.dashTime>0?950:e.movementSpeed||450;
    if(speed>limit){vx*=limit/speed;vy*=limit/speed;}
    return {x:last.x+vx*age,y:last.y+vy*age};
  }
  sample(e,now,dt,{local=false,input={x:0,y:0},paused=false}={}){
    if(!this.tracks.has(e.id))this.tracks.set(e.id,this.makeTrack(e,now,now));
    const t=this.tracks.get(e.id);if(t.stamp===now)return t;t.stamp=now;
    dt=clamp(Number.isFinite(dt)?dt:0,0,.05);
    const oldX=t.x,oldY=t.y,control=direction(input),fresh=now-t.at<=this.predictionLimit()+100;
    if(paused||e.dead){t.x=e.x;t.y=e.y;t.correctionX=0;t.correctionY=0;}
    else if(local){
      if(fresh&&!(e.dashTime>0)&&e.action!=='shade'){const speed=e.movementSpeed||230;t.x+=control.x*speed*dt;t.y+=control.y*speed*dt;}
      const amount=1-Math.exp(-dt*(e.dashTime>0||e.action==='shade'?25:12));
      t.x+=t.correctionX*amount;t.y+=t.correctionY*amount;t.correctionX*=1-amount;t.correctionY*=1-amount;
    }else {const position=this.remotePosition(t,e,now);t.x=position.x;t.y=position.y;}
    if(local){if(!paused&&!e.dead)projectMovement(t,e,this.bodies);t.x=clamp(t.x,22,WORLD.width-22);t.y=clamp(t.y,22,WORLD.height-22);constrainPlayer(t,this.arena);}
    const distance=Math.min(15,Math.hypot(t.x-oldX,t.y-oldY));
    const moving=!paused&&!e.dead&&(local?fresh&&Math.hypot(control.x,control.y)>.05:distance>.1);
    t.blend+=((moving?1:0)-t.blend)*(1-Math.exp(-dt*18));
    if(moving)t.phase+=distance/85*Math.PI*2;
    return t;
  }
}
