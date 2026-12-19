// Offline encode -> JSON wire -> fault -> same decoder -> full frame 5 -> delta 6.
import {isDeepStrictEqual as same} from 'node:util';
const baseline=process.argv.includes('--original');
const root=baseline?'../../../备份-修改前/':'../';
const {StateEncoder,StateDecoder}=await import(new URL(root+'source/app/public/state-codec.js',import.meta.url));
const groups=['players','enemies','pets','projectiles','pickups','effects'];
const value=n=>({time:n,score:{gold:n},players:[{id:'hero',x:n}],enemies:[{id:1,hp:50-n}],
 pets:[],projectiles:[],pickups:[],effects:[{id:'fx',ttl:10-n}]});
function snapshot(d){
 return {seq:d.seq,keys:d.keys,meta:d.meta,...Object.fromEntries(groups.map(g=>[g,d.groups[g]?[...d.groups[g].values()]:null]))};
}
const samples=[];
for(const version of [1,2]){
 const e=new StateEncoder({version});
 const wire=(input,time)=>{const {frame,commit}=e.prepare(input,time);commit();return JSON.parse(JSON.stringify(frame));};
 const period=version===1?2000:15000;
 const [one,two,three,four]=[0,50,100,150].map((t,i)=>wire(value(i+1),t));
 const five=wire(value(5),period),six=wire(value(6),period+50);
 const cases=[
  ['丢帧',four],['重复增量',two],['旧全帧',one],['重复序号',{...three,seq:2}],
  ['倒退序号',{...three,seq:1}],['跳号但基线正确',{...three,seq:4}],
  ['不安全序号',{...three,seq:Number.MAX_SAFE_INTEGER+1}],['空包',null],
  ['非数值序号',{...three,seq:'3'}],['非状态包',{...three,type:'room'}],
  ['空元数据',{...three,meta:null}],['数组元数据',{...three,meta:[]}],
  ['元数据覆盖实体组',{...three,meta:{players:[]}}],
  ['末组缺失',three,f=>delete f.groups.effects],['末组损坏',three,f=>f.groups.effects=[[],null]],
  ['末组空更新',three,f=>f.groups.effects=[[null],[]]],
  ...[[1],[90,8],[-1,8],[0,'other'],[1,8,1,6]].map(a=>['异常字段 '+JSON.stringify(a),three,f=>f.groups.effects[0][0][1]=a]),
  ['重复更新',three,f=>f.groups.effects[0].push(f.groups.effects[0][0])],
  ['更新与移除冲突',three,f=>f.groups.effects[1]=['fx']],
  ['重复移除',three,f=>f.groups.effects=[[],['fx','fx']]],
  ['移除不存在的实体',three,f=>f.groups.effects=[[],['none']]],
  ['增量无效标识',three,f=>f.groups.effects[0][0][0]=null],
  ['字段字典缺组',three,f=>{f.keys=structuredClone(one.keys);delete f.keys.effects;}],
  ['改写已有字典',three,f=>{f.keys=structuredClone(one.keys);f.keys.effects[1]='t';}],
  ['全帧缺字典',five,f=>delete f.keys],['全帧缺组',five,f=>delete f.groups.effects],
  ['全帧空行',five,f=>f.groups.effects=[null]],['全帧短行',five,f=>f.groups.effects[0].pop()],
  ['全帧标识重复',five,f=>f.groups.effects.push(f.groups.effects[0])],
  ['全帧无效标识',five,f=>f.groups.effects[0][0]={}],
  ['字典缺少主键',five,f=>f.keys.effects[0]='who'],['字典键重复',five,f=>f.keys.effects[1]='id'],
  ['保留字段名',five,f=>f.keys.effects[1]='__proto__'],
  ['全帧错误增量标志',five,f=>{f.metaDelta=true;f.removedMeta=[];}],
  ['空白删除表',three,f=>f.removedMeta=null],['无效删除项',three,f=>f.removedMeta=[null]],
  ['协议中途变更',three,f=>{if(version===2){delete f.metaDelta;delete f.removedMeta;}else{f.metaDelta=true;f.removedMeta=[];}}],
  ['删除与更新冲突',three,f=>f.removedMeta=['time']],
 ];
 for(const [name,src,change] of cases){
  const d=new StateDecoder(),bad=structuredClone(src);change?.(bad);
  if(!same(d.decode(structuredClone(one)),value(1))||!same(d.decode(structuredClone(two)),value(2)))throw Error('initial decode');
  const before=structuredClone(snapshot(d));
  let outcome;
  try{outcome=d.decode(bad)===null?'null':'accepted';}catch{outcome='throw';}
  const after=snapshot(d);
  const diff=Object.keys(before).filter(k=>!same(before[k],after[k]));
  let recovery=null,follow=false;
  try{if(same(d.decode(structuredClone(five)),value(5)))recovery=d.seq;follow=same(d.decode(structuredClone(six)),value(6));}catch{}
  samples.push({version,name,seqBefore:before.seq,seqAfter:after.seq,outcome,diff,recovery,follow,
   pass:outcome==='null'&&!diff.length&&recovery===5&&follow});
 }
 const d=new StateDecoder();d.decode(one);d.decode(two);
 const torn=structuredClone(three);delete torn.groups.effects;
 let ok=false;
 try{ok=d.decode(torn)===null&&same(d.decode(three),value(3))&&same(d.decode(four),value(4))&&d.decode(two)===null&&same(d.decode(five),value(5))&&d.decode(five)===null;}catch{}
 d.reset();
 samples.push({version,name:'缺组重送同一增量、乱序旧帧、重复全帧与重置',pass:ok&&same(d.decode(one),value(1))});
}
const count=fn=>samples.filter(fn).length;
const summary={baseline,total:samples.length,passed:count(c=>c.pass),threw:count(c=>c.outcome==='throw'),
 acceptedBad:count(c=>c.outcome==='accepted'),changed:count(c=>c.diff?.length),recoveredAt5:count(c=>c.recovery===5)};
console.log(JSON.stringify({summary,samples},null,2));
if(summary.passed!==summary.total)process.exitCode=1;
