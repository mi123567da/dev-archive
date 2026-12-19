import {MeshoptDecoder} from '../构建工具/meshoptimizer/meshopt_decoder.mjs';
import * as T from 'three';
import {mergeGeometries,toCreasedNormals} from 'three/addons/utils/BufferGeometryUtils.js';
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
renderer.outputColorSpace=T.SRGBColorSpace;renderer.shadowMap.enabled=false;renderer.shadowMap.type=T.PCFSoftShadowMap;renderer.shadowMap.autoUpdate=false;
renderer.setClearColor(0xffe5ba);camera.rotation.order='YXZ';
export function resize(ratio){camera.aspect=innerWidth/innerHeight;camera.updateProjectionMatrix();renderer.setPixelRatio(min(devicePixelRatio||1,ratio));renderer.setSize(innerWidth,innerHeight,false)}
resize(Math.min(.88,Math.sqrt(870000/(innerWidth*innerHeight))));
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
 vec2 p=d.xz/(h+.16)*vec2(2.0,4.2);p.x+=time*.0032;p.y+=.006*sin(time*.026);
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
const sky=new T.Mesh(skyGeo,skyMat);sky.renderOrder=80;sky.frustumCulled=false;scene.add(sky);
scene.fog=new T.FogExp2(0xe6d5af,.00266);
const sun=new T.DirectionalLight(0xffe1ac,2.19);sun.position.set(-60,111,39);sun.target.position.set(0,6,0);
sun.castShadow=true;sun.shadow.mapSize.set(2048,2048);Object.assign(sun.shadow.camera,{left:-72,right:72,bottom:-78,top:78,near:.5,far:300});sun.shadow.normalBias=.044;sun.shadow.bias=-.00025;sun.shadow.camera.updateProjectionMatrix();
const hemi=new T.HemisphereLight(0xfff3dd,0x7c9892,1.42);scene.add(sun,sun.target,hemi);
const glowLight=new T.DirectionalLight(0xffb574,1.07);glowLight.position.set(-68,36,-70);scene.add(glowLight);
let pts=[],clr=[],norms=[],trim=[];
const detailSpans=new Map();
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
 if(location.hash==='#export'&&!g.attributes.position.array.every(Number.isFinite))throw Error('Invalid position in '+n);
 g.computeBoundingSphere();const mesh=new T.Mesh(g,m);mesh.name=n;mesh.castShadow=mesh.receiveShadow=shadow;p.add(mesh);
 if(trim.length)detailSpans.set(mesh,trim);
 pts=[];clr=[];norms=[];trim=[];return mesh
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
const bellGroup=[],flags=[],lightSpots=[],pulses=[],doors=[],contacts=[];

// Surveyed scale in metres. Ornament is separate from gameplay collision.
function stroke(poly,r,c,seg=6,closed=false){
 const n=poly.length;
 for(let i=1;i<n;i++)beam(poly[i-1],poly[i],r,c,r,seg,false);
 if(closed)beam(poly[n-1],poly[0],r,c,r,seg,false)
}
function band(x,y,z,R,r,c,n=36,side=5){
 const v=(j,k)=>{const a=TAU*j/n,b=TAU*k/side,w=R+r*cos(b);return [x+w*sin(a),y+r*sin(b),z+w*cos(a)]};
 for(let j=0;j<n;j++)for(let k=0;k<side;k++)quad(v(j,k),v(j+1,k),v(j+1,k+1),v(j,k+1),c)
}
function verticalRing(x,y,z,R,r,c,n=28){
 const line=[];for(let j=0;j<n;j++)line.push([x+R*cos(j*TAU/n),y+R*sin(j*TAU/n),z]);stroke(line,r,c,7,true)
}
function rosette(x,y,z,s,metal=gold,k=8){
 for(let j=0;j<k;j++){
  const a=TAU*j/k,p=(u,v,w)=>[x+s*(u*sin(a)+v*cos(a)),y+s*(u*cos(a)-v*sin(a)),z+w*s];
  let a0=p(.07,0,.06),l=p(.57,.172,.076),q=p(1,0,.026),r=p(.57,-.172,.076),b=p(.46,0,.23);
  tri(a0,l,b,metal);tri(l,q,b,metal);tri(q,r,b,tint(metal,.71));tri(r,a0,b,tint(metal,.69));
 }
 beam([x,y,z],[x,y,z+s*.22],s*.23,light,s*.13,12)
}
async function bellBodies(){
 const encoded=window.BELL_DATA;delete window.BELL_DATA;
 const original=await new GLTFLoader().parseAsync(from64(encoded),'');
 let mesh;original.scene.traverse(o=>{if(o.isMesh)mesh=o});
 const geo=mesh.geometry.clone();geo.translate(0,-2,0);
 const p=geo.attributes.position,cs=[];
 for(let i=0;i<p.count;i++){
  let a=p.getX(i),b=p.getY(i),c=p.getZ(i),u=Math.atan2(a,c);
  let f=sin(21*u+b*8.0)*.068+.05*sin(91*u-13*b)+.04*sin(50*u+115*b);
  let tone=mix(0x905529,0x3d765f,clamp((f+.045)*2.15));
  cs.push(...tone.multiplyScalar(1+f).toArray())
 }
 geo.setAttribute('color',new T.Float32BufferAttribute(cs,3));
 const mat=new T.MeshStandardMaterial({vertexColors:true,metalness:.38,roughness:.52,side:T.DoubleSide,name:'风化青铜'});
 bellGroup.forEach((g,i)=>{const b=new T.Mesh(geo,mat);b.name='铸钟 · '+spots[i].name;b.castShadow=b.receiveShadow=true;g.add(b)})
}
function dressBell(g){
 const brass=0xc28b46,pat=0x3d6a59;
 for(const [v,r,h] of [[.049,.951,.021],[.12,.912,.021],[.22,.82,.026],[.35,.777,.025],[.44,.77,.014],[.94,.746,.018],[1.01,.74,.011],[1.32,.695,.026],[1.41,.668,.018],[1.66,.34,.023],[1.735,.22,.028]])band(0,v-2,0,r,h,brass,72,6);
 for(let n=0;n<16;n++){
  const a=TAU*n/16;
  const local=(u,h,r)=>[(r+.013)*sin(a+u),h-2,(r+.013)*cos(a+u)];
  for(let j of [0,1]){
   const h=1.093+.148*j,r=.733-.019*j;
   beam(local(0,h,r-.038),local(0,h,r+.05),.057,brass,.038,10);
   beam(local(0,h,r+.038),local(0,h,r+.064),.037,light,.021,9)
  }
  for(let side of [-1,1]){
   let arc=[];
   for(let j=0;j<=9;j++){
    const t=j/9,h=.47+.422*t;
    arc.push(local(side*.132*(sin(t*PI)**.88),h,.787-.038*h))
   }
   stroke(arc,.0128,brass,5)
  }
  const l=local(-.065,.62,.764),r=local(.065,.62,.764),b=local(0,.49,.766),p=local(0,.804,.761),q=local(0,.656,.819);
  tri(b,l,q,pat);tri(l,p,q,0xc99957);tri(p,r,q,0xd39950);tri(r,b,q,pat);
  const vine=[];for(let j=0;j<9;j++){let w=j/8;vine.push(local((w-.5)*.39,.293+.038*sin(TAU*w),.808-.014*sin(TAU*w)))}
  stroke(vine,.014,light,5);
  stroke([local(-.081,1.424,.658),local(-.05,1.545,.56),local(0,1.67,.333),local(.05,1.545,.56),local(.081,1.424,.658)],.018,gold,6)
 }
 verticalRing(0,-.108,0,.19,.052,brass);
 for(let s of [-1,1])stroke([[0,.052,0],[s*.14,.12,0],[s*.32,.01,0],[s*.35,-.173,0],[s*.19,-.277,0]],.052,brass,9)
 pole(0,-2.18,0,.083,.45,0x4b312a,.057,20);band(0,-2.13,0,.089,.022,gold,26);
 flush('钟钮 · 莲纹 · 钟乳',g,std);
}
function bracket(x,y,z,w){
 for(let j=0;j<3;j++){
  const q=(.52+j*.32)*w,h=(.11+.02*j)*w;
  box(x,y+j*.145*w,z,q,h,w*.22,j===1?verm:paint);
  box(x,y+j*.145*w,z,.22*w,h,q,j===1?verm:paint);
  for(let sign of [-1,1]){
   box(x+q*sign*.42,y+j*.145*w+.063*w,z,.158*w,.143*w,.24*w,gold);
   box(x,y+j*.145*w+.063*w,z+q*sign*.42,.24*w,.143*w,.158*w,gold)
  }
 }
}
function drumBase(x,y,z,s){
 for(let [a,r,h,k,c] of [[0,.53,.09,.53,rockgrey],[.09,.52,.089,.441,slab],[.179,.44,.059,.43,rim],[.236,.43,.091,.47,slab],[.322,.47,.087,.38,rockgrey],[.407,.38,.049,.38,gold]]){
  pole(x,y+s*a,z,r*s,h*s,c,k*s,32)
 }
 band(x,y+.308*s,z,.443*s,.033*s,0xbc9866,30)
}


