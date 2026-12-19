/* CORE_BEGIN */
const Core=(()=>{
 const ALL=Array.from({length:10000},(_,i)=>i);const digits=ALL.map(n=>[Math.floor(n/1000),Math.floor(n/100)%10,Math.floor(n/10)%10,n%10]);
 const fmt=n=>String(n).padStart(4,'0');const valid=s=>typeof s==='string'&&/^[0-9]{4}$/.test(s);const hit=(a,b)=>{const x=digits[a],y=digits[b];return +(x[0]===y[0]) + +(x[1]===y[1]) + +(x[2]===y[2]) + +(x[3]===y[3]);};
 const filter=(c,g,f)=>c.filter(n=>hit(n,g)===f);const candidates=h=>h.reduce((c,r)=>filter(c,r.guess,r.feedback),ALL.slice());
 const sample=(a,k)=>a.length<=k?a.slice():Array.from({length:k},(_,i)=>a[Math.floor(i*a.length/k)]);
 function* evaluateGuesses(h){const c=candidates(h),used=new Set(h.map(r=>r.guess));if(!c.length)throw Error('矛盾反馈');if(c.length===1)return {guess:c[0],count:1,algorithm:'唯一候选',probes:1};if(!h.length)return {guess:123,count:c.length,algorithm:'首轮对称性（精确）',probes:1};const isCandidate=new Set(c);const exact=c.length<=350;const pool=exact?ALL:[...new Set([...sample(c,320),...sample(ALL,192)])];let best=-1,score=-Infinity,worst=Infinity,probes=0;for(const g of pool){if(used.has(g))continue;if(probes&&probes%24===0)yield;
 probes++;const buckets=[0,0,0,0,0];for(const n of c)buckets[hit(n,g)]++;let entropy=0;for(const b of buckets)if(b){const p=b/c.length;entropy-=p*Math.log2(p)}const w=Math.max(...buckets);if(entropy>score+1e-12||(Math.abs(entropy-score)<=1e-12&&(w<worst||(w===worst&&isCandidate.has(g)&&!isCandidate.has(best))))){best=g;score=entropy;worst=w;}}if(best<0)best=c.find(x=>!used.has(x));return {guess:best,count:c.length,algorithm:exact?'全空间信息熵 + 最小最大桶':'采样探针信息熵 + 最小最大桶',probes,entropy:score,worst};}
 function choose(h){
   const evaluation=evaluateGuesses(h);
   let step=evaluation.next();
   while(!step.done)step=evaluation.next();
   return step.value;
 }
 return {ALL,fmt,valid,hit,filter,candidates,choose,evaluateGuesses};})();
/* CORE_END */
module.exports=Core;
