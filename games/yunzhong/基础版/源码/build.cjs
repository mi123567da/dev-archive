const fs=require('node:fs'),path=require('node:path'),esbuild=require('esbuild');
const src=__dirname,game=path.resolve(src,'..');
const result=esbuild.buildSync({
 entryPoints:[path.join(src,'play.js')],write:false,bundle:true,minify:true,format:'iife',platform:'browser',legalComments:'inline',target:'es2020',nodePaths:(process.env.NODE_PATH||'').split(path.delimiter).filter(Boolean)
});
const main=fs.readFileSync(path.join(src,'index.html'),'utf8'),js=result.outputFiles[0].text.replace(/<\/script/ig,'<\\/script');
const out=main.replace('/*GAME*/',()=>js).replace('/*STATUE*/',()=>JSON.stringify(fs.readFileSync(path.join(game,'模型','山中坐像.glb')).toString('base64')));
fs.writeFileSync(path.join(game,'双击游玩.html'),out);console.log('game',out.length);