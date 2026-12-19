// Original local scores: four exploration themes and two bespoke motifs per stage.
export const seasonalTracks = [
  {id:'spring',title:'春 · 芽语琴声',root:60,bpm:84,scale:[0,2,4,7,9],melody:[0,2,3,2,4,3,2,1,0,1,2,4,3,2,1,0],chords:[0,3,4,2],lead:'sine',rhythm:[0,2,4,6],drums:[0,4],air:0.018},
  {id:'summer',title:'夏 · 流萤逐浪',root:62,bpm:104,scale:[0,2,4,7,9],melody:[0,3,2,4,3,1,2,3,4,2,3,1,0,2,1,0],chords:[0,4,3,4],lead:'triangle',rhythm:[0,1,3,4,6,7],drums:[0,3,4,6],air:0.012},
  {id:'autumn',title:'秋 · 金叶晚歌',root:57,bpm:78,scale:[0,3,5,7,10],melody:[4,3,2,1,2,0,1,2,3,2,1,0,2,1,0,0],chords:[0,3,2,4],lead:'triangle',rhythm:[0,3,4,6],drums:[0,6],air:0.008},
  {id:'winter',title:'冬 · 雪境回声',root:59,bpm:70,scale:[0,2,3,7,10],melody:[0,3,4,3,2,1,3,2,0,2,1,0,3,2,1,0],chords:[0,2,3,0],lead:'sine',rhythm:[0,2,5,6],drums:[0],air:0.035}
].map(t=>({...t,season:t.id,boss:false}));
// Independent elite/final phrases for each stage. -1 is a deliberate rest.
const phrases = [
 [[0,2,4,2,1,3,5,-1,4,2,0,1,3,2,1,0],[0,0,3,5,4,2,1,-1,5,4,3,1,2,4,1,0]],
 [[2,4,3,1,4,6,3,-1,2,5,4,2,1,3,2,0],[4,2,5,3,6,4,1,2,5,3,1,-1,4,2,1,0]],
 [[0,-1,0,3,1,-1,4,2,0,2,5,3,1,4,2,0],[0,3,0,4,1,5,2,6,5,3,4,2,3,1,2,0]],
 [[3,1,2,4,2,5,3,-1,1,4,2,0,3,1,2,0],[0,4,6,5,3,1,4,2,6,5,4,3,2,-1,1,0]],
 [[0,3,1,4,2,5,-1,3,4,1,3,0,2,4,1,0],[2,5,3,6,4,1,3,5,6,4,2,0,3,1,2,0]],
 [[0,1,0,4,3,1,5,-1,4,0,2,3,1,4,2,0],[0,1,4,5,1,3,6,4,5,2,4,1,3,0,1,0]],
 [[2,3,5,2,4,6,3,1,5,4,2,-1,3,1,2,0],[0,2,4,6,5,3,1,4,6,4,5,3,2,1,3,0]],
 [[4,2,1,3,5,2,4,-1,6,3,1,2,4,1,3,0],[0,5,4,6,3,5,2,4,1,3,6,5,4,2,1,0]],
 [[0,3,2,-1,1,4,3,2,5,3,1,0,2,4,1,0],[3,0,4,1,5,2,6,3,4,1,2,5,3,0,1,0]],
 [[2,0,3,1,4,-1,2,5,3,1,4,2,0,3,1,0],[0,2,1,4,3,6,5,-1,4,2,5,1,3,4,2,0]],
 [[4,-1,2,0,3,1,5,2,4,1,3,-1,2,0,1,0],[5,3,1,4,2,0,6,4,2,5,3,1,4,2,1,0]],
 [[0,2,5,3,1,4,2,-1,3,5,1,4,2,0,3,0],[0,3,5,6,4,2,5,3,1,4,6,2,3,1,2,0]],
 [[0,4,2,-1,3,1,5,3,2,0,4,1,3,2,1,0],[0,4,1,5,2,6,3,5,4,2,6,3,1,4,2,0]],
 [[3,5,2,4,1,-1,3,0,4,2,5,1,3,0,2,0],[4,6,3,5,2,4,1,3,0,2,5,3,1,4,2,0]],
 [[0,-1,3,2,5,1,4,2,3,0,5,-1,2,1,3,0],[0,1,3,6,4,2,5,1,6,3,5,2,4,1,2,0]],
 [[5,3,1,4,2,0,3,-1,4,1,5,2,3,0,1,0],[0,5,3,6,4,2,0,4,6,5,3,1,4,2,1,0]]
];
const rhythms = [[0,2,3,4,6],[0,1,3,4,6,7],[0,2,4,5,7],[0,1,2,4,5,6,7]];
const progressions = [[0,3,1,4],[0,4,2,3],[0,2,4,1],[0,3,4,2]];
export const bossTracks = phrases.flatMap((pair,stage)=>pair.map((melody,type)=>{
  const base=seasonalTracks[Math.floor(stage/4)],season=base.season;
  return {id:`boss-${stage}-${type?'boss':'mini'}`,title:`${stage+1}关 · ${type?'终幕':'试炼'}`,stage,kind:type?'boss':'mini',season,boss:true,
    root:base.root-12+(stage%4),bpm:108+(stage%4)*7+type*18+Math.floor(stage/4)*2,
    scale:season==='summer'?[0,1,4,7,10]:season==='spring'?[0,2,3,7,9]:[0,2,3,7,10],
    melody,chords:progressions[(stage+type)%4],lead:type?'sawtooth':stage%2?'triangle':'square',
    rhythm:rhythms[(stage+type)%4],drums:type?[0,2,3,4,6,7]:[0,3,4,6],air:0.018+type*.009};
}));
export const musicTracks = [...seasonalTracks,...bossTracks];
export function selectTrack(state) {
  const season=seasonalTracks.find(t=>t.season===state.season)||seasonalTracks[0];
  if(!state.playing||!state.boss)return season;
  return bossTracks.find(t=>t.stage===(state.boss.encounterId??state.stage)&&t.kind===state.boss.kind)||season;
}
