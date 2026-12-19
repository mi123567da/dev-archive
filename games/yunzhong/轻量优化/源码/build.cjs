const fs=require('node:fs'),path=require('node:path'),esbuild=require('esbuild');
const src=__dirname,game=path.resolve(src,'..'),assets=fs.existsSync(path.join(game,'模型','山中坐像.glb'))?game:path.resolve(game,'../云钟山境-高模');
const result=esbuild.buildSync({
 entryPoints:[path.join(src,'play.js')],write:false,bundle:true,minify:true,format:'iife',platform:'browser',legalComments:'inline',target:'es2020',nodePaths:(process.env.NODE_PATH||'').split(path.delimiter).filter(Boolean)
});
const main=fs.readFileSync(path.join(src,'index.html'),'utf8'),js=result.outputFiles[0].text.replace(/<\/script/ig,'<\\/script');
const rocks={};
for(const family of ['rock_face_03','stone_tiles_02'])for(const type of ['diff','nor_gl','arm']){
 const key=family+'_'+type;
 rocks[key]=fs.readFileSync(path.join(assets,'模型','岩石材质',key+'_1k.jpg')).toString('base64');
}
const levels=JSON.parse(fs.readFileSync(path.join(src,'levels.json'),'utf8'));
for(const key of Object.keys(levels))if(/^(远岫 ·|山寺群|近松$|腾云石阶与木桥$)/.test(key))delete levels[key];
levels.rockCache=JSON.parse(fs.readFileSync(path.join(src,'rocks.json'),'utf8'));
const out=main.replace('/*LODS*/',()=>JSON.stringify(levels)).replace('/*STONE_MAPS*/',()=>JSON.stringify(rocks)).replace('/*BELL*/',()=>JSON.stringify(fs.readFileSync(path.join(assets,'模型','古钟母体.glb')).toString('base64'))).replace('/*GAME*/',()=>js).replace('/*STATUE*/',()=>JSON.stringify(fs.readFileSync(path.join(assets,'模型','山中坐像.glb')).toString('base64')));
fs.writeFileSync(path.join(game,'双击游玩.html'),out);console.log('game',Buffer.byteLength(out));
