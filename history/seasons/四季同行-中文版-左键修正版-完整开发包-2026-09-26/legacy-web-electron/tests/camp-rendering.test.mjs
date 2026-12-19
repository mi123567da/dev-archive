import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';

const appSource=fs.readFileSync(new URL('../public/app.js',import.meta.url),'utf8');
const terrainStart=appSource.indexOf('function drawTerrain(');
const sceneryStart=appSource.indexOf('function drawScenery(',terrainStart);
assert.ok(terrainStart>=0&&sceneryStart>terrainStart,'terrain renderer is available for the regression check');
const terrainSource=appSource.slice(terrainStart,sceneryStart);
const campStart=appSource.indexOf('function drawCamp(');
const sitesStart=appSource.indexOf('function drawExplorationSites(',campStart);
assert.ok(campStart>=0&&sitesStart>campStart,'camp renderer is available for the sanctuary guard');
const campSource=appSource.slice(campStart,sitesStart);

test('terrain rendering does not draw the obsolete concentric center barrier',()=>{
 assert.doesNotMatch(terrainSource,/circle\(0,0,120/,'the old outer ring must not surround the camp');
 assert.doesNotMatch(terrainSource,/circle\(0,0,105/,'the old inner ring must not surround the camp');
 assert.doesNotMatch(terrainSource,/for\(let i=0;i<8;i\+\+\).*line\(0,95,0,114/,'the old ring tick marks must not remain');
 assert.match(campSource,/circle\(0,0,CAMP\.radius/,'the real in-camp pause/sanctuary ring remains intact');
});
