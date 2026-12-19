import fs from 'node:fs';
import path from 'node:path';
import vm from 'node:vm';
import {blocks as serverMap} from './source/app/public/navigation.js';
const src='source/app/',read=p=>fs.readFileSync(p,'utf8');
const chunks=[],compiled=new Set();
// Only the project's static named imports are needed. Avoid file:// module requests.
function bundle(id){
 if(compiled.has(id))return;
 let text=read(src+id),names=[];
 // Math.sin differs slightly between Node and headless Chromium. Ship the exact
 // server doubles as JSON instead of recomputing the collision map on the client.
 if(id==='public/navigation.js'){
  const token='Object.freeze([...TREE_OBSTACLES,...ROCK_OBSTACLES,...BRANCH])';
  if(!text.includes(token))throw Error('collision module changed');
  text=text.replace(token,'Object.freeze(ART.serverMap.map(o=>Object.freeze(o)))');
 }
 text=text.replace(/^import\s*\{([^}]+)\}\s*from\s*'([^']+)';/gm,(_,symbol,key)=>{
  const dep=path.posix.join(path.posix.dirname(id),key);
  bundle(dep);return 'const {'+symbol.replace(/\s+as\s+/g,':')+'}=mods['+JSON.stringify(dep)+'];';
 }).replace(/^export (const|class|function) (\w+)/gm,(_,kind,symbol)=>{names.push(symbol);return kind+' '+symbol});
 if(/^(import|export) /m.test(text))throw Error('module syntax '+id);
 compiled.add(id);
 chunks.push('mods['+JSON.stringify(id)+']=(()=>{\n'+text+'\nreturn {'+names.join(',')+'}})();');
}
bundle('ui.js');
const suffixes=['combat-atlas','terrain-rock-v2','terrain-world-base-v2',...['spring','summer','autumn','winter'].map(s=>'terrain-tree-'+s+'-v2'),'camp-landmark','exploration-monuments'];
const art={serverMap,layout:JSON.parse(read(src+'public/atlas-layout.json')),motion:JSON.parse(read(src+'public/assets/animations/manifest.json')),images:{}};
for(let k of suffixes)art.images[k]='data:image/png;base64,'+fs.readFileSync(src+'public/assets/'+k+'.png').toString('base64');
const js='"use strict";\nconst mods={};const ART='+JSON.stringify(art)+';\n'+chunks.join('\n');
new vm.Script(js);
const html=read('试玩模板.html').replace('/*S14*/',()=>js.replace(/<\/script/gi,'<\\/script'));
fs.writeFileSync('碰撞与救援.html.part',html);
fs.renameSync('碰撞与救援.html.part','碰撞与救援.html');
console.log(compiled.size,'modules',suffixes.length,'PNG',Buffer.byteLength(html),'bytes');
