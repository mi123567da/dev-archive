// Deterministic camera replay; dimensions, camp and waystones come from world.js.
export function route({WORLD,CAMP,REGIONS},width,height,zoom) {
  const scale = Math.max(.72, Math.min(1.2,width/1300)) * zoom;
  const hw=width/(2*scale), hh=height/(2*scale);
  const clamp=(p,d,limit)=>2*d>=limit?limit/2:Math.min(limit-d,Math.max(d,p));
  const anchor=p=>[clamp(p.x,hw,WORLD.width),clamp(p.y,hh,WORLD.height)];
  const camp=anchor(CAMP), summer=anchor(REGIONS.find(r=>r.id==='summer')), winter=anchor(REGIONS.find(r=>r.id==='winter'));
  const frames=[];
  function move(name,a,b,n) {
    for (let i=1;i<=n;i++){
      const x=a[0]+(b[0]-a[0])*i/n,y=a[1]+(b[1]-a[1])*i/n;
      frames.push({name,x,y,zoom,scale,left:x-hw,right:x+hw,top:y-hh,bottom:y+hh});
    }
  }
  move('camp',camp,camp,14);
  move('toSummer',camp,summer,32);
  move('summer',summer,summer,14);
  move('pan',summer,winter,48);
  move('winter',winter,winter,14);
  move('return',winter,camp,32);
  move('settle',camp,camp,14);
  return frames;
}

// Independent coverage metric. Only nonempty intersections count.
export function inspect(world,v,keys,s=512){
  const x0=Math.max(0,Math.floor(v.left/s)),x1=Math.ceil(Math.min(world.width,v.right)/s)-1;
  const y0=Math.max(0,Math.floor(v.top/s)),y1=Math.ceil(Math.min(world.height,v.bottom)/s)-1;
  const cx=Math.floor(v.x/s),cy=Math.floor(v.y/s);
  const center=[],edge=[],all=[];
  for(let y=y0;y<=y1;y++) for(let x=x0;x<=x1;x++){
    const key=x+','+y;
    all.push(key);
    if(Math.abs(x-cx)<=1&&Math.abs(y-cy)<=1)center.push(key);
    if(x===x0||x===x1||y===y0||y===y1)edge.push(key);
  }
  const miss=arr=>arr.filter(k=>!keys.has(k));
  return {visible:all.length,center:center.length,edge:edge.length,centerMiss:miss(center),edgeMiss:miss(edge),missing:miss(all),focusMiss:!keys.has(cx+','+cy)};
}
