import * as T from 'three';
import {mergeGeometries} from 'three/addons/utils/BufferGeometryUtils.js';
import {GLTFLoader} from 'three/addons/loaders/GLTFLoader.js';
import {GLTFExporter} from 'three/addons/exporters/GLTFExporter.js';
import {STATUE} from './model.js';
import {terrain, spots, ROUTE} from './route.js';
const {sin,cos,PI,pow,abs,max,min,floor,ceil,sqrt}=Math,TAU=PI*2;
let seed=601215;const rand=()=>{seed=(Math.imul(seed,1664525)+1013904223)>>>0;return seed/4294967296},range=(a,b)=>a+(b-a)*rand(),pick=a=>a[floor(rand()*a.length)];
const clamp=(v,a=0,b=1)=>max(a,min(b,v)),V=T.Vector3,C=T.Color,col=n=>new C(n),mix=(a,b,t)=>col(a).lerp(col(b),t);
export const scene=new T.Scene(),world=new T.Group(),camera=new T.PerspectiveCamera(56,1,.085,940);
world.name='云钟山境 · 静态场景';scene.add(world);
export const canvas=document.querySelector('canvas#view');
export const renderer=new T.WebGLRenderer({canvas,antialias:true,alpha:false,powerPreference:'high-performance',preserveDrawingBuffer:false});
renderer.outputColorSpace=T.SRGBColorSpace;renderer.shadowMap.enabled=true;renderer.shadowMap.type=T.PCFSoftShadowMap;renderer.shadowMap.autoUpdate=false;
renderer.setClearColor(0xffe5ba);camera.rotation.order='YXZ';
export function resize(ratio){camera.aspect=innerWidth/innerHeight;camera.updateProjectionMatrix();renderer.setPixelRatio(min(devicePixelRatio||1,ratio));renderer.setSize(innerWidth,innerHeight,false)}
resize(1.22);
const skyGeo=new T.SphereGeometry(760,32,18);
const skyMat=new T.ShaderMaterial({side:T.BackSide,depthWrite:false,uniforms:{time:{value:0},progress:{value:0},night:{value:0}},
vertexShader:'varying vec3 dir; void main(){dir=position;gl_Position=projectionMatrix*modelViewMatrix*vec4(position,1.);}',
fragmentShader: `
varying vec3 dir;uniform float time,progress,night;
float hash(vec2 p){return fract(sin(dot(p,vec2(127.1,311.7)))*43758.5);}
float noise(vec2 p){vec2 i=floor(p),f=fract(p); f=f*f*(3.-2.*f);
return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),mix(hash(i+vec2(0,1)),hash(i+1.),f.x),f.y);}
void main(){
 vec3 d=normalize(dir);float h=max(d.y,0.);
 vec3 sun=normalize(vec3(-.47,.372,-1.)), glow=vec3(1.,.56,.23);
 float a=max(0.,dot(sun,d));
 vec3 horizon=vec3(1.0,.705,.40),top=vec3(.035,.167,.234);
 vec3 color=mix(horizon,vec3(.31,.584,.604),smoothstep(.015,.37,h));
 color=mix(color,top,smoothstep(.24,.77,h));
 vec2 p=d.xz/(h+.16)*vec2(2.0,4.2);p.x+=time*.007;
 float n=noise(p)*.50+noise(p*2.7)*.25+noise(p*5.2)*.16+noise(p*10.8)*.09;
 color=mix(color,vec3(1.,.864,.658),smoothstep(.46,.77,n)*.57*smoothstep(.04,.31,h));
 color+=glow*(pow(a,8.)*.48+pow(a,75.)*.66+pow(a,580.)*.9);
 float dist=length(d-sun);color=mix(color,vec3(3.,2.6,1.6),1.-smoothstep(.047,.048,dist));
 color+=vec3(.05,.033,.005)*progress;
 vec3 late=mix(vec3(.13,.15,.245),vec3(.004,.012,.052),smoothstep(.02,.6,h));
 late+=smoothstep(.56,.83,n)*vec3(.054,.078,.106);
 vec2 s=d.xz/(h+.62)*183.;
 float light=hash(floor(s));
 late+=step(.994,light)*(1.-smoothstep(.02,.205,length(fract(s)-.5)))*smoothstep(.09,.43,h)*(.48+.21*sin(time*2.+light*1000.));
 late+=pow(a,75.)*vec3(.07,.153,.27)+(1.-smoothstep(.042,.043,dist))*vec3(1.,1.,.79);
 gl_FragColor=vec4(mix(color,late,night),1.);
 #include <colorspace_fragment>
}`});
const sky=new T.Mesh(skyGeo,skyMat);sky.renderOrder=-100;sky.frustumCulled=false;scene.add(sky);
scene.fog=new T.FogExp2(0xf4d6a8,.00427);
const sun=new T.DirectionalLight(0xffe1ac,2.19);sun.position.set(-60,111,39);sun.target.position.set(0,6,0);
sun.castShadow=true;sun.shadow.mapSize.set(2048,2048);Object.assign(sun.shadow.camera,{left:-72,right:72,bottom:-78,top:78,near:.5,far:300});sun.shadow.normalBias=.044;sun.shadow.bias=-.00025;sun.shadow.camera.updateProjectionMatrix();
const hemi=new T.HemisphereLight(0xfff3dd,0x7c9892,1.42);scene.add(sun,sun.target,hemi);
const glowLight=new T.DirectionalLight(0xffb574,1.07);glowLight.position.set(-68,36,-70);scene.add(glowLight);
let pts=[],clr=[],norms=[];
const std=new T.MeshStandardMaterial({roughness:.91,metalness:.02,vertexColors:true,side:T.DoubleSide});
const flat=new T.MeshLambertMaterial({vertexColors:true,side:T.DoubleSide});
const unlit=new T.MeshBasicMaterial({vertexColors:true,side:T.DoubleSide});
const va=new V(),vb=new V(),nn=new V();
function tri(a,b,c,color,cb=color,cc=color){
 const ca=(typeof color==='object'?color:col(color));cb=cb===color?ca:cb.isColor?cb:col(cb);cc=cc===color?ca:cc.isColor?cc:col(cc);
 va.fromArray(b).sub(vb.fromArray(a));nn.fromArray(c).sub(vb);va.cross(nn).normalize();
 pts.push(...a,...b,...c);clr.push(ca.r,ca.g,ca.b,cb.r,cb.g,cb.b,cc.r,cc.g,cc.b);
 for(let i=0;i<3;i++)norms.push(va.x,va.y,va.z)
}
function quad(a,b,c,d,k,k1=k,k2=k,k3=k){tri(a,b,c,k,k1,k2);tri(a,c,d,k,k2,k3)}
function flush(n,p=world,m=flat,shadow=true){
 if(!pts.length)return null;
 const g=new T.BufferGeometry();for(const [name,a] of [['position',pts],['color',clr],['normal',norms]])g.setAttribute(name,new T.Float32BufferAttribute(a,3));
 g.computeBoundingSphere();const mesh=new T.Mesh(g,m);mesh.name=n;mesh.castShadow=mesh.receiveShadow=shadow;p.add(mesh);
 pts=[];clr=[];norms=[];return mesh
}
const tint=(v,k)=>col(v).multiplyScalar(k);
function box(x,y,z,w,h,d,k,ang=0){
 const ca=cos(ang),sa=sin(ang),xs=[-w/2,w/2,w/2,-w/2],zs=[-d/2,-d/2,d/2,d/2];
 const a=xs.map((u,i)=>[x+u*ca+zs[i]*sa,y-h/2,z+zs[i]*ca-u*sa]),b=a.map(q=>[q[0],q[1]+h,q[2]]);
 quad(b[3],b[2],b[1],b[0],k);quad(a[0],a[1],a[2],a[3],tint(k,.55));
 for(let i=0;i<4;i++){let j=(i+1)%4;quad(a[i],b[i],b[j],a[j],tint(k, i%2?.82:.93))}
}
function beam(a,b,r,k,r2=r,seg=7,cap=true){
 const v=new V(...b).sub(new V(...a)).normalize(),u=new V(0,1,0);
 if(abs(v.y)>.95)u.set(1,0,0);
 u.cross(v).normalize();const w=new V().crossVectors(v,u);
 const path=(p,rr)=>Array.from({length:seg},(_,i)=>{const t=i*TAU/seg;return new V(...p).addScaledVector(u,cos(t)*rr).addScaledVector(w,sin(t)*rr).toArray()});
 const l=path(a,r),h=path(b,r2);
 for(let i=0;i<seg;i++){let j=(i+1)%seg;quad(l[i],l[j],h[j],h[i],k);if(cap){tri(b,h[i],h[j],k);tri(a,l[j],l[i],k)}}
}
function pole(x,y,z,rb,h,k,rt=rb,n=8){beam([x,y,z],[x,y+h,z],rb,k,rt,n)}
const icoGeom=[new T.IcosahedronGeometry(1,0),new T.IcosahedronGeometry(1,1)];
function rock(x,y,z,w,h,d,k,detail=0,rough=.1){
 const g=icoGeom[detail].attributes.position,ca=range(-PI,PI);
 const v=i=>{let u=g.getX(i),a=g.getY(i),b=g.getZ(i),l=1+rough*sin(7*u+11*a+b*5+ca);return [x+w*(u*cos(ca)+b*sin(ca))*l,y+h*a*l,z+d*(b*cos(ca)-u*sin(ca))*l]};
 for(let i=0;i<g.count;i+=3){let u=v(i),v1=v(i+1),v2=v(i+2);tri(u,v1,v2,tint(k,range(.83,1.09)*(.93+.24*(u[1]-y)/h)))}
}
const verm=0x9c3521,red=0xbe4724,tim=0x472b26,wood=0x6f3726,paint=0x1c514b,gold=0xd49a48,light=0xffcf73,roof=0x294647,rim=0x426466,slab=0x8c8779,rockgrey=0x566668,moss=0x53694d;
const bellGroup=[],flags=[],lightSpots=[],pulses=[],doors=[],contacts=[],haze=[];
function pine(x,y,z,s,far=false){
 const lean=range(-.23,.23)*s;
 beam([x,y,z],[x+lean,y+s,z],.066*s,0x47382b,.013*s,5,false);
 for(let j=0;j<(far?3:5);j++){
  const a=range(0,6.28),f=far?.38+j*.226:.35+j*.142,rr=(1-f)*.43*s,xx=x+lean*f+rr*cos(a),zz=z+rr*sin(a);
  if(!far)beam([x+lean*(f-.15),y+s*(f-.15),z],[xx,y+s*f,zz],s*.032,tim,.012*s,5,false);
  const color=pick([0x264b42,0x365e4a,0x375847,0x29453a,0x456345]);
  rock(xx,y+s*f,zz,s*(.48-.31*f),s*(.128-.037*f),s*(.47-.29*f),color,0,.21)
 }
}
function maple(x,y,z,s){
 const b=[x+s*.05,y+s*.57,z];
 beam([x,y-.2,z],b,s*.072,0x433226,s*.039,8);
 for(let j=0;j<8;j++){
  const a=j*2.4,r=s*range(.12,.52),h=range(.58,1.09)*s,xx=x+cos(a)*r,zz=z+sin(a)*r;
  const ax=(x+xx)*.5,az=(z+zz)*.5;
  beam([x+.024*s,y+.31*s,z],[ax,y+h*.88,az],s*.037,0x4b3128,s*.02,6,false);
  beam([ax,y+h*.88,az],[xx,y+h,zz],s*.023,0x543429,.01*s,5,false);
  for(let k=0;k<5;k++){
   let t=range(0,6.28),l=range(.04,.205)*s;
   rock(xx+l*cos(t),y+h+range(-.064,.058)*s,zz+l*sin(t),s*range(.114,.232),s*range(.064,.121),s*.193,pick([0xc64319,0x982e13,0xca571e,0xd8721e,0xb54217,0xe6862a]),0,.25)
  }
 }
}

