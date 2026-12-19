const fs=require('fs');const read=p=>fs.readFileSync(p,'utf8');
const core=/\/\* CORE_BEGIN \*\/[^]*?\/\* CORE_END \*\//;
const optimized=read('../优化版/数字对决-优化版.html').match(core)[0];
let html=read('original.html').replace(core,()=>optimized)
 .replace('</style>',read('ui.css')+'</style>')
 .replace('aria-label="数字键盘">','aria-label="数字键盘"><div class="padTitle">数字键盘<span id="progress"></span></div>')
 .replace("$('submitGuess').disabled=!ok;",`$('submitGuess').disabled=!ok;set('progress',g.phase==='player'?'已输入 '+$('guess').value.length+' / 4':g.phase==='feedback'?'请先反馈命中位数':g.phase==='end'?'对局结束':'电脑思考中');`)
 .replace('用键盘输入四位数字后提交','输入四位数，可重复，可用 0 开头')
 .replace('对照你心里的数字：有几位数字和位置都对？','数字和位置都对的有几位？')
 .replace('电脑猜完后在这里告诉它对了几位','只计算数字和位置都正确的位数')
 .replace('电脑猜你数字','电脑猜你数字').replace('这台手机里','这台设备里')
 .replace('class="chip num hide-short"','class="chip num"')
 .replace('data-k="back"','aria-label="退格" data-k="back"');
fs.writeFileSync('assets/index.html',html);
