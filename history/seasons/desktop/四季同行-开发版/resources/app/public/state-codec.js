// Shared wire format. WebSocket is ordered; deltas reference the last frame actually sent.
const GROUPS=['players','enemies','pets','projectiles','pickups','effects'];
const normalize=value=>{
 if(typeof value==='number')return Number.isFinite(value)?Math.round(value*1000)/1000:null;
 if(Array.isArray(value))return value.map(normalize);
 if(value&&typeof value==='object'){const result={};for(const key of Object.keys(value))if(value[key]!==undefined)result[key]=normalize(value[key]);return result;}
 return value;
};
const equal=(a,b)=>a===b||(a!==null&&b!==null&&typeof a==='object'&&typeof b==='object'&&JSON.stringify(a)===JSON.stringify(b));
export class StateEncoder{
 constructor({version=1}={}){this.version=version;this.reset();}
 reset(){this.last=null;this.seq=0;this.fullAt=0;this.keys={};}
 prepare(state,now=Date.now()){
  const current=normalize(state),seq=this.seq+1;
  const keys=Object.fromEntries(GROUPS.map(group=>[group,[...new Set([...(this.keys[group]||['id']),...current[group].flatMap(Object.keys)])]]));
  const schemaChanged=GROUPS.some(group=>keys[group].length!==(this.keys[group]?.length||0));
  const full=!this.last||now-this.fullAt>=(this.version===2?15000:2000)||(this.version!==2&&schemaChanged);
  const meta={},removedMeta=[],groups={};
  for(const key of Object.keys(current))if(!GROUPS.includes(key)&&(full||this.version!==2||!equal(current[key],this.last[key])))meta[key]=current[key];
  if(!full&&this.version===2)for(const key of Object.keys(this.last))if(!GROUPS.includes(key)&&!(key in current))removedMeta.push(key);
  for(const group of GROUPS){
   const schema=keys[group];
   if(full){groups[group]=current[group].map(entity=>schema.map(key=>entity[key]??null));continue;}
   const old=new Map(this.last[group].map(entity=>[entity.id,entity])),ids=new Set(current[group].map(entity=>entity.id));
   const updates=[];
   for(const entity of current[group]){
    const previous=old.get(entity.id),fields=[];
    for(let i=1;i<schema.length;i++)if(!previous||!equal(entity[schema[i]],previous[schema[i]]))fields.push(i,entity[schema[i]]??null);
    if(!previous||fields.length)updates.push([entity.id,fields]);
   }
   groups[group]=[updates,[...old.keys()].filter(id=>!ids.has(id))];
  }
  const frame={type:'stateFrame',seq,base:full?null:this.seq,meta,groups,...(full||schemaChanged?{keys}:{}),...(this.version===2?{metaDelta:!full,removedMeta}:{})};
  return {frame,commit:()=>{this.last=current;this.seq=seq;this.keys=keys;if(full)this.fullAt=now;}};
 }
}
export class StateDecoder{
 constructor(){this.reset();}
 reset(){this.seq=0;this.keys=null;this.groups={};this.meta={};}
 decode(frame){
  if(frame.base!==null&&(!this.keys||frame.base!==this.seq))return null;
  if(frame.base===null){this.keys=frame.keys;this.groups={};}
  else if(frame.keys)this.keys=frame.keys;
  this.meta=frame.metaDelta?{...this.meta,...frame.meta}:{...frame.meta};
  for(const key of frame.removedMeta||[])delete this.meta[key];
  for(const group of GROUPS){
   const schema=this.keys[group];
   if(frame.base===null){this.groups[group]=new Map(frame.groups[group].map(row=>{const e=Object.fromEntries(schema.map((key,i)=>[key,row[i]]).filter(([,value])=>value!==null));return[e.id,e];}));continue;}
   const next=new Map(this.groups[group]),[updates,removed]=frame.groups[group];
   for(const id of removed)next.delete(id);
   for(const [id,fields] of updates){const entity={...next.get(id),id};for(let i=0;i<fields.length;i+=2){const key=schema[fields[i]];if(fields[i+1]===null)delete entity[key];else entity[key]=fields[i+1];}next.set(id,entity);}
   this.groups[group]=next;
  }
  this.seq=frame.seq;
  return {...this.meta,...Object.fromEntries(GROUPS.map(group=>[group,[...this.groups[group].values()]]))};
 }
}
