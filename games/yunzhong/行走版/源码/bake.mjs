// Bake only index lists. The high resolution geometry and materials remain intact.
import {MeshoptSimplifier as S, MeshoptEncoder as E} from '../构建工具/meshoptimizer/index.js';
import fs from 'node:fs';
import path from 'node:path';
import {fileURLToPath} from 'node:url';
const dir=path.dirname(fileURLToPath(import.meta.url));
const b=fs.readFileSync(path.join(dir,'../../云钟山境-高模/模型/云钟山境-可编辑全景.glb'));
const len=b.readUInt32LE(12),geo=JSON.parse(b.subarray(20,20+len)),bin=b.byteOffset+28+len;
function accessor(id){
 const a=geo.accessors[id],v=geo.bufferViews[a.bufferView];
 const Type=({5126:Float32Array,5125:Uint32Array,5123:Uint16Array,5121:Uint8Array})[a.componentType];
 const size=({VEC3:3,VEC2:2,VEC4:4,SCALAR:1})[a.type];
 if(v.byteStride&&v.byteStride!==size*Type.BYTES_PER_ELEMENT)throw Error('Unsupported stride');
 return new Type(b.buffer,bin+(a.byteOffset||0)+(v.byteOffset||0),a.count*size)
}
await Promise.all([S.ready,E.ready]);
const output={},report=[];
for(const n of geo.nodes){
 if(n.mesh===undefined||output[n.name])continue;
 const p=geo.meshes[n.mesh].primitives[0],name=n.name;
 const pos=accessor(p.attributes.POSITION),norm=accessor(p.attributes.NORMAL),N=pos.length/3;
 const statue=/^(明金|旧金|暖石金|云母石|黛铜)/.test(name);
 let configs;
 if(name.startsWith('黛铜'))configs=[[.33,.005],[.133,.012]];
 else if(statue)configs=[[.21,.00068],[.057,.0022]];
 else if(/^(山门 ·|钟亭|山寺群|钟钮|愿灯|石栏 ·|金莲|近松|腾云石阶)/.test(name))configs=[[.255,.0018],[.095,.0046]];
 else if(/^(铸钟)/.test(name))configs=[[.27,.0018],[.08,.005]];
 else if(/^(远岫|飞瀑)/.test(name)) configs=[[.6,.0008],[.38,.00145]];
 else continue;
 if(/^(远岫 ·|山寺群|近松$|腾云石阶与木桥$)/.test(name))continue;
 const inds=p.indices===undefined?Uint32Array.from({length:N},(_,i)=>i):Uint32Array.from(accessor(p.indices));
 const levels=[];
 for(const [ratio,err] of configs){
  const target=Math.max(12,Math.floor(inds.length*ratio/3)*3);
  const w=name.startsWith('黛铜')?.0008:statue?.0018:.00018;
  const [ix,actual]=S.simplifyWithAttributes(inds,pos,3,norm,3,[w,w,w],null,target,err,name.startsWith('黛铜')?['Permissive']:['Permissive','Prune']);
  if(!ix.length||ix.length%3||!ix.every(k=>k<N))throw Error(name);
  const packed=E.encodeIndexBuffer(new Uint8Array(ix.buffer,ix.byteOffset,ix.byteLength),ix.length,4);
  levels.push({n:ix.length,bytes:Buffer.from(packed).toString('base64'),err:+(actual*S.getScale(pos,3)).toFixed(5)})
 }
 output[name]={vertices:N,levels};
 report.push([name,inds.length/3,...levels.map(l=>l.n/3),...levels.map(l=>l.err)]);
}
fs.writeFileSync(path.join(dir,'levels.json'),JSON.stringify(output));
fs.writeFileSync(path.join(dir,'网格层级.json'),JSON.stringify(report,null,2));
console.table(report)
