from pathlib import Path
root=Path(__file__).resolve().parents[1]
for name in ['test/campaign.test.js','test/server.test.js']:
 p=root/name;s=p.read_text(encoding='utf-8').replace('.gold,420)','.gold,210)').replace('player.gold,315)','player.gold,105)').replace('player.gold,303)','player.gold,93)');p.write_text(s,encoding='utf-8')
p=root/'test/engine.test.js';s=p.read_text(encoding='utf-8').replace('mini grants immediate team bounty and healing','mini grants experience and healing without gold').replace('assert.ok(g.coins >= 100)','assert.equal(g.coins,0)');p.write_text(s,encoding='utf-8')
p=root/'public/app.js';s=p.read_text(encoding='utf-8').replace("show('skill-guide-modal','bestiary-modal',false)","show('skill-guide-modal',false);show('bestiary-modal',false)").replace("if(e.id===me()?.targetId)","if(!preview&&e.id===me()?.targetId)").replace('未克制仅造成12%伤害。','无克制对普通怪12%、对Boss仅1%伤害。');p.write_text(s,encoding='utf-8')
