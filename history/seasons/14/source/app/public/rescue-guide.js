// Screen-space rescue markers use CSS pixels. Keep the direction independent
// of camera clamping and of any label displacement caused by HUD panels.
function place(w,h,tx,ty,ox,oy,angle,hud,occupied){
  const cx=w/2,cy=h/2,dx=tx-cx,dy=ty-cy;
  for(const [width,height] of [[116,40],[76,32],[44,28]]){
    const hw=width/2,hh=height/2,x0=hw+9,y0=hh+9,x1=w-x0,y1=h-y0;
    if(x1<x0||y1<y0)continue;
    const k=Math.min(1,(cx-x0)/Math.max(.001,Math.abs(dx)),(cy-y0)/Math.max(.001,Math.abs(dy)));
    const x=cx+k*dx,y=cy+k*dy;
    let best=null,score=Infinity;
    // Nearest point outside each occupied rectangle lies on its boundary.
    // Examine intersections too, so narrow corridors between panels survive.
    const xs=[x,x0,x1],ys=[y,y0,y1];
    for(const r of hud){
      xs.push(r.left-9-hw,r.right+9+hw);ys.push(r.top-9-hh,r.bottom+9+hh);
    }
    for(const px of xs)for(const py of ys){
      if(px<x0||px>x1||py<y0||py>y1)continue;
      const d=(px-x)**2+(py-y)**2;
      if(d>=score||Math.abs(ox-px)<hw+28&&Math.abs(oy-py)<hh+48)continue;
      const left=px-hw,top=py-hh,right=px+hw,bottom=py+hh;
      if(occupied(left,top,right,bottom))continue;
      best={left,top,right,bottom,px,py,width,height,angle,rescue:true};score=d;
      if(d===0)return best;
    }
    if(best)return best;
  }
  return null;
}
function cross(ctx,x,y){
  ctx.beginPath();ctx.arc(x,y,8,0,Math.PI*2);ctx.fillStyle='#c44239';ctx.fill();
  ctx.strokeStyle='#ffe4be';ctx.lineWidth=1.4;ctx.stroke();
  ctx.fillStyle='#fff7e5';ctx.fillRect(x-5,y-1.45,10,2.9);ctx.fillRect(x-1.45,y-5,2.9,10);
}
function paint(ctx,rect,meters,fraction){
  const {px,py,width,height,angle}=rect,wide=width>100,mid=width>52,half=width/2;
  ctx.save();ctx.translate(px,py);
  ctx.fillStyle='#201c1bf5';ctx.strokeStyle='#ffc8a0';ctx.lineWidth=1.4;
  ctx.beginPath();ctx.roundRect(-half+1,-height/2+1,width-2,height-2,9);ctx.fill();ctx.stroke();
  cross(ctx,-half+(mid?14:11),-1);
  ctx.save();ctx.translate(half-(mid?15:12),-1);ctx.rotate(angle);
  ctx.fillStyle='#fff1c5';ctx.beginPath();ctx.moveTo(8,0);ctx.lineTo(-6,-6);ctx.lineTo(-3,0);ctx.lineTo(-6,6);ctx.closePath();ctx.fill();
  ctx.restore();
  if(mid){
    ctx.textAlign='center';ctx.textBaseline='middle';
    ctx.font='bold 12px "Microsoft YaHei",sans-serif';ctx.fillStyle='#fff6e5';
    ctx.fillText(wide?'救援 · '+meters+' m':'救援',0,-2,width-52);
  }
  const len=width-18,by=height/2-7;
  ctx.fillStyle='#67534b';ctx.fillRect(-len/2,by,len,3);
  if(fraction>0){ctx.fillStyle='#a7f4cf';ctx.fillRect(-len/2,by,len*fraction,3);}
  ctx.restore();
}

// Plan in CSS pixels before placing hero names. The same rectangle is painted
// later, after projectiles, so the rescue cue keeps its original z-order.
export function planRescue(own,ally,view,camera,scale,hud,occupied){
  const x=(ally.x-camera.x)*scale+view.w/2,y=(ally.y-camera.y)*scale+view.h/2;
  const dx=ally.x-own.x,dy=ally.y-own.y;
  if(x>=42&&x<=view.w-42&&y>=66&&y<=view.h-38&&!occupied(x-42,y-64,x+42,y+34)){
    return {x,y};
  }
  return place(view.w,view.h,x,y,x-dx*scale,y-dy*scale,Math.atan2(dy,dx),hud,occupied);
}

export function rescueGuide(ctx,own,ally,view,camera,scale,hud,occupied,slots,
  rect=planRescue(own,ally,view,camera,scale,hud,occupied)){
  if(!rect)return;
  if(!rect.rescue){
    const {x,y}=rect;
    // Players and projectiles are rendered above the corpse. Put the cross
    // back on top, beside the actual hit target. Leave input and aim untouched.
    ctx.save();cross(ctx,x+29,y-17);ctx.restore();
    return;
  }
  const fraction=Math.max(0,Math.min(1,(ally.reviveProgress||0)/(ally.reviveRequired||200)));
  slots.push(rect);
  paint(ctx,rect,Math.round(Math.hypot(ally.x-own.x,ally.y-own.y)/10),fraction);
}

export function compactFriend(ctx,sx,sy,label,view,hud,occupied,slots){
  const ox=view.w/2,oy=view.h/2,angle=Math.atan2(sy-oy,sx-ox);
  const rect=place(view.w,view.h,sx,sy,ox,oy,angle,hud,
    (l,t,r,b)=>occupied(l,t,r,b)||slots.some(a=>l<a.right+9&&r>a.left-9&&t<a.bottom+9&&b>a.top-9));
  if(!rect)return;
  rect.rescue=false;slots.push(rect);
  const {width:w,height:h,px,py}=rect;
  ctx.save();ctx.translate(px,py);ctx.fillStyle='#152827f2';ctx.strokeStyle='#97e9dc';
  ctx.beginPath();ctx.roundRect(-w/2+1,-h/2+1,w-2,h-2,9);ctx.fill();ctx.stroke();
  ctx.fillStyle='#fff8d7';ctx.textAlign='center';ctx.textBaseline='middle';
  ctx.font='bold 12px "Microsoft YaHei",sans-serif';
  if(w>52)ctx.fillText(label,-10,0,w-32);
  ctx.translate(w>52?w/2-13:0,0);ctx.rotate(angle);
  ctx.fillStyle='#97e9dc';ctx.beginPath();ctx.moveTo(8,0);ctx.lineTo(-6,-6);ctx.lineTo(-3,0);ctx.lineTo(-6,6);ctx.closePath();ctx.fill();ctx.restore();
}
