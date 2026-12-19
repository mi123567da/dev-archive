from pathlib import Path
root=Path(__file__).resolve().parents[1]
def edit(file,fn):
 p=root/file;p.write_text(fn(p.read_text(encoding='utf-8')),encoding='utf-8')
def html(s):
 s=s.replace('<button id="skill-guide-btn"','<button id="bestiary-btn" class="text-button">怪物图鉴 ↗</button><button id="skill-guide-btn"')
 s=s.replace('<button id="rest-guide-btn"','<button id="rest-bestiary-btn" class="text-button">怪物图鉴 ↗</button><button id="rest-guide-btn"')
 s=s.replace('<h3>画面流畅度</h3>','<h3>战斗音效</h3><div class="music-settings"><button id="combat-sound-toggle" class="secondary-button">攻击音效：开</button><label for="combat-volume">音量 <output id="combat-volume-label">60%</output></label><input id="combat-volume" type="range" min="0" max="100" step="5" value="60" aria-label="战斗音效音量"></div><h3>画面流畅度</h3>')
 s=s.replace('<div id="shop-modal"','<div id="bestiary-modal" class="modal hidden" role="dialog" aria-modal="true" aria-labelledby="bestiary-title"><div class="modal-card bestiary-card"><button class="close-button" data-close="bestiary-modal" aria-label="关闭怪物图鉴">×</button><div class="eyebrow">CREATURES OF THE FOUR SEASONS</div><h2 id="bestiary-title">四季怪物图鉴</h2><p class="modal-subtitle">按外观辨认敌人，查看招式与克制属性。数值为逐风单人、开局基础值，实战随时间和装备成长。野外Boss每分钟随机新增，固定掉50金币；其他怪物不掉金币。</p><div id="bestiary-filters" class="segmented" aria-label="图鉴季节"></div><div id="bestiary-grid" class="bestiary-grid"></div></div></div>\n<div id="shop-modal"')
 s=s.replace('金币只在本局中央营地消费。','开局每人210金币，之后只有野外Boss掉金币：每分钟随机新增一只，每只50金币，拾取后全队同额获得。金币只在本局中央营地消费。')
 s=s.replace('24分钟后不再新增，击败全部8只才通关。','24分钟后不再新增流程Boss，击败全部8只才通关；野外Boss每分钟继续出现。')
 return s
