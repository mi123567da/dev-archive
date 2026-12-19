// Playwright appends this to an in-memory response only. No game files load this probe.
let s07Lock=false, s07Camera=null, s07Ground=0;
globalThis.s07Ready=()=>Boolean(state&&state.world&&me()&&artReady&&campArt()&&
  groundTexture===assets['terrain-world-base']&&groundTexture&&
  ['rock','tree-spring','tree-summer','tree-autumn','tree-winter'].every(k=>assets['terrain-'+k]?.naturalWidth));
globalThis.s07Paused=()=>!!state?.paused;
globalThis.s07Run=async ({zoom,shot=false,smoke=false})=>{
  if(!s07Ready()||s07Lock)throw Error('assets or frame gate');
  const nextFrame=()=>new Promise(resolve=>requestAnimationFrame(resolve));
  s07Lock=true;
  await nextFrame(); // drain previously scheduled game frame
  const frozen=structuredClone(state);
  const path=route({WORLD,CAMP,REGIONS},viewport.w,viewport.h,zoom);
  const frames=[];
  const info={world:WORLD,viewport,zoom,quality:qualityMode,postfx:!!postfx,assets:7,
    roles:frozen.players.length,policy:terrainTiles?.policy??'original'};
  terrainTiles?.clear();terrainTiles=null;terrainCache=null;
  let previous=await nextFrame(),image=null;
  for(const [i,v] of path.entries()){
    const now=await nextFrame(), live=state;
    s07Camera=v;userZoom=targetZoom=v.zoom;
    state=frozen;
    const last=new Map(terrainTiles?.tiles),before=terrainTiles?.builds??0;
    s07Ground=NaN;
    const start=performance.now();
    try{frame(now,true);}finally{state=live;}
    const work=performance.now()-start;
    if(!Number.isFinite(s07Ground)||!terrainTiles||Math.abs(camera.x-v.x)>1e-7||
        Math.abs(camera.y-v.y)>1e-7||Math.abs(effectiveScale()-v.scale)>1e-7)throw Error('camera replay mismatch');
    const stats=terrainTiles.stats(), current=terrainTiles.tiles;
    const m=inspect(WORLD,v,current),reused=[],added=[];
    for(const [key,tile] of current){
      const [x,y]=key.split(',').map(Number);
      if(last.has(key)&&last.get(key).surface!==tile.surface)throw Error('rebuilt resident');
      if(!last.has(key))added.push(key);
      else if(x*512<v.right&&(x+1)*512>v.left&&y*512<v.bottom&&(y+1)*512>v.top)reused.push(key);
    }
    const evicted=Array.from(last.keys()).filter(k=>!current.has(k));
    if(evicted.some(k=>last.get(k).surface.width||last.get(k).surface.height))throw Error('eviction leak');
    if(stats.builds-before!==added.length||added.length>2||stats.tiles>24||stats.bytes>25165824)throw Error('capacity');
    const r=n=>+n.toFixed(4);
    frames.push({i,segment:v.name,x:r(v.x),y:r(v.y),terrainMs:r(s07Ground),workMs:r(work),intervalMs:r(now-previous),
      ...m,tiles:stats.tiles,bytes:stats.bytes,added,evicted,reused:reused.length,keys:[...current.keys()]});
    previous=now;
    if(shot&&i===115){
      image=canvas.toDataURL('image/jpeg',0.94).split(',')[1];break;
    }
    if(smoke&&i===16)break;
  }
  const beforeClear=terrainTiles.stats(),surfaces=[...terrainTiles.tiles.values()].map(t=>t.surface);
  terrainTiles.clear();
  const afterClear=terrainTiles.stats();
  if(afterClear.tiles||afterClear.bytes||surfaces.some(s=>s.width||s.height))throw Error('clear leak');
  return {info,frames,beforeClear,afterClear,image};
};
