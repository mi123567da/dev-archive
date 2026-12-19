const fs=require('node:fs'),assert=require('node:assert/strict');
const src=fs.readFileSync('assets/index.html','utf8').split('/* CORE_BEGIN */')[1].split('/* CORE_END */')[0];
const {choose,fmt,ALL}=Function(src+';return Core')();
const old=fs.readFileSync('../../明细.csv','utf8').trim().split(/\r?\n/).slice(1);
let totals=0,better=0,worse=0,within=0,under=0,baseline=0;
const hist={}, lengths=[];
const rows=ALL.map(n=>{
 const answer=fmt(n),h=[],path=[];
 while(true){
  const {guess,algorithm}=choose(h);assert.match(algorithm,/决策树/);
  const g=fmt(guess);assert(!path.includes(g));path.push(g);
  if(g===answer)break;
  h.push({guess,feedback:[...g].filter((v,i)=>v===answer[i]).length});
 }
 const k=path.length,[prev,num]=old[n].split(',');assert.equal(prev,answer);baseline+=+num;
 totals+=k;better+=k<num;worse+=k>num;within+=k<=10;under+=k<10;hist[k]=(hist[k]||0)+1;lengths.push(k);
 return `${answer},${num},${k},${path.join(' ')}`;
});
lengths.sort((a,b)=>a-b);assert.equal(baseline,101456);assert(totals<baseline);
const result={totals,mean:totals/10000,median:(lengths[4999]+lengths[5000])/2,max:lengths.at(-1),within,under,better,worse,hist};
console.log(result,rows[0],rows[6803],rows[9999]);
fs.writeFileSync('对比.csv','\ufeff答案,原版,优化版,优化版路径\n'+rows.join('\n'));
fs.writeFileSync('结果.json',JSON.stringify(result,null,2));