function peak(x,y,z,r,h,k,far=false){
 const n=far?10:17,m=far?6:13,lean=range(-.33,.33)*r,lean2=range(-.29,.29)*r;
 let a0=range(0,10),base=Array.from({length:n},()=>range(.75,1.18));
 let prev,pc;
 for(let j=0;j<=m;j++){
  let t=j/m,row=[],colors=[];
  for(let i=0;i<n;i++){
   let a=TAU*i/n+a0;
   const f=(1.34-t*.96+sin(a*4+t*4)*.054+.037*cos(t*48+a*3))*base[i]*pow(1-t*.9995,.14);
   let level=t+range(-.034,.034)*(j===m?.6:1);
   if(j===m)level=1+range(-.015,.012);
   let px=x+lean*t+r*f*cos(a),py=y+h*level,pz=z+lean2*t+r*.81*f*sin(a);
   row.push([px,py,pz]);
   const wet=(t>.86&&i%3!==2);
   colors.push(tint(wet?mix(k,0x42654b,.55):k,range(.84,1.14)*(.62+.42*t)));
   if(!far&&j===m-1&&i%4===1&&rand()<.8){const mark=pts.length;pine(px,py-1,pz,range(3.5,9),true);if(abs(px)<22 && pz>-81){pts.length=clr.length=norms.length=mark}}
  }
  if(prev)for(let i=0;i<n;i++){
   let p=(i+1)%n;quad(prev[i],row[i],row[p],prev[p],pc[i],colors[i],colors[p],pc[p])
  }
  if(j===m)for(let i=0;i<n;i++)tri(row[i],[x+lean,y+h*1.009,z+lean2],row[(i+1)%n],colors[i]);
  prev=row;pc=colors
 }
}
function mountains(){
 for(let band=0;band<3;band++){
  const rr=[214,307,437][band];
  for(let j=0;j<54;j++){
   let a=TAU*j/54+range(-.064,.064),x=rr*sin(a),z=-48-rr*cos(a);
   let h=range(.29,.72)*rr*(.37+.63*clamp(abs(x)/116));
   peak(x,-56,z,range(.087,.221)*rr,46+h,[0x496762,0x638081,0x759196][band],true)
  }
  flush('远岫 · '+band,world,flat,false)
 }
 for(let side of [-1,1]){
  for(let i=0;i<27;i++){
   const x=side*range(59,132),z=range(-192,68),h=range(60,142)*(.76+.23*min(1,abs(z)/105));
   peak(x,-34,z,range(13,37),h,pick([0x32575a,0x366262,0x426267,0x406367,0x497272]))
  }
  flush('侧岭 · '+side,world,flat,false);
  for(let i=0;i<20;i++){
   let x=range(32,66)*side,z=range(-102,64);
   peak(x,-22,z,range(7,17),range(21,46),pick([0x34574e,0x3e564b,0x496857,0x466256])); 
  }
  for(let i=0;i<11;i++){
   let z=range(-85,51),x=side*range(29,39);
   rock(x,-6,z,range(6,12),range(8,18),range(7,14),0x405d58,1,.24)
  }
  flush('近山 · '+side,world,flat,false)
 }
 // Cliffs beneath the giant figure.
 peak(0,-47,-148,77,61,0x565f55);
 for(let i=0;i<28;i++){
  let a=i*TAU/28;peak(44*cos(a),-46,-148+36*sin(a),range(10,22),range(53,60),pick([0x445951,0x485f56,0x5b6256]));
  pine(43*cos(a),10,-148+36*sin(a),range(4,9),true)
 }
 pole(0,11,-148,44,7,rockgrey,42,64);pole(0,17,-148,43,1.2,patinaColor(),42,64);
 flush('石佛崖座',world,flat,false);
 for(let x of [-36,32])for(let i=0;i<24;i++){
  const u=x+range(-4,4),z=-114+range(-.8,.8);
  beam([u,13,z],[u+range(-.4,.4),-15,z+4],range(.09,.23),pick([0xd3ece0,0x89bdb3,0xb0d7cb]),.47,4,false)
 }
 flush('飞瀑',world,unlit,false);
 for(let i=0;i<170;i++){
  let x=range(-125,125),z=range(-161,89);
  rock(x,range(-13,-8),z,range(7,23),range(.55,2.1),range(5,18),0x8eada6,0,.22)
 }
 flush('云海底层',world,flat,false)
}
function patinaColor(){return 0x6c8176}
const fogMap=()=>{
 let c=document.createElement('canvas');c.width=256;c.height=128;const x=c.getContext('2d');x.scale(2,1);
 let g=x.createRadialGradient(64,64,0,64,64,64);g.addColorStop(0,'rgba(255,255,255,1)');g.addColorStop(.46,'rgba(255,255,255,.58)');g.addColorStop(1,'rgba(255,255,255,0)');x.fillStyle=g;x.fillRect(0,0,128,128);
 return new T.CanvasTexture(c)
};
const soft=fogMap();
function mist(){
 for(let i=0;i<124;i++){
  let x=range(-230,230),z=range(-223,67),y=range(-8,-.6);
  if(i<69){x=(i%2?1:-1)*range(66,183);y=range(4,54);z=range(-215,27)}
  let m=new T.SpriteMaterial({color:i<69?0xffe6c6:0xd6e5d5,map:soft,transparent:true,opacity:range(.19,.52),depthWrite:false,fog:false});
  let a=new T.Sprite(m);a.position.set(x,y,z);a.scale.set(range(42,130),range(7,21),1);scene.add(a);haze.push([a,x,rand()*6])
 }
 const ocean=new T.Mesh(new T.PlaneGeometry(1050,1050),new T.MeshBasicMaterial({color:0x91b4b0}));ocean.rotation.x=-PI/2;ocean.position.y=-10;scene.add(ocean)
}
function bloom(x,y,z,r,c=0xffbc54){
 const sp=new T.Sprite(new T.SpriteMaterial({map:soft,color:c,depthWrite:false,transparent:true,opacity:.47,blending:T.AdditiveBlending}));sp.position.set(x,y,z);sp.scale.setScalar(r);scene.add(sp);return sp
}
function lantern(x,y,z,s=1){
 beam([x,y+.57*s,z],[x,y+1.05*s,z],.022*s,tim,.022*s,4,false);
 pole(x,y-.42*s,z,.35*s,.82*s,0xdc3917,.35*s,12);
 for(let a of [-1,1]){
  pole(x,y+a*.41*s-.061*s,z,.324*s,.122*s,gold,.324*s,10);
  pole(x,y+a*.51*s-.064*s,z,.225*s,.127*s,tim,.225*s,10)
 }
 pole(x,y-1.02*s,z,.058*s,.46*s,red,.026*s,6);
 for(let i=0;i<8;i++){
  const a=PI/4*i;pole(x+.351*s*cos(a),y-.39*s,z+.351*s*sin(a),.012*s,.78*s,0xff9b37,.012*s,4)
 }
 lights.push(bloom(x,y,z,s*2.5,0xff5f1b))
}
function eaves(x,y,z,w,d,h,lod=false){
 let n=lod?5:12,m=lod?3:7;
 // Curved corner ridges and nested tile sweeps.
 for(let k=0;k<4;k++){
  let q=k*PI/2,A=k%2?d/2:w/2,B=k%2?w/2:d/2;
  function pt(a,b,drop=0){
   let dx=a*A*(1-.68*b),dz=B*(1-.68*b),
    ht=h*(.88*pow(b,1.62)+.12*b+.355*pow(abs(a),3.3)*pow(1-b,1.55));
   return [x+dx*cos(q)+dz*sin(q),y+ht+drop,z+dz*cos(q)-dx*sin(q)]
  }
  for(let i=0;i<n;i++){
   let a=-1+i*2/n,b=-1+(i+1)*2/n;
   for(let j=0;j<m;j++){
    const u=j/m,v=(j+1)/m;
    quad(pt(a,u),pt(b,u),pt(b,v),pt(a,v),tint(j===0?rim:roof,range(.91,1.14)))
   }
   quad(pt(a,0),pt(b,0),pt(b,0,-.15*h),pt(a,0,-.15*h),verm);
   beam(pt(a,0,.006),pt(b,0,.006),.029*h,gold,.029*h,5,false);
   if(!lod)for(let j=0;j<m;j++)beam(pt(a,j/m,.01),pt(a,(j+1)/m,.01),.018*h,rim,.016*h,4,false)
  }
  for(let j=0;j<m;j++)beam(pt(1,j/m,.044*h),pt(1,(j+1)/m,.044*h),.05*h,gold,.047*h,6,false);
  let p=pt(1,0);beam(p,[x+(p[0]-x)*1.07,p[1]+.37*h,z+(p[2]-z)*1.07],.078*h,gold,.009*h,7);
  pole(p[0],p[1]-.23*h,p[2],.042*h,.22*h,gold,.042*h,6)
 }
 box(x,y+h*.96,z,w*.325,.10*h,d*.325,roof);
 box(x,y-.11*h,z,w*.78,.19*h,d*.78,verm);
 box(x,y-.23*h,z,w*.66,.095*h,d*.66,paint);
 box(x,y-.285*h,z,w*.62,.05*h,d*.62,gold)
}
function pagoda(x,y,z,s=1,n=4){
 pole(x,y-.55*s,z,4.3*s,1.1*s,rockgrey,4.1*s,8);
 for(let i=0;i<n;i++){
  let f=s*(1-.097*i),w=8.9*f;
  box(x,y+1.77*f,z,w*.55,3.35*f,w*.55,tim);
  for(let k of [-1,1]){
   for(let j=-1;j<=1;j++){
    const off=j*1.43*f;
    box(x+off,y+1.59*f,z+k*w*.278,.77*f,1.65*f,.14*f,0xe4a54b);
    box(x+k*w*.278,y+1.59*f,z+off,.14*f,1.65*f,.77*f,0xe4a54b);
    pole(x+k*2.52*f,y,z+off*1.72,.169*f,3.5*f,red)
   }
   box(x,y+.47*f,z+k*w*.325,w*.73,.16*f,.2*f,red);
   box(x+k*w*.325,y+.47*f,z,.2*f,.16*f,w*.73,red)
  }
  eaves(x,y+3.35*f,z,w,w,2.27*f,true);y+=4.74*f
 }
 pole(x,y,z,.76*s,2.45*s,gold,.035*s,10)
}

