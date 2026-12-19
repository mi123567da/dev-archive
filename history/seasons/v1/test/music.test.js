import test from 'node:test';
import assert from 'node:assert/strict';
import {musicTracks, bossTracks, seasonalTracks, selectTrack} from '../public/music-score.js';
import {catalog,createGame,tick,snapshot} from '../game.js';

test('four seasonal scores and all 32 bosses have independent melodies',()=>{
 assert.equal(seasonalTracks.length,4);assert.equal(bossTracks.length,32);
 assert.equal(new Set(musicTracks.map(t=>t.id)).size,36);
 assert.equal(new Set(musicTracks.map(t=>JSON.stringify(t.melody))).size,36);
 for(const t of musicTracks){assert.ok(t.bpm>=60&&t.bpm<=180);assert.equal(t.melody.length,16);assert.ok(t.rhythm.length>0);}
});
test('real boss snapshots select the matching score and return to the season after combat',()=>{
 for(const stage of catalog.stages){
  const g=createGame({stage:stage.id,players:[{id:'p'}]});
  g.players[0].x=1155;g.players[0].y=800;g.fieldBossCount=100;
  const mood=()=>({season:stage.season,stage:stage.id,playing:g.status==='playing',boss:snapshot(g).boss});
  assert.equal(selectTrack(mood()).id,stage.season);
  g.time=359.9;tick(g,.1);assert.equal(selectTrack(mood()).id,`boss-${snapshot(g).boss.encounterId}-mini`);
  g.enemies=[];g.bossSpawnCount=7;g.time=599.9;tick(g,.1);assert.equal(selectTrack(mood()).id,`boss-${snapshot(g).boss.encounterId}-${snapshot(g).boss.kind}`);
  g.enemies=g.enemies.filter(e=>e.kind!=='boss');assert.equal(selectTrack(mood()).id,stage.season);
  g.enemies=[];assert.equal(selectTrack(mood()).id,stage.season);
  g.status='victory';assert.equal(selectTrack({...mood(),boss:{kind:'boss'}}).id,stage.season);
 }
});
