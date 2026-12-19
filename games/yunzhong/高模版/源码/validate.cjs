const v=require('gltf-validator'),fs=require('node:fs'),path=require('node:path');
const dir=path.resolve(__dirname,'../模型');
(async()=>{
const reports=[];
for (const name of fs.readdirSync(dir).filter(n=>n.endsWith('.glb'))){
  const bytes=fs.readFileSync(path.join(dir,name));
  const result=await v.validateBytes(bytes,{uri:name,maxIssues:1000});
  const {numErrors,numWarnings,numInfos,numHints,messages,truncated}=result.issues;
  const counts={};
  for(const {code} of messages) counts[code]=(counts[code]||0)+1;
  const stats={file:name,validator:result.validatorVersion,numErrors,numWarnings,numInfos,numHints,counts,truncated,details:messages.filter(m=>m.severity<=1).slice(0,20)};
  console.log(name,numErrors,numWarnings,numInfos,numHints,counts,stats.details.slice(0,2));
  reports.push(stats);
}
fs.writeFileSync(path.join(__dirname,'Khronos校验.json'),JSON.stringify(reports,null,2));
if(reports.some(r=>r.numErrors||r.numWarnings||r.truncated))process.exitCode=1;
})().catch(e=>{console.error(e);process.exitCode=1});