function deck(x,L,H,half,y,seedname){
 const len=H-L;
 box(x,y-.89,(H+L)/2,half*2+1.3,1.52,len+.53,rockgrey);
 box(x,y-.41,(H+L)/2,half*2+1.72,.29,len+.62,0x746955);
 box(x,y-.54,(H+L)/2,half*2+1.96,.116,len+1.17,gold);
 const cols=ceil(half*2/2.4),rows=ceil(len/1.82),w=2*half/cols,d=len/rows;
 for(let i=0;i<cols;i++)for(let j=0;j<rows;j++){
  const px=x-half+(i+.5)*w,zz=L+(j+.5)*d;
  box(px,y-.135,zz,w-.026,.27,d-.024,tint(pick([0xa79c86,0xada28d,0x988f7d,0xac9e88]),range(.9,1.06)))
 }
 for(let s of [-1,1]){
  box(x+s*2.21,y+.011,(L+H)/2,.096,.02,len,0x9c7032);
  box(x+s*2.38,y+.012,(L+H)/2,.029,.022,len,0xd4aa60)
 }
 peak(x,-26,(H+L)/2,half*1.13,25+y,0x435851)
 flush(seedname,world,std);
}
function rail(a,b,count,bright=false){
 const w=bright?verm:0x716451,up=(p,h)=>[p[0],p[1]+h,p[2]],lerp=(j)=>a.map((v,i)=>v+(b[i]-v)*j/count);
 for(let i=0;i<=count;i++){
  let [x,y,z]=lerp(i);
  box(x,y+.5,z,.32,1.19,.32,w);
  box(x,y+.15,z,.45,.29,.45,rockgrey);
  box(x,y+1.106,z,.44,.141,.44,bright?gold:slab)
  pole(x,y+1.18,z,.18,.21,bright?tim:rockgrey,.105,6)
 }
 for(let h of [.38,.93])beam(up(a,h),up(b,h),.114,w,.114,6);
 if(bright)beam(up(a,1.0),up(b,1.0),.033,gold,.033,5)
}
function path(z1,z2,width,num,step=false){
 let d=(z1-z2)/num,dy=(terrain(z2)-terrain(z1))/num;
 for(let i=0;i<num;i++){
  let z=z1-i*d,y=terrain(z)+dy*.48;
  box(0,y-.177,z-d/2,width*2+.1,.35,d-.012,tint(step?0xb6a894:0x91694b,range(.8,1.13)));
  if(step)box(0,y-.007,z-.083,width*2+.1,.04,.067,0x89765a);
  if(i%6===0)box(0,y-.55,z-d/2,width*2+1.34,.34,.5,verm);
  if(i%10===3)for(let k of [-1,1]){
   let xx=width*k;
   pole(xx,y-13,z,.43,12.7,tim,.29);
   beam([xx,y-4.34,z],[xx,y-.48,z-3.45],.24,verm,.24,6);
   beam([xx,y-4.34,z],[xx,y-.48,z+3.45],.24,verm,.24,6)
  }
 }
 for(let k of [-1,1]){
  rail([k*width,terrain(z1),z1],[k*width,terrain(z2),z2],step?8:10,true);
  beam([k*width,terrain(z1)-.41,z1],[k*width,terrain(z2)-.41,z2],.36,tim,.36,6);
  for(let t of [.08,.5,.92]){
   let z=z1+(z2-z1)*t;stoneLamp(k*(width-.14),terrain(z),z,.71)
  }
 }
}
function stoneLamp(x,y,z,s=1){
 box(x,y+.11*s,z,.87*s,.22*s,.87*s,rockgrey);
 pole(x,y+.2*s,z,.33*s,.94*s,slab,.232*s,8);
 box(x,y+1.2*s,z,.89*s,.21*s,.89*s,rockgrey);
 box(x,y+1.64*s,z,.58*s,.71*s,.58*s,0xffb945);
 for(let i of [-1,1])for(let j of [-1,1])box(x+i*.326*s,y+1.64*s,z+j*.326*s,.075*s,.72*s,.075*s,tim)
 box(x,y+2*s,z,1.07*s,.11*s,1.07*s,rim);
 pole(x,y+2.04*s,z,.72*s,.34*s,roof,.12*s,4);pole(x,y+2.36*s,z,.142*s,.196*s,gold,.042*s,6);
 bloom(x,y+1.67*s,z,s*2.08)
}
function gate(x,y,z,d){
 for(let s of [-1,1]){
  for(let j of [-1,1]){
   const xx=x+s*3.47,zz=z+j*1.3;
   contacts.push([xx,zz,.82]);pole(xx,y,zz,.63,.57,rockgrey);pole(xx,y+.55,zz,.395,6.8,verm,.344,12);
   for(let h of [.7,5.24,6.7])pole(xx,y+h,zz,.425,.19,gold);
   box(xx,y+6.36,zz,1.8,.29,.85,paint);
   beam([xx,y+5.67,zz],[xx+s*1.3,y+6.87,zz],.195,red,.18,5);
   beam([xx,y+5.67,zz],[xx-s*1.3,y+6.87,zz],.195,red,.18,5)
  }
  box(x,y+6.08,z+1.3*s,9.8,.62,.5,verm);box(x,y+6.37,z+1.3*s,10.67,.11,.61,gold);
  for(let j=0;j<11;j++)box(x+(j-5)*.81,y+6.82,z+s*1.13,.29,.71,2.1,tim);
  lantern(x+s*2.37,y+4.74,z+1.47,1);
  if(d){
   box(s*10.45,y+2.26,z,13.47,4.7,.72,0xbc9e78);
   box(s*10.45,y+4.66,z,13.75,.45,1.6,roof);
   box(s*10.45,y+.42,z,13.46,.85,1.2,rockgrey);
   for(let j=0;j<4;j++)box(s*(4.18+4.18*j),y+2.36,z,.5,4.92,1.1,verm)
  }
 }
 eaves(x,y+7.35,z,12.72,6.13,2.46);
 eaves(x,y+9.74,z,8.23,4.69,1.8,true);
 box(x,y+5.69,z+1.68,2.91,1.07,.17,gold);box(x,y+5.69,z+1.79,2.76,.92,.063,paint);
 sign(x,y+5.69,z+1.84,d?'照　心':'渡　雲',2.49,.86);
 flush('山门 · '+z,world,std);
 if(d){
  for(let s of [-1,1]){
   let leaf=new T.Group();leaf.name='山门扉 '+s;leaf.position.set(s*3.18,y,z);world.add(leaf);
   box(-s*1.59,2.68,0,3.18,5.45,.32,verm);
   for(let row=0;row<6;row++)for(let j=0;j<4;j++)pole(-s*(.43+.77*j),.53+.82*row,.199,.079,.151,gold,.075,6);
   for(let j=0;j<5;j++)box(-s*(.08+j*.755),2.68,.17,.06,5.45,.045,wood);
   for(let k of [0,5.22])box(-s*1.59,.12+k,0,3.19,.22,.46,gold);
   flush('朱门',leaf,std);doors.push([leaf,s])
  }
 }
}
function sign(x,y,z,text,width,h){
 let c=document.createElement('canvas');c.width=512;c.height=180;let ctx=c.getContext('2d');
 ctx.textAlign='center';ctx.textBaseline='middle';ctx.font='bold 125px KaiTi, STKaiti, SimSun, serif';ctx.fillStyle='#ffdb86';ctx.fillText(text,256,96);
 let t=new T.CanvasTexture(c);t.colorSpace=T.SRGBColorSpace;
 let m=new T.Mesh(new T.PlaneGeometry(width,h),new T.MeshBasicMaterial({map:t,transparent:true,depthWrite:false}));m.position.set(x,y,z);scene.add(m);plaques.push(m)
}
function shrine(q,i){
 const x=q.x,z=q.z,y=terrain(z);
 for(let side of [-1,1]){
  const xx=x+side*1.35;
  pole(xx,y,z,.325,.29,rockgrey);pole(xx,y+.26,z,.186,3.13,red,.177);
  box(xx,y+3.23,z,.76,.244,1.15,paint);
  for(let h of [.41,2.9])pole(xx,y+h,z,.217,.128,gold);
  beam([xx,y+2.62,z],[x+side*.65,y+3.39,z],.099,tim)
  lantern(x+side*1.62,y+2.12,z+.29,.48)
 }
 box(x,y+3.47,z,3.68,.33,.56,verm);eaves(x,y+3.97,z,4.58,2.62,1.08,true);
 beam([x,y+3.6,z],[x,y+2.6,z],.086,tim);
 pole(x,y+.025,z,1.8,.09,0xae8d5a,1.8,24);
 flush('钟亭'+(i+1),world,std);
 const g=new T.Group();g.name=q.name;g.position.set(x,y+2.91,z);world.add(g);
 pole(0,-2,0,.92,.24,0xa47436,.77,16);
 pole(0,-1.77,0,.754,1.07,0x82642e,.62,20);
 pole(0,-.72,0,.636,.46,0xa67d3b,.277,16);
 pole(0,-.27,0,.21,.3,gold,.13,10);
 for(let k of [-1.97,-1.79,-1.6,-1.05,-.79])pole(0,k,0,k< -1.85?.946:k< -1.3?.778:.686,.074,light,k< -1.85?.946:k< -1.3?.778:.686,20);
 for(let j=0;j<12;j++){
  let a=j*PI/6;
  for(let k=0;k<2;k++)rock(.69*cos(a),-1.24-.195*k,.69*sin(a),.078,.092,.078,0xf2bf64)
 }
 flush('悬钟',g,std);bellGroup.push(g);
 contacts.push([x,z,1.11]);for(let u of [-1,1])contacts.push([x+u*1.35,z,.36]);
 const pl=bloom(x,y+1.46,z+.74,2.6);
 lightSpots.push(pl)
}
function temple(){
 const sets=[[35,58,9.25,5.8,'渡云台'],[-9,12,16.72,9.6,'听松院'],[-41,-23,16,15.6,'照心阶'],[-78,-62,13,18.6,'望佛台']];
 for(let [a,b,w,y,name] of sets){
  deck(0,a,b,w,y,name);
  for(let s of [-1,1]){
   rail([w*s,y,a],[w*s,y,b],9);rail([5.1*s,y,a],[w*s,y,a],max(3,floor(w*.42)));rail([5.1*s,y,b],[w*s,y,b],max(3,floor(w*.42)));
   for(let z of [a+.9,b-.9])stoneLamp((w-.75)*s,y,z,.98)
  }
  flush('石栏 · '+name)
 }
 rail([-5.1,5.8,58],[5.1,5.8,58],5);rail([-5.1,18.6,-78],[5.1,18.6,-78],6);
 path(35,12,3.36,54);path(-9,-23,4.94,32,true);path(-41,-62,3.96,54);
 flush('腾云石阶与木桥',world,std);
 gate(0,15.6,-40.62,true);
 gate(0,5.8,56,false);
 for(let i=0;i<3;i++)shrine(spots[i],i);
 for(let side of [-1,1]){
  for(let i=0;i<5;i++){
   let x=side*range(22,32),z=range(-93,-50);peak(x,-20,z,9,range(22,36),0x43534b,true)
  }
  for(let j=0;j<4;j++){
   let x=side*[22,32,42,56][j],z=[-32,18,-85,-56][j],y=[13,8,19,23][j];
   peak(x,-26,z,11,26+y,0x4a5d4f);
   pagoda(x,y,z,[1.25,.93,1.48,1.11][j],[4,4,5,3][j])
  }
 }
 flush('山寺群',world,flat,false);
 for(let [x,y,z,s] of [[-10,5.3,47,10],[10,5.2,42,11],[14,3.4,32,9],[-18,8,4,13],[-13,8,-9,8],[17,7,-6,10],[15,14,-29,11],[-15,15,-37,9],[-13,17,-70,12],[15,17,-68,10]]){
  contacts.push([x,z,1.05]);rock(x,y-3.3,z,4.9,3.83,4.91,rockgrey,1,.16);maple(x,y,z,s)
 }
 flush('山枫',world,flat,true);
 for(let i=0;i<48;i++){
  const x=(i%2?1:-1)*range(17,27),z=range(-96,56),y=terrain(z)-range(3,11);
  rock(x,y-5,z,5.5,6,5.5,rockgrey,0,.2);pine(x,y,z,range(4,10))
 }
 flush('近松');
 for(let x of [-1,1])for(let i=0;i<3;i++){
  const xx=x*(6.8+i*.24),z=36.8+i*7.38;
  contacts.push([xx,z,.46]);pole(xx,5.8,z,.101,6.55,tim);pole(xx,12.21,z,.16,.63,gold,.02,8);beam([xx-.98,11.85,z],[xx+.98,11.85,z],.071,gold);
  banner(xx,11.8,z+.20,1.45,4.55,x);
  lantern(xx-x*.941,10.87,z,.63)
 }
 for(let j=0;j<480;j++){
  let [a,b,w,y]=pick(sets),z=range(a,b),x=range(-w,w),h=range(.018,.049);
  let t=range(0,6.28),l=range(.048,.14);tri([x,y+h,z],[x+cos(t)*l,y+h,z+sin(t)*l],[x-sin(t)*l*.61,y+h+.015,z+cos(t)*l*.62],pick([0xd48c2e,0xb13d16,0xeb9a28]))
 }
 flush('经幡与落叶');
 pole(0,18.62,-70,2.35,.18,0x97815a,2.35,32);pole(0,18.83,-70,1.98,.32,0x695537,1.74,32);
 for(let i=0;i<16;i++){
  let a=TAU*i/16,s=sin(a),c=cos(a);
  const p=[s*1.02,19,-70+c*1.02],q=[s*1.74,19.69,-70+c*1.74],l=[s*1.36+.36*c,19.19,-70+c*1.36-.36*s],r=[s*1.36-.36*c,19.19,-70+c*1.36+.36*s];
  quad(p,l,q,r,i%2?0xd99b42:0xffcd68);
 }
 pole(0,19.025,-70,1.17,.16,0xf2b343,1.22,26);const lotus=flush('金莲',world,std);lotus.geometry.translate(0,-18.6,70);lotus.position.set(0,18.6,-70);petals=lotus
 contacts.push([0,-70,1.87]);lightSpots.push(bloom(0,19.59,-70,3.1));
}
function banner(x,y,z,w,h,sign){
 const geo=new T.PlaneGeometry(w,h,12,36);let a=geo.attributes.position;let c=[];
 for(let i=0;i<a.count;i++){
  let line=floor(i/13),u=i%13,v=abs(u-6)+abs(line-14);
  const outline=(line===2||line===33||u===1||u===11||v===4||v===1||(u===6&&line>=20&&line<=27));
  c.push(...col(outline?0xffb342:0xb92d17).toArray())
 }
 geo.setAttribute('color',new T.Float32BufferAttribute(c,3));
 let m=new T.Mesh(geo,new T.MeshLambertMaterial({side:T.DoubleSide,vertexColors:true}));m.position.set(x,y-h/2,z);flags.push([m,a.array.slice(),sign]);scene.add(m)
}

