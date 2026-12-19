// node run.cjs — 同一反馈前缀只调用一次原游戏的选数函数。
const {ALL,fmt,hit,choose}=require('./core.cjs');
const game=require('./game.json'), assert=require('node:assert/strict'), fs=require('node:fs');
const history=[];
for(const {computer:c} of game.rounds) if(c){
  const x=choose(history);
  assert.deepEqual([fmt(x.guess),x.count,x.probes],[c.guess,c.before,c.probes]);
  history.push({guess:x.guess,feedback:c.feedback});
}
console.log('日志复现轮数',history.length);
const paths=new Map(), histogram={}, start=performance.now();
let example;
// 对小分支试用只猜候选、优先使各组平方和最小的策略，寻找严格更优的反例。
function alternative(c){
  if(!c.length)return 0;
  let best=Infinity, groups;
  for(const g of c){
    const parts=[[],[],[],[],[]];
    for(const n of c)parts[hit(g,n)].push(n);
    const score=parts.reduce((s,a)=>s+a.length**2,0);
    if(score<best){best=score;groups=parts;}
  }
  return c.length+groups.slice(0,4).reduce((s,a)=>s+alternative(a),0);
}
function walk(c,h){
  const {guess,count}=choose(h);assert.equal(count,c.length);
  const parts=[[],[],[],[],[]];
  for(const n of c)parts[hit(guess,n)].push(n);
  if(parts[4].length){
    assert(!paths.has(guess));paths.set(guess,[...h.map(r=>fmt(r.guess)),fmt(guess)]);
    histogram[h.length+1]=(histogram[h.length+1]||0)+1;
  }
  let cost=c.length;
  for(let f=0;f<4;f++)if(parts[f].length){
    assert(parts[f].length<c.length);
    cost+=walk(parts[f],[...h,{guess,feedback:f}]);
  }
  if(!example&&c.length<=20&&c.length>=3){
    const alt=alternative(c);
    if(alt<cost)example={prefix:h.map(x=>fmt(x.guess)+'/'+x.feedback),answers:c.map(fmt),cost,alt};
  }
  return cost;
}
const total=walk(ALL,[]);assert.equal(paths.size,10000);
const lengths=ALL.map(n=>paths.get(n).length).sort((a,b)=>a-b);
assert.equal(total,lengths.reduce((a,b)=>a+b));
const result={total,mean:total/10000,median:(lengths[4999]+lengths[5000])/2,max:lengths.at(-1),under10:lengths.filter(x=>x<10).length,within10:lengths.filter(x=>x<=10).length,histogram,example,seconds:(performance.now()-start)/1000};
for(const n of [0,9999,+game.playerAnswer])console.log(fmt(n),paths.get(n));
console.log(result);
fs.writeFileSync(__dirname+'/统计.json',JSON.stringify(result,null,2));
fs.writeFileSync(__dirname+'/明细.csv','\ufeff答案,次数,猜测顺序\n'+ALL.map(n=>`${fmt(n)},${paths.get(n).length},${paths.get(n).join(' ')}`).join('\n'));
