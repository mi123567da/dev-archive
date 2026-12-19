import fs from 'node:fs';
import path from 'node:path';
import os from 'node:os';
import {fileURLToPath} from 'node:url';
// A reference keeps the old algorithms, but applies this release's intentional balance rules.
const baseline=path.resolve(process.argv[2]),root=path.resolve(fileURLToPath(new URL('..',import.meta.url)));
const target=fs.mkdtempSync(path.join(os.tmpdir(),'seasons-reference-'));
for(const f of ['game.js','pets.js','content.js','public','package.json'])fs.cpSync(path.join(baseline,f),path.join(target,f),{recursive:true});
fs.copyFileSync(path.join(root,'campaign.js'),path.join(target,'campaign.js'));
let game=fs.readFileSync(path.join(target,'game.js'),'utf8');
game=game.replaceAll('325000','6500').replaceAll('1200000','26000').replace('2+Math.min(3,Math.floor((g.time-900)/180))*.5','1+Math.min(3,Math.floor((g.time-900)/180))*.2').replace('dashTime:round(p.dashTime)','dashTime:Math.round(p.dashTime*1000)/1000');
fs.writeFileSync(path.join(target,'game.js'),game);
console.log(target);