function from64(enc){const bin=atob(enc),a=new Uint8Array(bin.length);for(let i=0;i<bin.length;i++)a[i]=bin.charCodeAt(i);return a.buffer}
async function buddha(){
 const gltf=await new GLTFLoader().parseAsync(from64(STATUE),'');
 const group=new T.Group();group.name='山中坐像';group.position.set(0,18.2,-148);group.scale.setScalar(5.03);
 gltf.scene.updateMatrixWorld(true);
 const batches=new Map();
 gltf.scene.traverse(o=>{if(!o.isMesh)return;
 const g=o.geometry.index?o.geometry.toNonIndexed():o.geometry.clone();
 for(const n of Object.keys(g.attributes))if(!['position','normal'].includes(n))g.deleteAttribute(n);
 g.applyMatrix4(o.matrixWorld);const m=o.material;
 if(!batches.has(m))batches.set(m,[]);batches.get(m).push(g)
 });
 for(let [m,arr] of batches){
  let g=mergeGeometries(arr,false),mat=m.clone();mat.roughness=.73;mat.metalness=.23;mat.side=T.DoubleSide;
  const p=g.attributes.position,c=new Float32Array(p.count*3);
  for(let i=0;i<p.count;i++){
   let x=p.getX(i),y=p.getY(i),z=p.getZ(i);let a=.87+.04*sin(y*11+sin(x*2))+.032*cos(z*8+x*14)+.022*sin(z*49+y*102);
   c[i*3]=a;c[i*3+1]=a+.025;c[i*3+2]=a+.02;
  }
  g.setAttribute('color',new T.BufferAttribute(c,3));mat.vertexColors=true;
  if(/金/.test(m.name)){gilt.push([mat,m.name.includes('明金')?1.4:m.name.includes('面')?.42:.24]);mat.emissive.set(0xffaa47);mat.emissiveIntensity=0}
  const obj=new T.Mesh(g,mat);obj.name=m.name;group.add(obj);
  for(const q of arr)q.dispose()
 }
 world.add(group)
}
function fireflies(){
 const count=380,pos=new Float32Array(count*3);
 for(let i=0;i<count;i++){
  pos[3*i]=range(-20,20);pos[i*3+2]=range(-84,55);pos[i*3+1]=terrain(pos[i*3+2])+range(-1,11)
 }
 const g=new T.BufferGeometry();g.setAttribute('position',new T.BufferAttribute(pos,3));
 const a=new T.Points(g,new T.PointsMaterial({color:0xffd67c,size:.24,map:soft,opacity:.92,transparent:true,depthWrite:false,blending:T.AdditiveBlending}));
 scene.add(a);
 const positions=g.attributes.position;
 const orig=positions.array.slice();return t=>{
  for(let i=0;i<count;i++)positions.array[i*3+1]=orig[i*3+1]+.16*sin(1.2*t+i*3.73);
  positions.needsUpdate=true;a.position.x=sin(t*.17)*1.4;a.position.z=1.3*cos(t*.21)
 }
}
const flock=new T.Group();
function birds(){
 for(let i=0;i<14;i++){
  const b=new T.Group(),f=range(.53,1.16);b.scale.setScalar(f);b.position.set(i*3.11,range(-2.7,2.1)+cos(i)*1.7,-abs(i-6.5)*1.81);
  for(let s of [-1,1]){
   tri([0,0,.27],[-.5,.21,s*.71],[.18,.58,s*1.67],0x2b3c39);
   tri([.18,.58,s*1.67],[.57,.16,s*.44],[0,0,0],0x253b39);
   flush('飞羽',b,flat,false)
  }
  flock.add(b)
 }
 scene.add(flock)
}

