'use strict';
const fs=require('fs'),assert=require('node:assert/strict'),path=require('path'),crypto=require('crypto');
const read=n=>fs.readFileSync(path.join(__dirname,n),'utf8').replace(/^\uFEFF/,'');
const html=read('循灯归来.html'),src=html.split('<script>')[1].split('</script>')[0];
assert(!/<(?:link|img|iframe)|\bfetch\(|XMLHttpRequest|https?:\/\//.test(html));
let dom={};for(let id of html.matchAll(/\bid="([^"]+)"/g))dom[id[1]]={};
const document={getElementById(id){assert(Object.hasOwn(dom,id),id);return dom[id]}};
const test=String.raw`
let out={};
for(let k of ['A','B']){
 swap(k);reset();
 const expected=JSON.parse(read('推演数据.json'))[k];assert.deepEqual(G,expected);
 const id=new Map(G.Z.map((s,i)=>[s.join('/'),i]));
 assert.equal(id.size,G.Z.length);assert.deepEqual(G.Z[0],['S',0,0]);
 let buttonsChecked=0,closed=0,breaks=0,reverses=0,arrivals=new Set(),levelCounts=Array(18).fill(0);
 assert.equal(new Set(G.E.map(([a,b])=>[a,b].sort().join('/'))).size,G.E.length);
 for(let [r,[x,p,o]] of G.Z.entries()){
  ++levelCounts[p];logs[k]=[r];paint();const possible=[];
  for(let [a,b,need,mask] of G.E){
   let to=a===x?b:b===x?a:null;if(!to)continue;
   if([0,1,15,16,17][need]>p){closed++;visit(to);assert.equal(i,r);continue}
   if(mask&&(o&mask)===0){possible.push([x,p,o|mask]);breaks++}
   else {
    possible.push([to,p,o]);arrivals.add(x+'>'+to);
    let dst=id.get([to,p,o].join('/'));assert(G.T[dst].some(([q])=>q===r));reverses++;
   }
  }
  if(p<17&&x===(p===0?'E':p<=14?'W':p===15?'T':'P'))possible.push([x,p+1,o]);
  const real=G.T[r].map(([q])=>q).sort((a,b)=>a-b);
  assert.deepEqual(real,possible.map(s=>id.get(s.join('/'))).sort((a,b)=>a-b));
  let btn=[...$('ways').innerHTML.matchAll(/onclick="go\((\d+)\)"/g)].map(m=>+m[1]);
  assert.deepEqual(btn.sort((a,b)=>a-b),real);buttonsChecked+=btn.length;
  assert(!$('map').innerHTML.includes('undefined'));assert.equal(($('map').innerHTML.match(/class="node"/g)||[]).length,G.stats.nodes);
  let q=[r],d=new Map([[r,0]]),done,home,nextGoal;
  for(let j of q){
   let [l,t]=G.Z[j];
   if(t===17)done??=d.get(j);
   if(l==='S'&&p===t)home??=d.get(j);
   if(p===t&&(p===17||l===db.site[p]))nextGoal??=d.get(j);
   if(done!==undefined&&home!==undefined&&nextGoal!==undefined)break;
   for(let [u] of G.T[j])if(!d.has(u)){d.set(u,d.get(j)+1);q.push(u)}
  }
  assert.equal(done,G.D[r]);assert.equal(home,G.H[r]);assert.notEqual(nextGoal,undefined);
  if(p===17)assert.equal(done,0);else assert.equal(G.D[best('D')[0]],done-1);
  if(x!=='S'){let j=best('H')[0];assert.equal(G.H[j],home-1);assert.equal(G.Z[j][1],p)}
 }
 assert.equal(arrivals.size,G.E.length*2);
 let q=[0],s=new Set(q);for(let j of q)for(let [u] of G.T[j])if(!s.has(u)){s.add(u);q.push(u)}
 assert.equal(s.size,G.Z.length);
 reset();visit('U');visit('D');assert.equal(z,'U');assert.equal(f,0);back();assert.equal(i,0);
 let trace=[];
 while(f<17&&h.length<100){trace.push(best('D')[1]);step('D')}
 assert.deepEqual(trace,G.stats.trace);assert.equal(z,'P');assert.equal(f,17);
 let won=h.length-1;
 while(branch()&&h.length<200)explore();
 let explored=new Set(h.map(j=>G.Z[j][0]));assert.equal(explored.size,G.stats.nodes);
 while(z!=='S'&&h.length<220)step('H');
 assert.equal(z,'S');assert.equal(f,17);
 let tour=h.slice(1).map((j,t)=>G.T[h[t]].find(e=>e[0]===j)[1]);
 out[k]={states:s.size,levelCounts,buttonsChecked,blockedDirectionsChecked:closed,sealActions:breaks,reverseMoves:reverses,allDirectedEdges:arrivals.size,newGameToWin:won,coverAndReturn:h.length-1,allNodesVisited:explored.size,tour};
 reset();for(let j=0;j<80&&f!==14;j++)step('D');assert.equal(f,14);assert.equal(z,'W');step('H');assert.equal(f,14);assert.notEqual(z,'W');step('D');assert.equal(z,'W');step('D');assert.equal(f,15);
}
swap('A');assert.equal(f,15);reset();swap('B');assert.equal(f,15);
return out
`;
let report=new Function('assert','read','document',src+'\n'+test)(assert,read,document);
let hashes=read('来源校验.csv').trim().split(/\r?\n/).slice(1);
for(let r of hashes){let [f,hash]=r.split(',');assert.equal(crypto.createHash('sha256').update(fs.readFileSync(f)).digest('hex'),hash)}
report.filesVerified=hashes.length;report.status='PASS';report.htmlSHA256=crypto.createHash('sha256').update(html).digest('hex');
fs.writeFileSync(path.join(__dirname,'复验.json'),JSON.stringify(report,null,2));
for(let k of ['A','B']){let {tour,...r}=report[k];console.log(k,r)}console.log('PASS',hashes.length,'unchanged source hashes')
