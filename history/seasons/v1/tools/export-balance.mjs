import fs from 'node:fs/promises';import path from 'node:path';import {createRequire} from 'node:module';
const root=path.resolve(import.meta.dirname,'..'),working=path.join(root,'artifacts/sheets-1.7');
const require=createRequire(path.join(working,'package.json'));
const {FileBlob,SpreadsheetFile}=require('@oai/artifact-tool');
const filename=path.join(root,'exports/四季同行-游戏数值总表.xlsx');
const book=await SpreadsheetFile.importXlsx(await FileBlob.load(filename));
const spiritUpdate=process.argv.includes('--spirits'),previewSheet=spiritUpdate?'风旅者与新怪规则':'自动技能逐级',previewRange=spiritUpdate?'A1:C9':'A1:G12';
if(process.argv.includes('--preview')){
 const image=await book.render({sheetName:previewSheet,range:previewRange,scale:1});await fs.writeFile(path.join(working,'before.png'),new Uint8Array(await image.arrayBuffer()));console.log('Existing balance table preview saved.');
}else{
 const datasets=JSON.parse(await fs.readFile(path.join(root,'exports/balance-tables.json'),'utf8')),changed=[];
 for(const data of datasets){
  const sheet=book.worksheets.getItem(data.name),old=sheet.getUsedRange().values;
  if(JSON.stringify(old)===JSON.stringify(data.values))continue;
  changed.push(data.name);
  const rows=data.values.length,cols=data.values[0].length,table=sheet.tables.items[0];
  if(rows>old.length){table.rows.add(null,Array.from({length:rows-old.length},()=>Array(cols).fill(null)));for(let r=old.length;r<rows;r++)sheet.getRangeByIndexes(r,0,1,cols).copyFrom(sheet.getRangeByIndexes(1,0,1,cols),'all');}
  if(rows<old.length)throw Error('Unexpected dataset shrink: '+data.name);
  sheet.getRangeByIndexes(0,0,rows,cols).values=data.values;
  // These descriptions grew with the new attacks; fit only the affected views.
  if(['自动技能逐级','阅读说明','角色主动技能','风旅者与新怪规则','宠物成长'].includes(data.name))sheet.getRangeByIndexes(1,0,rows-1,cols).format.autofitRows();
 }
 book.recalculate();
 console.log((await book.inspect({kind:'table',range:`${previewSheet}!${previewRange}`,include:'values',tableMaxRows:9,tableMaxCols:7,maxChars:1200})).ndjson);
 const preview=await book.render({sheetName:previewSheet,range:previewRange,scale:1});await fs.writeFile(path.join(working,'after.png'),new Uint8Array(await preview.arrayBuffer()));
 const output=await SpreadsheetFile.exportXlsx(book);await output.save(filename);
 console.log(JSON.stringify({updated:changed,worksheets:datasets.length,rows:datasets.reduce((n,d)=>n+d.values.length-1,0)}));
}