edit('public/index.html',html)
def app(s):
 s="import {CombatAudio} from './combat-audio.js';\n"+s
 s=s.replace("let audioContext, soundOn=", "let combatAudio,soundVolume=clamp(Number(storage.get('seasons-sound-volume')??60)/100||0,0,1),bestiarySeason='spring';\nlet audioContext, soundOn=")
 s=s.replace("'skill-guide-modal',", "'skill-guide-modal','bestiary-modal',")
 s=s.replace("function openSkillGuide(){", """function renderBestiary(){
 $('bestiary-filters').innerHTML=REGIONS.map(r=>`<button data-bestiary-season="${r.id}" class="${r.id===bestiarySeason?'active':''}" aria-pressed="${r.id===bestiarySeason}">${r.name}区 · ${r.element}克制</button>`).join('');
 const entries=(catalog.bestiary||[]).filter(e=>e.season===bestiarySeason);
 $('bestiary-grid').innerHTML=entries.map(e=>`<article class="bestiary-entry"><canvas width="176" height="140" aria-label="${safeText(e.name)}外观"></canvas><div><small>${safeText(e.category)}</small><h3>${safeText(e.name)}</h3><p>${safeText(e.description)}</p><p class="bestiary-stats">生命 ${Math.round(e.hp)} · 接触伤害 ${e.damage}<br>移速 ${Math.round(e.speed)} · ${REGIONS.find(r=>r.id===e.season).element}克制</p></div></article>`).join('');
 const main=ctx;try{$('bestiary-grid').querySelectorAll('canvas').forEach((canvas,i)=>{ctx=canvas.getContext('2d');ctx.translate(88,83);const scale=Math.min(1,47/entries[i].radius);ctx.scale(scale,scale);drawEnemy({...entries[i],x:0,y:0,hp:entries[i].hp,maxHp:entries[i].hp},0,0,true);});}finally{ctx=main;}
}
function openBestiary(){if(state?.status==='playing')openRest();renderBestiary();show('bestiary-modal');}
function openSkillGuide(){""")
 s=s.replace("$('skill-guide-btn').onclick=openSkillGuide;", "$('bestiary-btn').onclick=openBestiary;$('rest-bestiary-btn').onclick=openBestiary;$('bestiary-filters').onclick=event=>{const b=event.target.closest('[data-bestiary-season]');if(b){bestiarySeason=b.dataset.bestiarySeason;renderBestiary();}};\n$('skill-guide-btn').onclick=openSkillGuide;")
 s=s.replace("function drawEnemy(e,t,dt){const pos=position(e,dt);if(!inView(pos.x,pos.y,150))return;", "function drawEnemy(e,t,dt,preview=false){const pos=preview?e:position(e,dt);if(!preview&&!inView(pos.x,pos.y,150))return;")
 s=s.replace("    ctx.font='9px sans-serif';ctx.textAlign='center';ctx.fillStyle='#f3e8bd';ctx.fillText(e.name||'异种',0,-r-23);",'')
 s='\n'.join(line for line in s.split('\n') if not line.startswith("  if(['charger','bomber','summoner','warden','hexer'].includes(e.kind)){ctx.font="))
 s=s.replace("}ctx.font='bold 10px sans-serif';ctx.textAlign='center';ctx.fillStyle='#f7efcf';ctx.strokeStyle='#344739';ctx.lineWidth=3;ctx.strokeText(seasons[season]?.name||'',0,-r-10);ctx.fillText(seasons[season]?.name||'',0,-r-10);ctx.restore();", "}if(e.fieldBoss)star(0,-r-17,7,'#ffd36b',4);ctx.restore();")
 s=s.replace("const next=message.state, oldMe=me();", """const next=message.state, oldMe=me();
    if(state&&!next.paused&&oldMe){for(const p of next.players){const prior=state.players.find(a=>a.id===p.id);if(prior&&p.attackSerial>prior.attackSerial&&Math.hypot(p.x-oldMe.x,p.y-oldMe.y)<850)combatAudio?.play(p.attackSound,p.id===playerId?1:.45);}}
""")
 s=s.replace("if(seenEffects.has(effect.id))continue;seenEffects.add(effect.id);", "if(seenEffects.has(effect.id))continue;seenEffects.add(effect.id);\n      if(state&&!next.paused&&oldMe&&Math.hypot(effect.x-oldMe.x,effect.y-oldMe.y)<650&&['hit','petFlame','petBite','petWind'].includes(effect.kind))combatAudio?.play(effect.kind,.35);")
 s=s.replace("if(audioContext&&!music)music=", "if(audioContext&&!combatAudio)combatAudio=new CombatAudio(audioContext,()=>({enabled:soundOn,volume:soundVolume,hidden:document.hidden,paused:!!state?.paused}));if(audioContext&&!music)music=")
 s=s.replace("toast(soundOn?'音效已开启':'音效已关闭');", "renderSoundSettings();toast(soundOn?'音效已开启':'音效已关闭');")
 s=s.replace("function isTyping(event)", """function renderSoundSettings(){$('combat-sound-toggle').textContent=soundOn?'攻击音效：开':'攻击音效：关';$('combat-sound-toggle').setAttribute('aria-pressed',String(soundOn));$('combat-volume').value=Math.round(soundVolume*100);$('combat-volume-label').textContent=Math.round(soundVolume*100)+'%';}
 $('combat-sound-toggle').onclick=()=>{$('sound-btn').click();unlockAudio();};$('combat-volume').oninput=e=>{soundVolume=Number(e.target.value)/100;storage.set('seasons-sound-volume',String(Math.round(soundVolume*100)));renderSoundSettings();};renderSoundSettings();
function isTyping(event)""")
 # Existing feedback tones follow the same saved combat volume.
 s=s.replace('gain.gain.setValueAtTime(volume,now)', 'gain.gain.setValueAtTime(Math.max(.0001,volume*soundVolume),now)')
 s=s.replace("for(const enemy of state.enemies){c.fillStyle=", "for(const enemy of state.enemies){if(enemy.fieldBoss){c.fillStyle='#ffd36b';c.save();c.translate(enemy.x*sx,enemy.y*sy);c.rotate(Math.PI/4);c.fillRect(-3,-3,6,6);c.restore();continue;}c.fillStyle=")
 return s
edit('public/app.js',app)
edit('public/style.css',lambda s:s+'''\n.bestiary-card{width:min(1040px,96vw);max-width:1040px}.bestiary-grid{display:grid;grid-template-columns:repeat(2,minmax(0,1fr));gap:14px;margin-top:20px}.bestiary-entry{display:flex;align-items:center;gap:8px;background:#e3e8d8;border:1px solid #60754a33;border-radius:12px;padding:12px;min-width:0}.bestiary-entry canvas{width:120px;max-width:35%;height:auto;flex-shrink:0}.bestiary-entry h3{margin:4px 0;font-size:16px}.bestiary-entry p{font-size:12px;line-height:1.7;margin:6px 0}.bestiary-entry small,.bestiary-stats{color:#476342}#bestiary-filters{display:flex;flex-wrap:wrap;gap:6px}#bestiary-filters button{font-size:12px;padding:8px}#bestiary-filters .active{background:#476342;color:#fff5dd}@media(max-width:650px){.bestiary-grid{grid-template-columns:1fr}.bestiary-entry{padding:9px}.bestiary-entry canvas{width:86px}.footer-actions{flex-wrap:wrap}}
''')