// Layered boughs and individual serrated maple leaves.
let auxSeed=775;
const ar=()=>{auxSeed=(Math.imul(auxSeed,1664525)+1013904223)>>>0;return auxSeed/4294967296};
function leaves(x,y,z,d,n,c){
 const leafStart=pts.length/3;
 for(let i=0;i<n;i++){
  let a=ar()*TAU,v=ar()*2-1,r=d*sqrt(1-v*v)*(.59+.45*ar());
  let px=x+r*sin(a),pz=z+r*cos(a),py=y+v*d*.57;
  const angle=ar()*TAU,L=d*(.14+ar()*.19),tilt=ar()-.44;
  const leaf=(u,t,lift=0)=>[px+L*(u*sin(angle)+t*cos(angle)),py+L*(tilt*t+lift),pz+L*(u*cos(angle)-t*sin(angle))];
  const b=leaf(0,-.32),q=leaf(0,1,-.22),m=leaf(0,.32,.23),k=tint(c,.75+.5*ar());
  for(let s of [-1,1]){
   const l=leaf(s*.6,.49,-.036),r=leaf(s*.35,.285),p=leaf(s*.54,-.09);
   tri(b,p,m,k);tri(p,r,m,k);tri(r,l,m,k);tri(l,q,m,k)
  }
 }
 leafSpans.push([leafStart,pts.length/3])
}
function pineNeedles(x,y,z,w,c){
 const detailStart=pts.length/3;
 for(let j=0;j<14;j++){
  let a=j*2.4,d=w*(.5+.59*ar()),u=x+sin(a)*d,v=z+cos(a)*d,k=tint(c,.78+.43*ar());
  tri([x,y+w*.24,z],[u+w*.24*cos(a),y-.06*w,v-.24*w*sin(a)],[u,y+w*(ar()-.53)*.5,v],k)
 }
 trim.push([detailStart,pts.length/3]);
}
function lotusCrown(){
 for(let row=0;row<3;row++){
  const n=14-row*3,R=[1.05,.74,.36][row],d=[.78,.76,.76][row],h=[.61,.85,1.09][row];
  for(let j=0;j<n;j++){
   let a=(j+row*.47)*TAU/n;
   function p(t,k){
    let w=sin(PI*(.04+.959*t))**.65*(.45-row*.05),u=k*w,l=R+d*t+.13*sin(t*PI);
    return [u*cos(a)+l*sin(a),19+h*t*t+.21*sin(PI*t)+.134*k*k*sin(PI*t),-70-u*sin(a)+l*cos(a)]
   }
   for(let i=0;i<12;i++)for(let m=-4;m<4;m++){
    let u=i/12,v=(i+1)/12,k=m/4,l=(m+1)/4,c=m===-4||m===3?0xfadc83:mix(0xba5515,0xffcc63,u*.8+.1*row);
    quad(p(u,k),p(v,k),p(v,l),p(u,l),c)
   }
   stroke(Array.from({length:13},(_,i)=>p(i/12,0)),.012,light,5)
  }
 }
 band(0,18.89,-70,1.91,.061,gold,72);band(0,18.73,-70,2.34,.05,light,72)
}
function reliefDoor(s){
 const x=-s*1.59;
 for(let u of [-1,1])for(let v of [-1,1]){
  let dx=x+u*1.35,dy=2.68+v*2.32;
  stroke([[dx-.5*u,dy,.24],[dx,dy,.24],[dx,dy-.56*v,.24],[dx-.27*u,dy-.56*v,.24],[dx-.27*u,dy-.25*v,.24]],.038,gold,7)
 }
 for(let j=0;j<6;j++)for(let i=0;i<4;i++){
  let xx=-s*(.43+.77*i),yy=.53+.82*j;
  beam([xx,yy,.17],[xx,yy,.27],.095,0xda9345,.036,12)
 }
 beam([x,2.8,.18],[x,2.8,.29],.46,paint,.43,40);
 verticalRing(x,2.8,.29,.417,.026,light);
 rosette(x,2.8,.31,.39,light,12);
 verticalRing(x,2.49,.424,.255,.043,gold,38);
}

function pine(x,y,z,s,far=false){
 const lean=range(-.23,.23)*s;
 beam([x,y,z],[x+lean,y+s,z],.066*s,0x47382b,.013*s,5,false);
 for(let j=0;j<(far?3:5);j++){
  const a=range(0,6.28),f=far?.38+j*.226:.35+j*.142,rr=(1-f)*.43*s,xx=x+lean*f+rr*cos(a),zz=z+rr*sin(a);
  if(!far)beam([x+lean*(f-.15),y+s*(f-.15),z],[xx,y+s*f,zz],s*.032,tim,.012*s,5,false);
  const color=pick([0x264b42,0x365e4a,0x375847,0x29453a,0x456345]);
  rock(xx,y+s*f,zz,s*(.48-.31*f)*(far?1:.61),s*(.128-.037*f)*(far?1:.72),s*(.47-.29*f)*(far?1:.61),color,0,.21);
  pineNeedles(xx,y+s*f,zz,s*(.51-.28*f),color);
  if(!far)for(let k=0;k<9;k++){let a=k*2.4,r=s*(.28-.171*f),u=xx+cos(a)*r,v=zz+sin(a)*r;beam([xx,y+s*f,zz],[u,y+s*f-.03*s,v],s*.014,tim,s*.003,7,false);pineNeedles(u,y+s*f-.03*s,v,r*.88,color)}
 }
}
function maple(x,y,z,s){
 const b=[x+s*.05,y+s*.57,z];
 beam([x,y-.2,z],b,s*.072,0x433226,s*.039,20);
 for(let j=0;j<8;j++){
  const a=j*2.4,r=s*range(.12,.52),h=range(.58,1.09)*s,xx=x+cos(a)*r,zz=z+sin(a)*r;
  const ax=(x+xx)*.5,az=(z+zz)*.5;
  beam([x+.024*s,y+.31*s,z],[ax,y+h*.88,az],s*.037,0x4b3128,s*.02,11,false);
  beam([ax,y+h*.88,az],[xx,y+h,zz],s*.023,0x543429,.01*s,9,false);
  for(let k=0;k<8;k++){
   let t=range(0,6.28),l=range(.04,.205)*s;
   const u=xx+l*cos(t),v=zz+l*sin(t),yy=y+h+range(-.064,.058)*s;
   const w=s*range(.114,.232),thick=s*range(.064,.121);
   const autumn=pick([0xc64319,0x982e13,0xca571e,0xd8721e,0xb54217,0xe6862a]);
   rock(u,yy,v,w*.46,thick*.52,s*.064,autumn,1,.23);
   beam([xx,y+h,zz],[u,yy,v],s*.009,0x623629,.002*s,7,false);
   for(let q=0;q<3;q++){
    const a=q*2.095+t,u1=u+.57*w*cos(a),v1=v+.084*s*sin(a),y1=yy+thick*(ar()-.37);
    beam([u,yy,v],[u1,y1,v1],s*.0045,0x673921,.001*s,5,false);
    leaves(u1,y1,v1,s*.145,22,ar()<.63?autumn:0xee8022)
   }
  }
 }
}

