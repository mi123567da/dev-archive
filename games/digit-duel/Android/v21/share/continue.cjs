const fs=require('fs');let html=fs.readFileSync('../assets/index.html','utf8').replaceAll(String.fromCharCode(13),"");
function replace(a,b){if(!html.includes(a))throw Error(a);html=html.replace(a,()=>b)}
replace('digit-duel.v1','digit-duel.share.v1');replace('digit-duel.skipIntro','digit-duel.share.skipIntro');
replace('<!-- 终局 -->',`<div id="winChoice" class="overlay" hidden>
 <div class="dialog" role="dialog" aria-modal="true" aria-labelledby="firstTitle">
  <h2 id="firstTitle">电脑先猜中了</h2><p id="firstCount"></p>
  <p class="sub">继续猜不会改变胜负。电脑不再猜数，答案暂不公开，你的次数会接着累计。</p>
  <div class="btns"><button class="btn" id="finishNow">结束看答案</button><button class="btn primary" id="playOn">继续猜</button></div>
 </div></div>`);
replace('<div class="answers num" id="answers">','<p id="finalCounts"></p><div class="answers num" id="answers">');
replace('<div class="mini num" id="miniCpu">','<div id="solo" hidden><p id="soloCounts"></p><button class="btn" id="giveUp">结束续猜并看答案</button></div><div class="mini num" id="miniCpu">');
replace('function finish(outcome)',`function counts(x){
 const playerGuesses=x.rounds.length,computerGuesses=x.rounds.filter(r=>r.computer).length;
 const playerSolved=x.rounds.some(r=>r.player.feedback===4);
 return {playerGuesses,computerGuesses,playerSolved};
}
function summary(x){
 const {playerGuesses:p,computerGuesses:c,playerSolved}=counts(x);
 return '你猜了 '+p+' 次'+(playerSolved?'（已猜中）':x.phase==='end'?'（未猜中）':'')+' · 电脑猜了 '+c+' 次';
}
function computerFirst(){
 g.phase='choice';g.outcome='computer';$('drawer').hidden=true;tab='game';save();render();
}
$('playOn').onclick=()=>{g.phase='player';log('continue',{actor:'player'});save();render()};
$('finishNow').onclick=()=>finish('computer');
$('giveUp').onclick=async()=>{if(await ask('结束续猜？','查看答案后不能继续。','结束',true)){ $('guess').value='';finish('computer'); }};
function finish(outcome)`);
replace("if(f===4){finish('computer');return;}","if(f===4){computerFirst();return;}");replace("if(f===4)finish('computer');else","if(f===4)computerFirst();else");
replace("if(f===4){finish('player');return;}","if(f===4){finish(g.outcome==='computer'?'computer':'player');return;}if(g.outcome==='computer'){save();render();return;}");
replace("function undo(){if(!g.rounds.length", "function undo(){if(g.outcome||!g.rounds.length");
replace("const clean={id:x.id", "const clean={...counts(x),id:x.id");
replace("const x of store.games.slice().reverse()", "const x of store.games.filter(x=>x.rounds.length).slice().reverse()");
replace("${x.rounds.length} 回合", "${summary(x)}");
replace("!$('startup').hidden||", "!$('winChoice').hidden||!$('startup').hidden||");
replace("$('undo').disabled=!g.rounds.length||ph==='end';",`const solo=g.outcome==='computer'&&ph==='player';
 $('undo').disabled=!!g.outcome||!g.rounds.length||ph==='end';
 $('winChoice').hidden=ph!=='choice';$('solo').hidden=!solo;
 $('feedbackPanel').hidden=solo;$('secretLine').hidden=solo;
 if(ph==='choice')set('firstCount',summary(g));
 if(solo){set('soloCounts',summary(g));set('status','电脑已猜中，你可以继续猜。');set('tagCpu','已猜中');set('tagPlayer','续猜中');
 const last=g.rounds.find(x=>x.computer&&x.computer.feedback===4);const digits=Core.fmt(last.computer.guess);fillSlots(cs,digits,false);set('computerGuess',digits);}
 if(ph==='end')set('finalCounts',summary(g));`);
replace("ph!=='end'&&g.mode!=='auto'", "ph!=='end'&&!g.outcome&&g.mode!=='auto'");
replace("$('restart').onclick=async()=>{closeMenu();", "$('restart').onclick=async()=>{closeMenu();if(g.outcome==='computer'&&g.phase!=='end'){await $('giveUp').onclick();return;}");
replace("$('startupSecretBox').hidden=!!g&&g.phase==='end'", "$('startupSecretBox').hidden=!!g&&!!g.outcome");
replace('\nshowIntro(false);\n</script>',"\nif(!g.outcome)showIntro(false);\n</script>");
fs.writeFileSync('assets/index.html',html);
