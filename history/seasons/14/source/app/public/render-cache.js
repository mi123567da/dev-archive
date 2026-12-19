// Bounded Canvas tile cache. Tile allocation is lazy; previous tiles can be reused when panning.
export class TerrainTiles {
  constructor({width,height,size=512,limit=24,createSurface,paint,policy='legacy'}) {
    Object.assign(this,{width,height,size,limit,createSurface,paint,policy});this.tiles=new Map();this.builds=0;
  }
  draw(ctx,view,budget=2) {
    const s=this.size,keys=new Set(),visible=[],center=this.policy==='center';
    // Half-open viewport in center mode. Avoid caching a zero-pixel edge.
    if(center && (view.left>=view.right || view.top>=view.bottom))return;
    const lastX=center?Math.ceil(view.right/s)-1:Math.floor(view.right/s);
    const lastY=center?Math.ceil(view.bottom/s)-1:Math.floor(view.bottom/s);
    for(let y=Math.max(0,Math.floor(view.top/s));y<=Math.min(Math.ceil(this.height/s)-1,lastY);y++)
      for(let x=Math.max(0,Math.floor(view.left/s));x<=Math.min(Math.ceil(this.width/s)-1,lastX);x++) {const key=`${x},${y}`;keys.add(key);visible.push({key,x:x*s,y:y*s});}
    const cx=(view.left+view.right)/2,cy=(view.top+view.bottom)/2;
    let wanted=keys,tail=visible.length;
    if(center && visible.length>this.limit){
      // Protect the focal cell and 3x3 neighborhood. Beyond them, keep
      // visible hits ahead of new work to avoid churn during a long pan.
      // Measure clipped world-edge cells using their actual dimensions.
      const gx=Math.floor(cx/s),gy=Math.floor(cy/s);
      for(const v of visible){
        v.band=Math.min(2,Math.max(Math.abs(v.x/s-gx),Math.abs(v.y/s-gy)));
        const dx=v.x+Math.min(s,this.width-v.x)/2-cx;
        const dy=v.y+Math.min(s,this.height-v.y)/2-cy;
        v.distance=dx*dx+dy*dy;
        v.retained=v.band===2&&this.tiles.has(v.key);
      }
      visible.sort((a,b)=>a.band-b.band||Number(b.retained)-Number(a.retained)||a.distance-b.distance||
        Number(this.tiles.has(b.key))-Number(this.tiles.has(a.key)));
      wanted=new Set(visible.slice(0,this.limit).map(v=>v.key));
    }else visible.sort((a,b)=>(a.x+s/2-cx)**2+(a.y+s/2-cy)**2-((b.x+s/2-cx)**2+(b.y+s/2-cy)**2));
    for(const v of visible) {
      let tile=this.tiles.get(v.key);
      if(!tile&&budget>0&&wanted.has(v.key)) {
        // A viewport larger than the cache is safe: unbuilt tiles retain the base terrain.
        while(this.tiles.size>=this.limit) {
          // Evict offscreen LRU first, then the least important visible
          // tile outside the protected set. Keep all remaining hits drawable.
          let victim;
          for(const key of this.tiles.keys())if(!keys.has(key)){victim=key;break;}
          while(!victim && wanted!==keys && tail>this.limit){
            const key=visible[--tail].key;
            if(this.tiles.has(key))victim=key;
          }
          if(!victim)break;
          this.release(victim);
        }
        if(this.tiles.size>=this.limit)continue;
        const width=Math.min(s,this.width-v.x),height=Math.min(s,this.height-v.y),surface=this.createSurface(width,height);
        this.paint(surface,{x:v.x,y:v.y,width,height});tile={surface,...v};this.tiles.set(v.key,tile);this.builds++;budget--;
      }
      if(tile){this.tiles.delete(v.key);this.tiles.set(v.key,tile);ctx.drawImage(tile.surface,tile.x,tile.y);}
    }
  }
  release(key){const tile=this.tiles.get(key);if(tile){tile.surface.width=0;tile.surface.height=0;this.tiles.delete(key);}}
  clear(){for(const key of this.tiles.keys())this.release(key);this.builds=0;}
  stats(){return {tiles:this.tiles.size,builds:this.builds,bytes:[...this.tiles.values()].reduce((sum,t)=>sum+t.surface.width*t.surface.height*4,0)};}
}

// Hysteresis and cooldown prevent periodic full/low quality oscillation.
export class AdaptiveQuality {
  constructor(){this.reset();}
  reset(){this.low=0;this.high=0;this.lastChange=-Infinity;this.upgrades=0;}
  update(fps,lowQuality,now){
    if(!Number.isFinite(fps)||fps<=0)return lowQuality;
    this.low=fps<45?this.low+1:0;this.high=fps>58?this.high+1:0;
    if(now-this.lastChange<20000)return lowQuality;
    if(!lowQuality&&this.low>=3){this.low=this.high=0;this.lastChange=now;return true;}
    // One automatic recovery per session; explicit quality selection resets this allowance.
    if(lowQuality&&this.high>=20&&this.upgrades<1){this.upgrades++;this.low=this.high=0;this.lastChange=now;return false;}
    return lowQuality;
  }
}

export class FrameStats {
  constructor(size=300){this.values=new Float32Array(size);this.count=0;this.index=0;this.work=0;}
  add(interval,work){if(interval>0&&interval<1000){this.values[this.index++%this.values.length]=interval;this.count=Math.min(this.count+1,this.values.length);}this.work=work;}
  snapshot(){const values=Array.from(this.values.subarray(0,this.count)).sort((a,b)=>a-b);return {frames:this.count,averageFps:values.length?1000*values.length/values.reduce((a,b)=>a+b,0):0,p99FrameMs:values[Math.floor(values.length*.99)]||0,lastRenderMs:this.work};}
}