function peak(x,y,z,r,h,k,far=false){
 const n=far?15:31,m=far?9:22,lean=range(-.33,.33)*r,lean2=range(-.29,.29)*r;
 let a0=range(0,10),base=Array.from({length:n},()=>range(.75,1.18));
 let prev,pc;
 for(let j=0;j<=m;j++){
  let t=j/m,row=[],colors=[];
  for(let i=0;i<n;i++){
   let a=TAU*i/n+a0;
   const f=(1.34-t*.96+sin(a*4+t*4)*.054+.037*cos(t*48+a*3))*base[i]*pow(1-t*.9995,.14);
   let level=t+range(-.034,.034)*(j===m?.6:1);
   if(j===m)level=1+range(-.015,.012);
   const ribs=1+.045*sin(a*15+t*2)+.034*sin(a*9+t*11);
   let px=x+lean*t+r*f*cos(a)*ribs,py=y+h*level,pz=z+lean2*t+r*.81*f*sin(a)*ribs;
   row.push([px,py,pz]);
   const wet=(t>.86&&i%3!==2);
   colors.push(tint(wet?mix(k,0x42654b,.55):k,range(.84,1.14)*(.62+.42*t)));
   if(!far&&j===m-1&&i%4===1&&rand()<.8){const mark=pts.length,prevTrim=trim.length;pine(px,py-1,pz,range(3.5,9),true);if(abs(px)<24 && pz>-81){pts.length=clr.length=norms.length=mark;trim.length=prevTrim}}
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
  const dx=range(-.4,.4),w=range(.09,.23),cc=pick([0xd3ece0,0x89bdb3,0xb0d7cb]);
  const stream=(t,q)=>[u+dx*t+q*(w+.37*t)+.081*sin(t*17+i),13-28*t,z+4*sqrt(t)+q*.076*cos(i)+.05*sin(q*4+t*17)];
  for(let j=0;j<22;j++)for(let q=-2;q<2;q++){
   const t=j/22,p=(j+1)/22,b=q/2,c=b+.5;
   quad(stream(t,b),stream(t,c),stream(p,c),stream(p,b),tint(cc,.92+.11*sin(i+q+j*.42)))
  }
 }
 flush('飞瀑',world,unlit,false);
 for(let i=0;i<170;i++){
  let x=range(-125,125),z=range(-161,89);
  rock(x,range(-13,-8),z,range(7,23),range(.55,2.1),range(5,18),0x8eada6,1,.154)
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

const cloudGLSL=skyMat.fragmentShader.slice(skyMat.fragmentShader.indexOf('float hash('),skyMat.fragmentShader.indexOf('void main()'));
const cloudUniforms={time:skyMat.uniforms.time,night:skyMat.uniforms.night};
function mist(){
 // One depth-tested layer for drifting valley mist. Solid stone always writes depth.
 const seedCenters=[],spans=[];
 for(let i=0;i<124;i++){
  let x=range(-230,230),z=range(-223,67),y=range(-8,-.6);
  if(i<69){x=(i%2?1:-1)*range(66,183);y=range(4,54);z=range(-215,27)}
  const opacity=range(.19,.52),w=range(42,130),height=range(7,21),ph=rand()*6;
  seedCenters.push(x,i<69?y*.74:y,z,ph);
  spans.push(w*.94,height*.86,opacity*(i<69?.66:1.08))
 }
 const base=new T.PlaneGeometry(1,1);
 const g=new T.InstancedBufferGeometry();g.index=base.index;
 g.setAttribute('position',base.attributes.position);
 g.setAttribute('uv',base.attributes.uv);
 g.setAttribute('origin',new T.InstancedBufferAttribute(new Float32Array(seedCenters),4));
 g.setAttribute('span',new T.InstancedBufferAttribute(new Float32Array(spans),3));
 g.instanceCount=seedCenters.length/4;
 const mat=new T.ShaderMaterial({uniforms:cloudUniforms,transparent:true,depthWrite:false,depthTest:true,
 vertexShader:`
 uniform float time;attribute vec4 origin;attribute vec3 span;
 varying vec2 st;varying float opacity;varying float phase;
 void main(){
  phase=origin.w; vec3 p=origin.xyz;
  p.x+=sin(phase+time*.019)*8.+sin(phase*3.+time*.042)*1.6;
  p.y+=.63*sin(phase*4.+time*.077);
  vec4 eye=modelViewMatrix*vec4(p,1.);
  opacity=span.z*smoothstep(5.,20.,-eye.z);
  eye.xy+=position.xy*span.xy; st=uv;
  gl_Position=projectionMatrix*eye;
 }`,
 fragmentShader:cloudGLSL+`
 uniform float night,time;varying vec2 st;varying float opacity,phase;
 void main(){
  vec2 p=st*2.-1.;
  float r=dot(p,p); if(r>=1.)discard;
  float d=noise(st*vec2(5.,2.)+vec2(phase*20.-time*.015,phase));
  float v=noise(st*vec2(11.,4.)+vec2(phase*4.-time*.030,phase*2.));
  float a=opacity*(1.-r)*(1.-r)*(.25+.70*d+.39*v);
  vec3 c=mix(vec3(.93,.83,.646),vec3(.093,.179,.28),night);
  gl_FragColor=vec4(c,a);
  #include <colorspace_fragment>
 }`});
 const veils=new T.Mesh(g,mat);veils.name='山岚';veils.frustumCulled=false;veils.renderOrder=-2;scene.add(veils);
 // The base is a continuous opaque surface. Distant peaks run below this level.
 const ocean=new T.Mesh(new T.PlaneGeometry(1260,1260,110,110),new T.ShaderMaterial({
 uniforms:cloudUniforms,
 vertexShader:cloudGLSL+`
 varying vec2 wp;varying float depth;uniform float time;
 void main(){
  vec3 p=position;
  wp=p.xy;
  p.z=3.5*noise(wp*.034+vec2(time*.006,1.))+.8*noise(wp*.078+time*.009);
  vec4 eye=modelViewMatrix*vec4(p,1.);
  depth=-eye.z;gl_Position=projectionMatrix*eye;
 }`,
 fragmentShader:cloudGLSL+`
 uniform float time,night;varying vec2 wp;varying float depth;
 void main(){
  vec2 q=wp*.042+vec2(time*.008,-time*.003);
  float height=.55*noise(q)+.26*noise(q*2.16)+.13*noise(q*4.2)+.06*noise(q*8.5);
  vec3 day=mix(vec3(.14,.265,.275),vec3(1.,.863,.637),smoothstep(.12,.9,height));
  vec3 blue=mix(vec3(.01,.026,.047),vec3(.184,.275,.455),height);
  vec3 c=mix(day,blue,night);
  c=mix(c,mix(vec3(.67,.654,.50),vec3(.019,.049,.103),night),smoothstep(45.,287.,depth));
  gl_FragColor=vec4(c,1.);
  #include <colorspace_fragment>
 }`}));
 ocean.renderOrder=70;ocean.rotation.x=-PI/2;ocean.position.y=-10;scene.add(ocean)
}
// Shared additive pass for the lanterns, rings and shrine glows.
const glows=[];
function bloom(x,y,z,r,c=0xffbc54){
 const sp={position:new V(x,y,z),size:r,visible:true,material:{color:col(c),opacity:.47}};
 glows.push(sp);return sp
}
let glowPos,glowTint;
function batchLights(){
 const quad=new T.PlaneGeometry(1,1);
 const g=new T.InstancedBufferGeometry();
 g.index=quad.index;g.setAttribute('position',quad.attributes.position);g.setAttribute('uv',quad.attributes.uv);
 const field=()=>new T.InstancedBufferAttribute(new Float32Array(glows.length*4),4).setUsage(T.DynamicDrawUsage);
 glowPos=field();glowTint=field();g.setAttribute('centerSize',glowPos);g.setAttribute('tintPower',glowTint);
 g.instanceCount=glows.length;
 const m=new T.ShaderMaterial({
  uniforms:{glowMap:{value:soft}},blending:T.AdditiveBlending,transparent:true,depthWrite:false,
  vertexShader:`attribute vec4 centerSize,tintPower; varying vec2 st;varying vec4 power;
  void main(){vec4 p=modelViewMatrix*vec4(centerSize.xyz,1.);p.xy+=position.xy*centerSize.w;
   st=uv;power=tintPower;gl_Position=projectionMatrix*p;}`,
  fragmentShader:`uniform sampler2D glowMap;varying vec2 st;varying vec4 power;
  void main(){gl_FragColor=power*texture2D(glowMap,st);
   #include <colorspace_fragment>
  }`
 });
 const lights=new T.Mesh(g,m);lights.name='檐灯辉光';lights.frustumCulled=false;lights.renderOrder=4;scene.add(lights)
}
function syncLights(){
 for(let i=0;i<glows.length;i++){
  const {position,size,visible,material}=glows[i],c=material.color;
  glowPos.setXYZW(i,position.x,position.y,position.z,visible?size:0);
  glowTint.setXYZW(i,c.r,c.g,c.b,material.opacity)
 }
 glowPos.needsUpdate=glowTint.needsUpdate=true
}
function lantern(x,y,z,s=1){
 beam([x,y+.57*s,z],[x,y+1.05*s,z],.022*s,tim,.022*s,4,false);
 for(let n=0;n<12;n++){
  const R=j=>s*(.265+.123*sin(j*PI/12)**.73);
  // Rings share their edge. The two wooden end caps close the shade.
  beam([x,y+(-.42+.07*n)*s,z],[x,y+(-.42+.07*(n+1))*s,z],R(n),n%2?0xc62c13:0xd83419,R(n+1),28,false);
 }
 for(let j=0;j<12;j++){
  const a=j*TAU/12;stroke(Array.from({length:9},(_,i)=>[x+s*(.276+.126*sin(i*PI/8)**.73)*sin(a),y+s*(-.42+.105*i),z+s*(.276+.126*sin(i*PI/8)**.73)*cos(a)]),.009*s,gold,4)
 }
 for(let j=0;j<9;j++)beam([x,y-.57*s,z],[x+.067*s*cos(j*2.4),y-1.09*s,z+.067*s*sin(j*2.4)],s*.009,0xc9431d,s*.014,5,false)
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
 const mainRoof=!lod||w<4.9;let n=mainRoof?max(17,ceil(w*3.25)):10,m=mainRoof?9:5;
 // Curved corner ridges and nested tile sweeps.
 for(let k=0;k<4;k++){
  let q=k*PI/2,A=k%2?d/2:w/2,B=k%2?w/2:d/2;
  function pt(a,b,drop=0){
   let dx=a*A*(1-.68*b),dz=B*(1-.68*b),
    ht=h*(.88*pow(max(0,b),1.62)+.12*b+.355*pow(abs(a),3.3)*pow(1-b,1.55));
   return [x+dx*cos(q)+dz*sin(q),y+ht+drop,z+dz*cos(q)-dx*sin(q)]
  }
  for(let i=0;i<n;i++){
   let a=-1+i*2/n,b=-1+(i+1)*2/n;
   for(let j=0;j<m;j++){
    const u=j/m,v=(j+1)/m;
    quad(pt(a,u),pt(b,u),pt(b,v),pt(a,v),tint(j===0?rim:roof,.84+ar()*.26))
   }
   quad(pt(a,0),pt(b,0),pt(b,0,-.15*h),pt(a,0,-.15*h),verm);
   beam(pt(a,0,.006),pt(b,0,.006),.029*h,gold,.029*h,5,false);
   const detailStart=pts.length/3;
   for(let j=0;j<m;j++)beam(pt(a,j/m,.017),pt(a,(j+1)/m,.017),.021*h,rim,.018*h,mainRoof?7:4,false);
   if(lod)trim.push([detailStart,pts.length/3]);
   if(mainRoof){
    let q1=pt(a,0,.017),q2=pt(a,-.028,.012);
    beam(q1,q2,h*.043,0x376666,h*.043,12);beam(q2,pt(a,-.04,.013),h*.026,gold,h*.016,9);
    beam(pt(a,.03,-h*.14),pt(a,.56,-h*.24),h*.045,tim,h*.049,6)
   }
  }
  for(let j=0;j<m;j++)beam(pt(1,j/m,.044*h),pt(1,(j+1)/m,.044*h),.05*h,gold,.047*h,6,false);
  let p=pt(1,0);beam(p,[x+(p[0]-x)*1.07,p[1]+.37*h,z+(p[2]-z)*1.07],.078*h,gold,.009*h,10);
  if(mainRoof){let [vx,vy,vz]=p;pole(vx,vy-.52*h,vz,.12*h,.19*h,gold,.067*h,14);pole(vx,vy-.73*h,vz,.012*h,.48*h,wood);box(vx,vy-.72*h,vz,.049*h,.25*h,.041*h,verm)}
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
 flush(seedname,world,std);
 peak(x,-26,(H+L)/2,half*1.13,25+y,0x435851)
 flush('台基岩 · '+seedname,world,flat,false);
}
const postOrigins=new Set();
function rail(a,b,count,bright=false){
 const w=bright?verm:0x716451,up=(p,h)=>[p[0],p[1]+h,p[2]],lerp=(j)=>a.map((v,i)=>v+(b[i]-v)*j/count);
 for(let i=0;i<=count;i++){
  let [x,y,z]=lerp(i);
  const origin=[x,y,z].map(n=>Math.round(n*1000)).join('/');
  if(!postOrigins.has(origin)){
  postOrigins.add(origin);
  box(x,y+.5,z,.32,1.19,.32,w);
  box(x,y+.15,z,.45,.29,.45,rockgrey);
  box(x,y+1.106,z,.44,.141,.44,bright?gold:slab)
  pole(x,y+1.18,z,.18,.21,bright?tim:rockgrey,.105,16);
  band(x,y+1.27,z,.149,.027,bright?light:slab,14);
  pole(x,y+1.38,z,.114,.135,bright?gold:slab,.018,14);
  for(let v of [.29,.81])box(x,y+v,z,.363,.044,.363,bright?gold:slab);
  }
  if(i<count){
   const R=(j,h)=>up(lerp(i+j),h);
   stroke([R(.06,.64),R(.5,.86),R(.94,.64),R(.5,.436)],.042,bright?gold:slab,6,true);
   beam(R(.5,.38),R(.5,.93),.051,bright?gold:slab,.051,8);
  }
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
 for(let j of [-1,1]){
  box(x,y+1.65*s,z+j*.316*s,.61*s,.034*s,.03*s,tim);
  box(x+j*.316*s,y+1.65*s,z,.03*s,.034*s,.61*s,tim);
  for(let m of [-1,1]){box(x+.117*s*m,y+1.65*s,z+j*.32*s,.028*s,.63*s,.028*s,tim);box(x+j*.32*s,y+1.65*s,z+.117*s*m,.028*s,.63*s,.028*s,tim)}
 }
 box(x,y+2*s,z,1.07*s,.11*s,1.07*s,rim);
 pole(x,y+2.04*s,z,.72*s,.34*s,roof,.12*s,4);pole(x,y+2.36*s,z,.142*s,.196*s,gold,.042*s,6);
 bloom(x,y+1.67*s,z,s*2.08)
}
function gate(x,y,z,d){
 for(let s of [-1,1]){
  for(let j of [-1,1]){
   const xx=x+s*3.47,zz=z+j*1.3;
   contacts.push([xx,zz,.82]);drumBase(xx,y,zz,1.32);pole(xx,y+.55,zz,.395,6.8,verm,.344,44);bracket(xx,y+6.35,zz,1.62);
   for(let a of [.78,1.04,5.26,5.39,6.22])band(xx,y+a,zz,.398,.024,gold,32);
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
 for(let u of [-1,1]){
  rosette(2.32*u,y+5.77,z+1.615,.38,light);
  for(let j=0;j<6;j++){let dx=(.32+j*.59)*u;box(dx,y+6.09,z+1.57,.03,.49,.04,gold);rosette(dx,y+6.1,z+1.59,.163)}
 }
 flush('山门 · '+z,world,std);
 if(d){
  for(let s of [-1,1]){
   let leaf=new T.Group();leaf.name='山门扉 '+s;leaf.position.set(s*3.18,y,z);world.add(leaf);
   box(-s*1.59,2.68,0,3.18,5.45,.32,verm);
   reliefDoor(s);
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
  drumBase(xx,y,z,.72);pole(xx,y+.26,z,.186,3.13,red,.177,36);bracket(xx,y+3.23,z,1.05);
  for(let h of [.55,.68,2.56,2.71])band(xx,y+h,z,.18,.022,0xe3af62,28);
  box(xx,y+3.23,z,.76,.244,1.15,paint);
  for(let h of [.41,2.9])pole(xx,y+h,z,.217,.128,gold);
  beam([xx,y+2.62,z],[x+side*.65,y+3.39,z],.099,tim)
  lantern(x+side*1.62,y+2.12,z+.29,.48)
 }
 box(x,y+3.47,z,3.68,.33,.56,verm);eaves(x,y+3.97,z,4.58,2.62,1.08,true);
 for(let a=-2;a<3;a++)rosette(x+a*.44,y+3.48,z+.294,.146,light,10);
 for(let r of [1.34,1.5,1.71])band(x,y+.115,z,r,.013,gold,64);
 beam([x,y+3.6,z],[x,y+2.6,z],.086,tim);
 pole(x,y+.025,z,1.8,.09,0xae8d5a,1.8,24);
 flush('钟亭'+(i+1),world,std);
 const g=new T.Group();g.name=q.name;g.position.set(x,y+2.91,z);world.add(g);
 dressBell(g);bellGroup.push(g);
 // Preserve the canopy layout when replacing the old procedural studs.
 for(let j=0;j<504;j++)rand()
 contacts.push([x,z,1.11]);for(let u of [-1,1])contacts.push([x+u*1.35,z,.36]);
 const pl=bloom(x,y+1.46,z+.74,1.65);
 lightSpots.push(pl)
}
const cuts=new Map();
// Share source arrays with the editable master. Cull each grove independently.
// Index-only levels baked with meshoptimizer. All levels share material data.
const lodTargets=[],leafSpans=[];
let qualityMode=0,tiers=[0,0,0];
function indexedView(source,index){
 const g=new T.BufferGeometry();
 for(const [name,a] of Object.entries(source.attributes))g.setAttribute(name,a);
 if(!source.boundingSphere)source.computeBoundingSphere();
 g.boundingSphere=source.boundingSphere;g.setIndex(index);
 return g
}
function registerLOD(o,mid,far,d1,d2){
 const g=o.geometry;
 const center=g.boundingSphere.center.clone().applyMatrix4(o.matrixWorld);
 lodTargets.push({o,center,levels:[g,mid,far],d1,d2,now:-1})
}
function treeViews(mesh,start,end){
 const mid=[],far=[];
 let i=start;
 for(const [a,b] of leafSpans){
  if(a<start||a>=end)continue;
  // Branches and core volumes stay at full resolution. Only lobes coalesce.
  for(;i<a;i++){mid.push(i-start);far.push(i-start)}
  for(;i<b;i+=24){
   const v=i-start;
   mid.push(v,v+1,v+7,v,v+7,v+10,v+12,v+13,v+19,v+12,v+19,v+22);
   far.push(v,v+7,v+10,v+12,v+19,v+22)
  }
 }
 for(;i<end;i++){mid.push(i-start);far.push(i-start)}
 registerLOD(mesh,indexedView(mesh.geometry,mid),indexedView(mesh.geometry,far),14,28)
}
async function prepareLOD(){
 const source=window.LOD_INDEX;delete window.LOD_INDEX;
 await MeshoptDecoder.ready;
 scene.updateMatrixWorld(true);
 const cache=new Map();
 scene.traverse(o=>{
  const ref=source[o.name];
  if(!o.isMesh||!ref)return;
  const g=o.geometry;
  if(ref.vertices!==g.attributes.position.count)throw Error('LOD source mismatch '+o.name);
  const indices=ref.levels.map(({n,bytes},k)=>{
   const key=o.name+'-'+k;
   if(!cache.has(key)){
    const ix=new Uint32Array(n);
    MeshoptDecoder.decodeIndexBuffer(new Uint8Array(ix.buffer),n,4,new Uint8Array(from64(bytes)));
    if(!ix.every(i=>i<ref.vertices))throw Error('LOD index out of bounds');
    cache.set(key,new T.BufferAttribute(ref.vertices<65535?new Uint16Array(ix):ix,1))
   }
   return indexedView(g,cache.get(key))
  });
  let a=9,b=21;
  if(/^(明金|旧金|暖石金|云母石|黛铜)/.test(o.name)){
   o.renderOrder=4;a=52;b=148;
   if(o.name.startsWith('明金'))b=210
  }else if(/^钟亭/.test(o.name)){a=19;b=40}
  else if(o.name.startsWith('山门')){a=17;b=42}
  else if(o.name.startsWith('石栏')){a=23;b=47}
  else if(o.name==='飞瀑'){a=0;b=0}
  registerLOD(o,...indices,a,b)
 })
}
let screenBias=1;
function selectLOD(){
 const bias=screenBias=qualityMode===2?0:Math.tan(camera.fov*PI/360)/.531709*(qualityMode===1?1.32:1.15);
 tiers[0]=tiers[1]=tiers[2]=0;
 for(const a of lodTargets){
  const d=a.center.distanceTo(camera.position)*bias;
  // Use a 12% dead band to avoid oscillating at a boundary.
  let lvl=d>a.d2*(a.now===2?.94:1.06)?2:d>a.d1*(a.now>=1?.94:1.06)?1:0;
  if(qualityMode===2)lvl=0;
  if(lvl!==a.now){a.o.geometry=a.levels[lvl];a.now=lvl}
  tiers[lvl]++
 }
}
export function performanceMode(mode){
 qualityMode=mode;
 const shadows=mode===2;
 for(const o of tiledOriginals)o.visible=shadows;
 for(const b of tileBatches)b.visible=!shadows;
 renderer.shadowMap.enabled=shadows;
 renderer.shadowMap.needsUpdate=shadows;
}
export function levels(){return tiers.slice()}

// Tile static geometry once. Each material needs a single list of visible triangles.
// Only the index changes, and only when a cell enters or leaves the view.
const tiledOriginals=[],tileBatches=[],tileLists=[];
const frustum=new T.Frustum(),viewProjection=new T.Matrix4();
function partitionStone(){
 const groups=new Map();
 for(const o of world.children){
  if(!o.isMesh||!/^(远岫 ·|近山 ·|侧岭 ·|石佛崖座|山寺群|近松$|腾云石阶与木桥$)/.test(o.name))continue;
  if(o.geometry.index||o.position.lengthSq()||o.scale.x!==1)throw Error('Expected static positions '+o.name);
  const id=o.material.uuid+':'+o.castShadow;
  if(!groups.has(id))groups.set(id,[]);
  groups.get(id).push(o);o.visible=false;tiledOriginals.push(o)
 }
 for(const group of groups.values()){
  const {material,castShadow}=group[0];
  const geometries=group.map(o=>o.geometry);
  const g=geometries.length===1?geometries[0]:mergeGeometries(geometries,false);
  const p=g.attributes.position.array,table=new Map(),grow=new V();
  let offset=0;
  for(const o of group){
   const size=o.name.startsWith('远岫')?90:o.name==='腾云石阶与木桥'?16:material.isMeshStandardMaterial?33:22;
   const end=offset+o.geometry.attributes.position.count,details=detailSpans.get(o)||[];let di=0;
   for(let j=offset;j<end;j+=3){
    const i=3*j;
    if(max(p[i+1],p[i+4],p[i+7])< -10.05)continue;
    while(di<details.length&&j-offset>=details[di][1])di++;
    const detail=di<details.length&&j-offset>=details[di][0];
    const grid=(detail?104857600:0)+size*1048576+floor((p[i]+p[i+3]+p[i+6])/(3*size))*4096+floor((p[i+2]+p[i+5]+p[i+8])/(3*size))*32+floor((p[i+1]+p[i+4]+p[i+7])/(3*size));
    let cell=table.get(grid);
    if(!cell){cell={offset:-1,detail,box:new T.Box3(),indices:[],visible:null};table.set(grid,cell)}
    cell.indices.push(j,j+1,j+2);
    for(let k=i;k<i+9;k+=3)cell.box.expandByPoint(grow.fromArray(p,k))
   }
   // Keep full mesh export views on the shared buffers.
   if(g!==o.geometry)for(const [k,attr] of Object.entries(g.attributes)){
    const a=attr.itemSize;
    o.geometry.setAttribute(k,new T.BufferAttribute(attr.array.subarray(a*offset,a*end),a,attr.normalized))
   }
   offset=end
  }
  const cells=Array.from(table.values());
  let n=0;for(const cell of cells){cell.indices=new Uint32Array(cell.indices);n+=cell.indices.length}
  const idx=new T.BufferAttribute(new Uint32Array(n),1).setUsage(T.DynamicDrawUsage);
  const geo=indexedView(g,idx),b=new T.Mesh(geo,material);b.frustumCulled=false;
  b.name='山境分区';b.castShadow=castShadow;b.receiveShadow=castShadow;
  b.renderOrder=castShadow?0:material.isMeshStandardMaterial?8:10;
  scene.add(b);tileBatches.push(b);tileLists.push({cells,geo,idx})
 }
}
function visibleCells(){
 if(qualityMode===2)return;
 frustum.setFromProjectionMatrix(viewProjection.multiplyMatrices(camera.projectionMatrix,camera.matrixWorldInverse));
 for(const {cells,geo,idx} of tileLists){
  let dirty=false;
  for(const c of cells){
   const on=frustum.intersectsBox(c.box)&&(!c.detail||c.box.distanceToPoint(camera.position)*screenBias<(c.visible?84:71));
   if(on!==c.visible){c.visible=on;if(!on)c.offset=-1;dirty=true}
  }
  if(!dirty)continue;
  // Preserve the exact triangle order. Existing runs with the same offset
  // are already resident. A shrinking tail only changes the draw count.
  let n=0,begin=-1,end=0;
  for(const c of cells)if(c.visible){
   if(c.offset!==n){
    if(begin<0)begin=n;
    idx.array.set(c.indices,n);c.offset=n;end=n+c.indices.length
   }
   n+=c.indices.length
  }
  if(begin>=0){
   idx.clearUpdateRanges();idx.addUpdateRange(begin,end-begin);idx.needsUpdate=true
  }
  geo.setDrawRange(0,n)
 }
}
function cachedNormals(g,name,cache){
 const p=g.attributes.position,entry=cache[name];
 if(!entry||p.count!==entry.count||!entry.samples.every((v,i)=>abs(p.getX(i*4093)-v)<.0001))throw Error('Normals mismatch '+name);
 const oct=new Int8Array(entry.count*4),dst=new Float32Array(entry.count*3);
 MeshoptDecoder.decodeVertexBuffer(new Uint8Array(oct.buffer),entry.count,4,new Uint8Array(from64(entry.bytes)),'OCTAHEDRAL');
 for(let i=0;i<p.count;i++)for(let k=0;k<3;k++)dst[i*3+k]=oct[4*i+k]/127;
 g.setAttribute('normal',new T.BufferAttribute(dst,3))
}
function tangents(g){
 const ids=new Uint32Array(g.attributes.position.count);for(let j=0;j<ids.length;j++)ids[j]=j;
 g.setIndex(new T.BufferAttribute(ids,1));g.computeTangents();g.setIndex(null)
}

function partitionViews(){
 detailSpans.clear();
 for(const [name,limits] of cuts){
  const source=world.getObjectByName(name);
  if(!source||source.geometry.index)throw Error('Invalid sector '+name);
  source.visible=false;
  let start=0;
  for(const end of limits){
   const geo=new T.BufferGeometry();
   for(const [key,attr] of Object.entries(source.geometry.attributes)){
    const size=attr.itemSize;
    geo.setAttribute(key,new T.BufferAttribute(attr.array.subarray(start*size,end*size),size,attr.normalized))
   }
   geo.computeBoundingSphere();
   const mesh=new T.Mesh(geo,source.material);
   mesh.castShadow=source.castShadow;mesh.receiveShadow=source.receiveShadow;mesh.name=name+' · 林区';scene.add(mesh);
   treeViews(mesh,start,end);
   start=end
  }
  if(start!==source.geometry.attributes.position.count)throw Error('Missing vertices in '+name)
 }
 // Blender uses a sculpted cloud base. Runtime uses the animated sea instead.
 world.getObjectByName('云海底层').visible=false;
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
 const crowns=[];cuts.set('山枫',crowns);
 for(let [x,y,z,s] of [[-10,5.3,47,10],[10,5.2,42,11],[14,3.4,32,9],[-18,8,4,13],[-13,8,-9,8],[17,7,-6,10],[15,14,-29,11],[-15,15,-37,9],[-13,17,-70,12],[15,17,-68,10]]){
  contacts.push([x,z,1.05]);rock(x,y-3.3,z,4.9,3.83,4.91,rockgrey,1,.16);maple(x,y,z,s);crowns.push(pts.length/3)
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
 lotusCrown();
 pole(0,19.025,-70,1.17,.16,0xf2b343,1.22,26);const lotus=flush('金莲',world,std);lotus.geometry.translate(0,-18.6,70);lotus.position.set(0,18.6,-70);petals=lotus
 contacts.push([0,-70,1.87]);lightSpots.push(bloom(0,19.59,-70,3.1));
}
const cloth=new T.MeshLambertMaterial({side:T.DoubleSide,vertexColors:true});
cloth.onBeforeCompile=shader=>{
 shader.uniforms.breeze=skyMat.uniforms.time;
 shader.vertexShader='uniform float breeze;\n'+shader.vertexShader.replace('#include <begin_vertex>',`
  vec3 transformed=position;
  float u=1.-uv.y,t=breeze,ix=24.*uv.x;
  float phase=t*2.8-sign(modelMatrix[3].x)*u*5.2+ix*.0475+modelMatrix[3].z;
  transformed.z=.38+.29*u+(.34*sin(phase)+.11*cos(phase*1.8)+.046*sin(ix*.81+u*7.+t))*u;
  transformed.x+=u*u*(.37+.36*sin(t*2.+u*1.3));`)
};
function banner(x,y,z,w,h,sign){
 const geo=new T.PlaneGeometry(w,h,24,72);let a=geo.attributes.position;let c=[];
 for(let i=0;i<a.count;i++){
  let line=floor(i/25)/2,u=i%25/2,v=abs(u-6)+abs(line-14);
  const outline=(line===2||line===33||u===1||u===11||abs(v-4)<.52||v===1||abs(abs(u-6)+abs(line-28)-2)<.35||(u===6&&line>=20&&line<=27));
  c.push(...col(outline?0xffb342:0xb92d17).toArray())
 }
 geo.setAttribute('color',new T.Float32BufferAttribute(c,3));
 geo.computeBoundingSphere();geo.boundingSphere.radius+=1.6;
 let m=new T.Mesh(geo,cloth);m.position.set(x,y-h/2,z);flags.push([m,sign]);scene.add(m)
}

function from64(enc){const bin=atob(enc),a=new Uint8Array(bin.length);for(let i=0;i<bin.length;i++)a[i]=bin.charCodeAt(i);return a.buffer}
async function buddha(){
 const gltf=await new GLTFLoader().parseAsync(from64(STATUE),'');
 const group=new T.Group();group.name='山中坐像';group.position.set(0,18.2,-148);group.scale.setScalar(5.03);
 gltf.scene.updateMatrixWorld(true);
 const batches=new Map();
 gltf.scene.traverse(o=>{if(!o.isMesh)return;
 const g=o.geometry.clone();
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
  if(/金/.test(m.name)){gilt.push([mat,m.name.includes('明金')?.39:m.name.includes('面')?.20:.115]);mat.emissive.set(0xffaa47);mat.emissiveIntensity=0}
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
const flock=new T.Group(),wings=[];
function birds(){
 for(let i=0;i<14;i++){
  const b=new T.Group(),f=range(.53,1.16);b.scale.setScalar(f);b.position.set(i*3.11,range(-2.7,2.1)+cos(i)*1.7,-abs(i-6.5)*1.81);
  for(let s of [-1,1]){
   const length=1.82;
   for(let j=0;j<15;j++){
    const q=(a,w)=>{const f=.26*(1-a)**.65+.043;return [.18*a+.19*a*a+f*w,.55*sin(a*PI*.69)+.073*(1-w*w),s*length*a]};
    for(let u=-2;u<2;u++)quad(q(j/15,u*.5),q((j+1)/15,u*.5),q((j+1)/15,(u+1)*.5),q(j/15,(u+1)*.5),u<0?0x293941:0x445453)
   }
   for(let k=0;k<6;k++){
    let a=k/6;
    tri([.14,.48,s*1.29],[.34+.32*a,.49-.15*a,s*(1.93-.62*a)],[.47,.45,s*1.11],0x253b39)
   }
   beam([-.59,.016,0],[.42,.012,0],.053,0x34463f,.119,10);
   beam([.42,.012,0],[.82,.079,.16*s],.11,0x384245,.032,8);
   flush('飞羽',b,flat,false)
  }
  flock.add(b)
 }
 for(let side=0;side<2;side++){
  const m=flock.children[0].children[side];
  const batch=new T.InstancedMesh(m.geometry,m.material,flock.children.length);batch.frustumCulled=false;
  batch.instanceMatrix.setUsage(T.DynamicDrawUsage);wings.push(batch);scene.add(batch)
 }
}

// Three optional wish lamps in the side courts.
export const wishes=[
 {name:'归舟',x:5.35,z:39.6,verse:'一灯照水，渡舟归岸。'},
 {name:'听雨',x:-11.6,z:-2.2,verse:'山雨过松，静听茶沸。'},
 {name:'长明',x:10.8,z:-33.6,verse:'留一盏光，照后来人。'}
];
const holders=[],motes=[],lights=[],gilt=[],plaques=[];
let moon=0,lanternReady;
export function wishStands(){
 for(const w of wishes){
  const {x,z,name}=w,y=terrain(z);
  pole(x,y,z,.67,.2,rockgrey,.63,32);pole(x,y+.17,z,.54,.16,gold,.45,32);
  pole(x,y+.33,z,.38,.69,paint,.27,32);pole(x,y+.96,z,.53,.16,wood,.62,32);
  pole(x,y+1.12,z,.61,.057,gold,.58,32);
  for(let i of [-1,1]){
   pole(x+.49*i,y+.97,z,.06,1.82,gold,.046,32);
   beam([x+.48*i,y+2.57,z],[x+.85*i,y+2.99,z],.056,light,.03,16)
  }
  box(x,y+2.79,z,1.55,.13,.33,verm);box(x,y+2.89,z,1.72,.06,.36,gold);
  for(const [level,r] of [[.12,.653],[.23,.53],[.37,.38],[.92,.31],[1.115,.608]])band(x,y+level,z,r,.023,gold,42,7);
  for(let i=0;i<20;i++){
   const a=i*TAU/20;
   beam([x+.379*sin(a),y+.36,z+.379*cos(a)],[x+.288*sin(a),y+.95,z+.288*cos(a)],.026,i%2?gold:rim,.012,8,false)
  }
  for(let side of [-1,1]){
   for(let y0 of [1.22,1.31,2.48,2.56])band(x+side*.49,y+y0,z,.062,.017,paint,24,6);
   stroke(Array.from({length:12},(_,i)=>[x+side*(.52+i*.036),y+2.91+.16*(i/11)**2,z]),.036,gold,10)
  }
  for(let j=-3;j<=3;j++)rosette(x+j*.222,y+2.805,z+.166,j?.071:.114,light,8);
  flush('愿灯座 · '+name,world,std);
  const holder=new T.Group();holder.position.set(x,y+2,z);scene.add(holder);
  // Curved silk, turned wood collars, gilded wire and open diamond tracery.
  const silk=(a,t,dr=0)=>{
   let r=.274+.115*(1-t*t)+dr;
   return [r*sin(a),t*.39,r*cos(a)]
  };
  for(let j=0;j<48;j++){
   const a=j*TAU/48,b=(j+1)*TAU/48;
   for(let i=-10;i<10;i++){
    let u=i/10,v=(i+1)/10;
    let shade=t=>mix(0xffea99,0xf16b18,t*t*.92+.05*(j%2));
    quad(silk(a,u),silk(b,u),silk(b,v),silk(a,v),shade(u),shade(u),shade(v),shade(v))
   }
   if(j%4===0){
    stroke(Array.from({length:19},(_,i)=>silk(a,i/9-1,.005)),.0068,0xbe5617,7);
    for(let d of [-1,1])for(let e of [-1,1])
     stroke(Array.from({length:8},(_,i)=>silk(a+e*.262*i/7,d*.48*(1-i/7),.007)),.0065,0xd2581c,6);
    beam(silk(a,0),silk(a,0,.023),.029,0x9d3014,.014,14)
   }
  }
  for(let t of [-.7,-.62,.62,.7])band(0,t*.39,0,.28+.115*(1-t*t),.005,0xf48a29,48,5);
  for(let d of [-1,1]){
   pole(0,d*.396-.038,0,.3,.076,0x9f2813,.3,40);
   for(let h of [.36,.428])band(0,d*h,0,.3,.011,light,48,7);
   pole(0,.45*d-.021,0,.22,.042,0x703326,.22,32)
  }
  pole(0,-.54,0,.034,.087,0xf3b133,.024,18);
  band(0,-.555,0,.037,.016,0xa3311c,28,6);
  for(let j=0;j<18;j++){
   let a=j*TAU/18;beam([.026*cos(a),-.55,.026*sin(a)],[.056*cos(a),-.762+.015*sin(a*3),.056*sin(a)],.008,j%3?0xe54213:0xff8420,.011,6)
  }
  flush('愿灯 · '+name,holder,unlit,false);
  const glow=bloom(x,y+2,z,3.8,0xffce57);
  holders.push([holder,glow,y]);contacts.push([x,z,.89])
 }
 // One shared instanced mesh for the distant lanterns.
 const lamp=new T.CylinderGeometry(.46,.35,1.12,20,6,false);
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
 // Both draw programs first become visible at the third wish. Compile them
 // while stone textures and the rest of the level are being prepared.
 lanternReady=Promise.all([many,sparks].map(obj=>renderer.compileAsync(obj,camera,scene)));
 // Prime the buffers and vertex layouts in the existing initial menu pass.
 // Both batches bypass CPU culling. Behind the camera and outside the far
 // plane they submit the real geometry without painting any visible pixel.
 let firstPass=true;
 return (t,dt,mask,night)=>{
  for(let i=0;i<3;i++){
   const [m,g,y]=holders[i];m.visible=g.visible=!(mask&(1<<i));
   m.position.y=g.position.y=y+1.96+.072*sin(t*2+i);m.rotation.y=t*.53;g.material.opacity=.6+.17*cos(t*2+i)
  }
  sparks.visible=many.visible=mask===7||firstPass;
  if(firstPass||many.position.z){
   sparks.position.z=many.position.z=firstPass?2048:0;
   firstPass=false
  }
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
   moon+=diff*(1-Math.exp(-dt*1.35));skyMat.uniforms.night.value=moon;
   scene.fog.color.copy(dayFog).lerp(lateFog,moon);
   for(const [m,power] of gilt)m.emissiveIntensity=power*moon;
   sun.color.copy(daylight).lerp(moonlight,moon);sun.intensity=2.19-1.11*moon;
   hemi.intensity=1.42-.84*moon;hemi.color.copy(cream).lerp(blue,moon);
   glowLight.intensity=1.07+.27*moon;
   glowLight.color.copy(rimSun).lerp(rimMoon,moon);
   scene.fog.density=.00266+moon*.00041;
   for(const sp of lights)sp.material.opacity=.47+moon*.43
  }
 }
}
const dayFog=col(0xe6d5af),lateFog=col(0x233954),daylight=col(0xffe1ac),moonlight=col(0x91beee),cream=col(0xfff3dd),blue=col(0x8cb3ee),rimSun=col(0xffb574),rimMoon=col(0x99cbff);

let petals,festivities,dust,gateAmount=0,gateChanged=0;
export const blockers=contacts;
// Poly Haven CC0. Preserve linear normal and ARM data, use sRGB only for albedo.
async function naturalStone(){
 const files=window.STONE_MAPS;delete window.STONE_MAPS;
 await MeshoptDecoder.ready;
 const cache=window.LOD_INDEX.rockCache;delete window.LOD_INDEX.rockCache;
 const loader=new T.TextureLoader();
 const mats=await Promise.all(['rock_face_03','stone_tiles_02'].map(async(key,i)=>{
  const [map,normalMap,arm]=await Promise.all(['diff','nor_gl','arm'].map(async type=>{
   const tex=await loader.loadAsync('data:image/jpeg;base64,'+files[key+'_'+type]);
   tex.name=key+'_'+type;tex.wrapS=tex.wrapT=T.RepeatWrapping;
   tex.anisotropy=Math.min(renderer.capabilities.getMaxAnisotropy(),4);
   if(type==='diff')tex.colorSpace=T.SRGBColorSpace;
   return tex
  }));
  const k=i?.56:.84;
  return new T.MeshStandardMaterial({name:i?'青石铺地':'岩壁石理',map,normalMap,normalScale:new T.Vector2(k,k),
   aoMap:arm,metalnessMap:arm,roughnessMap:arm,roughness:1,metalness:0,aoMapIntensity:.5,vertexColors:true,side:T.DoubleSide})
 }));
 function applyStone(o,index){
  const g=o.geometry,{position:p,normal:n,color:c}=g.attributes;
  const uv=new Float32Array(p.count*2),size=index?6.4:15.2;
  // Choose a single dominant projection per triangle to avoid folded UVs at cliffs.
  for(let j=0;j<p.count;j+=3){
   const ax=abs(n.getX(j)),ay=abs(n.getY(j)),az=abs(n.getZ(j)),hor=ay>max(ax,az);
   for(let i=j;i<j+3;i++){
    const x=p.getX(i),y=p.getY(i),z=p.getZ(i);
    uv[i*2]=(hor||az>=ax?x:z)/size;uv[i*2+1]=(hor?-z:y)/size;
    const r=c.getX(i),b=c.getZ(i),v=c.getY(i);
    if(index)c.setXYZ(i,min(1,r*2.72),min(1,v*2.91),min(1,b*3.23));
    else c.setXYZ(i,min(1,r*3.3),min(1,v*5.85),min(1,b*8.7))
   }
  }
  g.setAttribute('uv',new T.BufferAttribute(uv,2));
  if(!index)cachedNormals(g,o.name,cache);
  else tangents(g);
  if(location.hash==='#export')for(const a of Object.values(g.attributes))if(!a.array.every(Number.isFinite))throw Error('Invalid vertex data in '+o.name);
  o.material=mats[index]
 }
 world.traverse(o=>{
  if(!o.isMesh)return;
  // glTF 2.0 vertex colours are normalized. Highlights come from lighting.
  const rgba=o.geometry.attributes.color?.array;
  if(rgba)for(let j=0;j<rgba.length;j++)rgba[j]=clamp(rgba[j]);
  if(/^(近山 ·|侧岭 ·|石佛崖座|台基岩 ·)/.test(o.name))applyStone(o,0);
  if(/^(渡云台|听松院|照心阶|望佛台)$/.test(o.name))applyStone(o,1)
 })
}
export async function build(){
 const statue=buddha();mountains();mist();temple();const cast=bellBodies();dust=fireflies();birds();festivities=wishStands();
 await Promise.all([statue,cast]);await naturalStone();partitionViews();partitionStone();await prepareLOD();batchLights();await lanternReady;renderer.shadowMap.needsUpdate=true;
 for(let q of spots){
  const g=new T.RingGeometry(.988,1.014,64);const a=new T.Mesh(g,new T.MeshBasicMaterial({color:0xffdd94,side:T.DoubleSide,transparent:true,depthWrite:false}));a.rotation.x=-PI/2;a.position.set(q.x,terrain(q.z)+.15,q.z);scene.add(a);pulses.push(a)
 }
}
let frameTime=0;
export function frame(t,dt,rank,ringTime,mask=0,night=false){
 frameTime=t;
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
 skyMat.uniforms.time.value=t;skyMat.uniforms.progress.value=rank/4;
}
function animateScenery(t){
 sky.position.copy(camera.position);dust(t);

 for(let i=0;i<flock.children.length;i++){
  const b=flock.children[i];b.children[0].rotation.x=sin(3.5*t+i*1.72)*.27;b.children[1].rotation.x=-b.children[0].rotation.x
 }
 flock.position.set(104-(t*3.9%245),49+7.2*sin(t*.142),-101+6*cos(t*.13));
 flock.updateMatrixWorld(true);
 for(let j=0;j<2;j++){
  const wing=wings[j];
  for(let i=0;i<flock.children.length;i++)wing.setMatrixAt(i,flock.children[i].children[j].matrixWorld);
  wing.instanceMatrix.needsUpdate=true
 }
}
export function doorway(){return gateAmount}
export function render(){animateScenery(frameTime);syncLights();selectLOD();visibleCells();renderer.render(scene,camera)}
export async function exportLevel(){
 const saveLevels=lodTargets.map(a=>a.o.geometry);
 for(const a of lodTargets)a.o.geometry=a.levels[0];
 const snapshot=world.clone();
 for(const [m] of holders){let copy=m.clone();copy.visible=true;copy.name='愿灯';snapshot.add(copy)}
 lodTargets.forEach((a,i)=>a.o.geometry=saveLevels[i]);
 for(const name of [...cuts.keys(),...tiledOriginals.map(o=>o.name),'云海底层'])snapshot.getObjectByName(name).visible=true;
 for(const [m,sign] of flags){
  const q=m.clone(),g=q.geometry=m.geometry.clone(),p=g.attributes.position,t=frameTime;
  for(let i=0;i<p.count;i++){
   const u=floor(i/25)/72,a=t*2.8-sign*u*5.2+i%25*.0475+m.position.z;
   p.array[i*3+2]=.38+.29*u+(.34*sin(a)+.11*cos(a*1.8)+.046*sin(i%25*.81+u*7+t))*u;
   p.array[i*3]+=u*u*(.37+.36*sin(t*2+u*1.3))
  }
  q.name='经幡';snapshot.add(q)
 }
 for(const q of plaques){let m=q.clone();m.name='山门匾额';snapshot.add(m)}
 const mats=new Map();
 snapshot.traverse(o=>{
  if(!o.isMesh)return;
  const m=o.material;
  if(m.name==='岩壁石理'){
   const g=o.geometry=o.geometry.clone();g.deleteAttribute('normal');g.computeVertexNormals();toCreasedNormals(g,PI*.37);tangents(g)
  }
  if(m.isMeshLambertMaterial){
   if(!mats.has(m))mats.set(m,new T.MeshStandardMaterial({color:m.color,roughness:.93,metalness:0,side:m.side,vertexColors:true,name:'岩彩'}));
   o.material=mats.get(m);
  }else if(m.emissive&&m.emissiveIntensity===0){
   const baked=m.clone();baked.emissive.set(0x000000);baked.emissiveIntensity=1;o.material=baked
  }
 });
 snapshot.updateMatrixWorld(true);
 const glb=await new GLTFExporter().parseAsync(snapshot,{binary:true,onlyVisible:true,trs:false,maxTextureSize:1024});
 const a=document.createElement('a');a.download='云钟山境-可编辑全景.glb';a.href=URL.createObjectURL(new Blob([glb],{type:'model/gltf-binary'}));a.click();setTimeout(()=>URL.revokeObjectURL(a.href),30000);return glb.byteLength
}
