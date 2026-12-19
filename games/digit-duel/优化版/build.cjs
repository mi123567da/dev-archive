const fs=require('node:fs');
const tree=Object.fromEntries(fs.readFileSync('tree.txt','utf8').trim().split(/\r?\n/).map(s=>{const [k,g]=s.split(' ');return [k,+g]}));
const html=fs.readFileSync('备份/digit-duel.html','utf8');
const source=html.replace('四位数字 · 人机对抗','四位数字 · 优化版人机对抗').replace('digit-duel.v1','digit-duel.optimized.v1').replace('function* evaluateGuesses(h){', `const tree=${JSON.stringify(tree)};
 function* evaluateGuesses(h){
   let key='r';
   for(const row of h){
     if(tree[key]!==row.guess)return yield* original(h);
     key+=row.feedback;
   }
   if(tree[key]===undefined)return yield* original(h);
   return {guess:tree[key],count:candidates(h).length,algorithm:'预计算决策树 + 残局精确搜索',probes:1};
 }
 function* original(h){`);
fs.writeFileSync('数字对决-优化版.html',source);
