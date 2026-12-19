import {readFileSync} from 'node:fs';
import {resolve} from 'node:path';
import {pathToFileURL} from 'node:url';
import assert from 'node:assert/strict';
// One controlled probe of the packaged game's snapshot. No execution of user data.
const root=resolve(process.argv[2]);
const {createGame,snapshot}=await import(pathToFileURL(resolve(root,'game.js')));
const read=p=>readFileSync(resolve(root,p),'utf8');
const client=read('public/app.js'), server=read('server.js');
const known={floor:/function formatTime\(time=0\)\{const n=Math.max\(0,Math.floor\(time\)\)/.test(client),
             hud:client.includes("setHTML('run-clock',\u0060\u0024{formatTime(state.time)}"),
             result:client.includes('timeText=formatTime(result.time)'),raw:server.includes('time:r.game.time||0')};
const game=createGame({stage:0,difficulty:'normal',preset:'standard',seed:20261218,
    players:[{id:'a',character:'shade'},{id:'b',character:'bloom'}]});
const cases=[7.49,7.5,7.8302682,7.999,8,59.999,209.99,719.99].map(t=>{
    game.time=game.elapsed=t;
    const wire=snapshot(game).time;
    return {raw:t,wire,hudSecond:Math.floor(wire),resultSecond:Math.floor(t),same:Math.floor(wire)===Math.floor(t)};
});
assert.equal(cases.length,8);
console.log(JSON.stringify({known,requiresReview:!Object.values(known).every(Boolean),cases,
    mismatches:cases.filter(c=>!c.same).length}));
