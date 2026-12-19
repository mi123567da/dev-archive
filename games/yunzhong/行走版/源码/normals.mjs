// Cache the rock normals embedded in the existing scene. No new geometry.
import {MeshoptEncoder as E} from '../构建工具/meshoptimizer/index.js';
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
await E.ready;
const output={};
for(const n of geo.nodes){
 if(n.mesh===undefined||!/^(近山 ·|侧岭 ·|石佛崖座|台基岩 ·)/.test(n.name)) continue;
 const p=geo.meshes[n.mesh].primitives[0],normal=accessor(p.attributes.NORMAL),positions=accessor(p.attributes.POSITION);
 const count=normal.length/3,m=new Float32Array(count*4);
 const samples=[];
 for(let i=0;i<count;i++){
  for(let k=0;k<3;k++)m[4*i+k]=normal[3*i+k];
  m[4*i+3]=1;
  if(i%4093===0)samples.push(positions[3*i])
 }
 const oct=E.encodeFilterOct(m,count,4,8);
 const packed=E.encodeVertexBuffer(oct,count,4);
 output[n.name]={count,samples,bytes:Buffer.from(packed).toString('base64')};
 console.log(n.name,count,packed.byteLength)
}
fs.writeFileSync(path.join(dir,'rocks.json'),JSON.stringify(output));
