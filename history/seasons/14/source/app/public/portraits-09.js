// The roster uses a separate, foot-aligned portrait for each combat role.
for(const img of document.querySelectorAll('.portrait-wrap img')){
  img.draggable=false;
  img.closest('.portrait-wrap').classList.add('in-game-model');
}
