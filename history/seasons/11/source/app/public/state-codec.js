// Shared wire format. WebSocket is ordered; deltas reference the last frame actually sent.
const GROUPS=['players','enemies','pets','projectiles','pickups','effects'];
const normalize=value=>{
 if(typeof value==='number')return Number.isFinite(value)?Math.round(value*1000)/1000:null;
 if(Array.isArray(value))return value.map(normalize);
 if(value&&typeof value==='object'){const result={};for(const key of Object.keys(value))if(value[key]!==undefined)result[key]=normalize(value[key]);return result;}
 return value;
};
// Recognize unchanged normalized trees without serializing them. Key order is significant.
function sameTree(a,b){
 if(a===b)return typeof a!=='bigint';
 if(!a||!b||typeof a!=='object'||typeof b!=='object')return false;
 if(typeof a.toJSON==='function'||typeof b.toJSON==='function')return false;
 if(Array.isArray(a)){
  if(!Array.isArray(b)||a.length!==b.length)return false;
  for(let i=0;i<a.length;i++)if(!sameTree(a[i],b[i]))return false;
  return true;
 }
 if(Array.isArray(b))return false;
 const keys=Object.keys(a),other=Object.keys(b);
 if(keys.length!==other.length)return false;
 for(let i=0;i<keys.length;i++)if(keys[i]!==other[i]||!sameTree(a[keys[i]],b[keys[i]]))return false;
 return true;
}
// Different trees can still serialize identically, e.g. [undefined] and [null].
const equal=(a,b)=>a===b||(a!==null&&b!==null&&typeof a==='object'&&typeof b==='object'&&(sameTree(a,b)||JSON.stringify(a)===JSON.stringify(b)));
export class StateEncoder{
 constructor({version=1}={}){this.version=version;this.reset();}
 reset(){this.last=null;this.seq=0;this.fullAt=0;this.keys={};}
 prepare(state,now=Date.now(),forceFull=false){
  const current=normalize(state),seq=this.seq+1,keys={};
  let schemaChanged=false;
  for(const group of GROUPS){
   const previous=this.keys[group],fields=new Set(previous||['id']);
   // Skip sparse slots and keep first-seen order without flattening all entity keys.
   current[group].forEach(entity=>{for(const key of Object.keys(entity))fields.add(key);});
   keys[group]=[...fields];
   if(fields.size!==(previous?.length||0))schemaChanged=true;
  }
  const full=forceFull||!this.last||now-this.fullAt>=(this.version===2?15000:2000)||(this.version!==2&&schemaChanged);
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
// Only wire values are accepted. Stage all six groups before publishing a new baseline.
const record = value => value !== null && typeof value === 'object' && !Array.isArray(value);
const validId = value => (typeof value === 'string' && value.length > 0) || Number.isSafeInteger(value);
const validName = key => typeof key === 'string' && key.length > 0 &&
  key !== '__proto__' && key !== 'prototype' && key !== 'constructor';
const metaKey = key => validName(key) && !GROUPS.includes(key);
const validValue = value => value === null || typeof value === 'string' || typeof value === 'boolean' ||
  Number.isFinite(value) || typeof value === 'object';

function readSchema(keys, prior) {
  if (!record(keys) || Object.keys(keys).length !== GROUPS.length) return null;
  const result = {};
  for (const group of GROUPS) {
    const schema = keys[group];
    if (!Array.isArray(schema) || schema[0] !== 'id' || new Set(schema).size !== schema.length) return null;
    for (const name of schema) if (!validName(name)) return null;
    // A v2 delta may append fields. Reordering would reinterpret existing entities.
    if (prior && !prior[group].every((name,i) => schema[i] === name)) return null;
    result[group] = [...schema];
  }
  return result;
}

function readFull(rows, schema) {
  if (!Array.isArray(rows)) return null;
  const result = new Map();
  for (const row of rows) {
    if (!Array.isArray(row) || row.length !== schema.length || !validId(row[0]) || result.has(row[0])) return null;
    const entity = {id:row[0]};
    for (let i=1; i<schema.length; i++) {
      if (!validValue(row[i])) return null;
      if (row[i] !== null) entity[schema[i]] = row[i];
    }
    result.set(entity.id, entity);
  }
  return result;
}

function readDelta(pair, schema, prior) {
  if (!Array.isArray(pair) || pair.length !== 2) return null;
  const [updates,removed] = pair;
  if (!Array.isArray(updates) || !Array.isArray(removed)) return null;
  if (!updates.length && !removed.length) return prior;
  const result = new Map(prior), touched = new Set();
  for (const id of removed) {
    if (!validId(id) || !result.delete(id)) return null;
    touched.add(id);
  }
  for (const update of updates) {
    if (!Array.isArray(update) || update.length !== 2) return null;
    const [id,fields] = update;
    if (!validId(id) || touched.has(id) || !Array.isArray(fields) || fields.length % 2) return null;
    touched.add(id);
    // New entities carry all non-id fields, including null placeholders.
    if (!prior.has(id) && fields.length !== 2*(schema.length-1)) return null;
    const entity = {...prior.get(id),id};
    let previous = 0;
    for (let i=0; i<fields.length; i+=2) {
      const index = fields[i], value = fields[i+1];
      if (!Number.isInteger(index) || index <= previous || index >= schema.length || !validValue(value)) return null;
      previous = index;
      if (value === null) delete entity[schema[index]];
      else entity[schema[index]] = value;
    }
    result.set(id,entity);
  }
  return result;
}

export class StateDecoder {
  constructor(){this.reset();}
  reset(){this.seq=0;this.keys=null;this.groups={};this.meta={};this.v2=null;}
  decode(frame) {
    if (!record(frame) || frame.type !== 'stateFrame' || !Number.isSafeInteger(frame.seq) || frame.seq <= this.seq) return null;
    const full = frame.base === null, v2 = Object.hasOwn(frame,'metaDelta');
    if (!full && (!this.keys || frame.base !== this.seq || frame.seq !== this.seq+1)) return null;
    if (this.v2 !== null && this.v2 !== v2) return null;
    if (v2 && (frame.metaDelta !== !full || !Array.isArray(frame.removedMeta))) return null;
    if (!v2 && Object.hasOwn(frame,'removedMeta')) return null;
    if (!record(frame.meta) || !Object.keys(frame.meta).every(metaKey)) return null;
    if (!record(frame.groups) || Object.keys(frame.groups).length !== GROUPS.length) return null;
    const keys = full || Object.hasOwn(frame,'keys') ? readSchema(frame.keys,full?null:this.keys) : this.keys;
    if (!keys) return null;
    const meta = frame.metaDelta ? {...this.meta,...frame.meta} : {...frame.meta};
    for (const key of frame.removedMeta || []) {
      if (full || !metaKey(key) || !Object.hasOwn(meta,key) || Object.hasOwn(frame.meta,key)) return null;
      delete meta[key];
    }
    const groups = {}, next = {...meta};
    for (const group of GROUPS) {
      const payload = frame.groups[group];
      const map = full ? readFull(payload,keys[group]) : readDelta(payload,keys[group],this.groups[group]);
      if (!map) return null;
      groups[group] = map;
      next[group] = [...map.values()];
    }
    this.seq=frame.seq;
    this.keys=keys;
    this.meta=meta;
    this.groups=groups;
    this.v2=v2;
    return next;
  }
}
