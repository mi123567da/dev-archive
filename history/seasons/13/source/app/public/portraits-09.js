// Show the four real combat models, including each weapon. No separate splash painting.
for(const img of document.querySelectorAll('.portrait-wrap img')){
  img.draggable=false;
  img.closest('.portrait-wrap').classList.add('in-game-model');
}