// Three optional wish lamps in the side courts.
export const wishes=[
 {name:'归舟',x:5.35,z:39.6,verse:'一灯照水，渡舟归岸。'},
 {name:'听雨',x:-11.6,z:-2.2,verse:'山雨过松，静听茶沸。'},
 {name:'长明',x:10.8,z:-33.6,verse:'留一盏光，照后来人。'}
];
const holders=[],motes=[],lights=[],gilt=[],plaques=[];
let moon=0;
export function wishStands(){
 for(const w of wishes){
  const {x,z,name}=w,y=terrain(z);
  pole(x,y,z,.67,.2,rockgrey,.63,8);pole(x,y+.17,z,.54,.16,gold,.45,8);
  pole(x,y+.33,z,.38,.69,paint,.27,8);pole(x,y+.96,z,.53,.16,wood,.62,8);
  pole(x,y+1.12,z,.61,.057,gold,.58,8);
  for(let i of [-1,1]){
   pole(x+.49*i,y+.97,z,.06,1.82,gold,.046,8);
   beam([x+.48*i,y+2.57,z],[x+.85*i,y+2.99,z],.056,light,.03,6)
  }
  box(x,y+2.79,z,1.55,.13,.33,verm);box(x,y+2.89,z,1.72,.06,.36,gold);
  flush('愿灯座 · '+name,world,std);
  const holder=new T.Group();holder.position.set(x,y+2,z);scene.add(holder);
  pole(0,-.46,0,.33,.8,0xffc957,.37,8);
  for(let a of [-.46,.34])pole(0,a,0,.399,.09,verm,.399,8);
  for(let j=0;j<8;j++){let a=j*PI/4;beam([.33*sin(a),-.42,.33*cos(a)],[.37*sin(a),.38,.37*cos(a)],.015,0xc47022,.015,4)}
  pole(0,-.79,0,.052,.33,0xdd4014,.025,5);
  flush('愿灯 · '+name,holder,unlit,false);
  const glow=bloom(x,y+2,z,3.8,0xffce57);
  holders.push([holder,glow,y]);contacts.push([x,z,.89])
 }
 // One shared instanced mesh for the distant lanterns.
 const lamp=new T.CylinderGeometry(.46,.35,1.12,6,5,false);
 const p=lamp.attributes.position,gl=[];
 for(let i=0;i<p.count;i++){
  let y=p.getY(i);const u=abs(y)>.52?.22:y>0?.87:1.41;
  gl.push(u,u*(y>0?.8:1.16),u*(y>0?.6:1))
 }
 lamp.setAttribute('color',new T.Float32BufferAttribute(gl,3));
 const material=new T.MeshBasicMaterial({color:0xffda85,fog:false,vertexColors:true});
 const many=new T.InstancedMesh(lamp,material,136);many.frustumCulled=false;scene.add(many);
 for(let i=0;i<136;i++){
  const x=(i%2?1:-1)*range(6,65),z=range(-121,20),u=range(0,88),k=range(.57,1.26);
  motes.push([x,z,u,k]);
  many.setColorAt(i,col(pick([0xff9d55,0xffce76,0xff7040,0xffe69d])))
 }
 const o=new T.Object3D();
 const fireGeo=new T.BufferGeometry(),lampCores=new Float32Array(motes.length*3);
 fireGeo.setAttribute('position',new T.BufferAttribute(lampCores,3));
 const sparks=new T.Points(fireGeo,new T.PointsMaterial({size:3.2,color:0xff802b,map:soft,fog:false,transparent:true,opacity:.45,depthWrite:false,blending:T.AdditiveBlending}));
 sparks.frustumCulled=false;scene.add(sparks);
 return (t,dt,mask,night)=>{
  for(let i=0;i<3;i++){
   const [m,g,y]=holders[i];m.visible=g.visible=!(mask&(1<<i));
   m.position.y=g.position.y=y+1.96+.072*sin(t*2+i);m.rotation.y=t*.53;g.material.opacity=.6+.17*cos(t*2+i)
  }
  sparks.visible=many.visible=mask===7;
  if(many.visible){
   for(let i=0;i<motes.length;i++){
    const [x,z,u,k]=motes[i];o.position.set(x+sin(t*.31+i)*2.5,-4+((t*(1.7+k*.84)+u)%88),z+cos(t*.17+i)*3.6);
    o.rotation.set(.126*sin(i+t),i+t*.15,.147*cos(i*.55+t));
    o.position.toArray(lampCores,i*3);o.scale.setScalar(k*.94);o.updateMatrix();many.setMatrixAt(i,o.matrix)
   }
   many.instanceMatrix.needsUpdate=true;fireGeo.attributes.position.needsUpdate=true
  }
  const diff=Number(night)-moon;
  if(abs(diff)>.0001){
   moon+=diff*min(1,dt*2.3);skyMat.uniforms.night.value=moon;
   scene.fog.color.copy(dayFog).lerp(lateFog,moon);
   for(const [m,power] of gilt)m.emissiveIntensity=power*moon;
   sun.color.copy(daylight).lerp(moonlight,moon);sun.intensity=2.19-1.11*moon;
   hemi.intensity=1.42-.84*moon;hemi.color.copy(cream).lerp(blue,moon);
   glowLight.intensity=1.07-.19*moon;
   for(const [a] of haze)a.material.color.copy(cloudWhite).lerp(cloudBlue,moon);
   for(const sp of lights)sp.material.opacity=.47+moon*.43
  }
 }
}
const dayFog=col(0xf4d6a8),lateFog=col(0x243e5d),daylight=col(0xffe1ac),moonlight=col(0x91beee),cream=col(0xfff3dd),blue=col(0x8cb3ee),cloudWhite=col(0xffe6c6),cloudBlue=col(0x6286b7);

let petals,festivities,dust,gateAmount=0,gateChanged=0;
export const blockers=contacts;
export async function build(){
 const statue=buddha();mountains();mist();temple();dust=fireflies();birds();festivities=wishStands();
 await statue;renderer.shadowMap.needsUpdate=true;
 for(let q of spots){
  const g=new T.RingGeometry(.988,1.014,64);const a=new T.Mesh(g,new T.MeshBasicMaterial({color:0xffdd94,side:T.DoubleSide,transparent:true,depthWrite:false}));a.rotation.x=-PI/2;a.position.set(q.x,terrain(q.z)+.15,q.z);scene.add(a);pulses.push(a)
 }
}
export function frame(t,dt,rank,ringTime,mask=0,night=false){
 festivities(t,dt,mask,night);
 const open=rank===4?1.14:1;
 petals.scale.x=petals.scale.z=petals.scale.x+(open-petals.scale.x)*min(1,dt*3.4);
 petals.scale.y=1.06-(petals.scale.x-1)*1.34;
 const step=dt*.62;let v=rank>=3?min(1,gateAmount+step):0;
 if(v!==gateAmount){
  gateAmount=v;for(let [g,s] of doors)g.rotation.y=-s*v*v*(3-2*v)*1.49;
  if(v===0||v>=1||t-gateChanged>.3){renderer.shadowMap.needsUpdate=true;gateChanged=t}
 }
 for(let i=0;i<3;i++){
  let a=t-ringTime[i];bellGroup[i].rotation.z=a<5?sin(a*7.5)*.32*Math.exp(-a*.98):0
 }
 for(let i=0;i<4;i++){
  lightSpots[i].material.opacity=i===rank?.50+sin(t*3.1)*.16:i<rank?.43:.10;
  let u=t*.54%1,a=pulses[i];a.visible=i===rank;a.scale.setScalar(1.2+1.56*u);a.material.opacity=(1-u)*.7
 }
 sky.position.copy(camera.position);skyMat.uniforms.time.value=t;skyMat.uniforms.progress.value=rank/4;
 dust(t);for(let [s,x,k] of haze)s.position.x=x+sin(k+.031*t)*9;
 for(let [mesh,arr,sign] of flags){
  let p=mesh.geometry.attributes.position;
  for(let i=0;i<p.count;i++){let u=floor(i/13)/36,ff=t*2.8-sign*u*5.2+i%13*.095+mesh.position.z;
   p.array[i*3+2]=.38+.29*u+(.34*sin(ff)+.11*cos(ff*1.8))*u;
   p.array[i*3]=arr[3*i]+u*u*(.37+.36*sin(t*2+u*1.3));
  }
  p.needsUpdate=true;
 }
 for(let i=0;i<flock.children.length;i++){
  const b=flock.children[i];b.children[0].rotation.x=sin(3.5*t+i*1.72)*.27;b.children[1].rotation.x=-b.children[0].rotation.x
 }
 flock.position.set(104-(t*3.9%245),38+5.2*sin(t*.142),-101+6*cos(t*.13));
}
export function doorway(){return gateAmount}
export function render(){renderer.render(scene,camera)}
export async function exportLevel(){
 const snapshot=world.clone();
 for(const [m] of [...flags,...holders]){let copy=m.clone();copy.name=copy.isGroup?'愿灯':'经幡';snapshot.add(copy)}
 for(const q of plaques){let m=q.clone();m.name='山门匾额';snapshot.add(m)}
 const mats=new Map();
 snapshot.traverse(o=>{
  if(!o.isMesh)return;
  const m=o.material;
  if(m.isMeshLambertMaterial){
   if(!mats.has(m))mats.set(m,new T.MeshStandardMaterial({color:m.color,roughness:.93,metalness:0,side:m.side,vertexColors:true,name:'岩彩'}));
   o.material=mats.get(m);
  }else if(m.emissive&&m.emissiveIntensity===0){
   const baked=m.clone();baked.emissive.set(0x000000);baked.emissiveIntensity=1;o.material=baked
  }
 });
 snapshot.updateMatrixWorld(true);
 const glb=await new GLTFExporter().parseAsync(snapshot,{binary:true,onlyVisible:true,trs:false,maxTextureSize:512});
 const a=document.createElement('a');a.download='云钟山境-可编辑全景.glb';a.href=URL.createObjectURL(new Blob([glb],{type:'model/gltf-binary'}));a.click();setTimeout(()=>URL.revokeObjectURL(a.href),30000);return glb.byteLength
}
