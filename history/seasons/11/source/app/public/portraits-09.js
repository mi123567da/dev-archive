// Use the shared texture only in character selection. Keep the old art if decode fails.
(() => {
 const grid = document.querySelector('.hero-art');
 if (!grid) return;
 const keys = ['shade','bloom','gale','blade'];
 const cuts = [
  [[0,0],[0,818]],
  [[492,0],[506,192],[487,232],[464,276],[451,354],[442,472],[417,530],[437,818]],
  [[964,0],[956,164],[888,259],[866,350],[862,467],[875,532],[871,629],[869,818]],
  [[1410,0],[1411,339],[1384,414],[1367,494],[1367,614],[1418,818]],
  [[1922,0],[1922,818]]
 ];
 const faces = [228,707,1191,1675];
 const paper = ['#48344e','#485773','#335054','#653b30'];
 const atlas = new Image();
 atlas.onload = () => {
  if(atlas.naturalWidth!==1922 || atlas.naturalHeight!==818) return;
  keys.forEach((key,i)=>{
   const original = document.querySelector('#portrait-'+key);
   if(!original || original.nextElementSibling?.classList.contains('field-portrait'))return;
   const card=original.closest('.portrait-wrap');
   const canvas=document.createElement('canvas');
   canvas.className='field-portrait';
   canvas.setAttribute('aria-hidden','true');
   canvas.width=620;canvas.height=858;
   const c=canvas.getContext('2d');
   if(!c)return;
   c.translate(310-faces[i],20);
   c.beginPath();
   for(const [x,y] of cuts[i].concat([...cuts[i+1]].reverse())) c.lineTo(x,y);
   c.closePath(); c.clip(); c.drawImage(atlas,0,0);
   card.style.setProperty('--wash',paper[i]);
   original.after(canvas);
   card.classList.add('field-ready');
  });
 };
 atlas.src='/assets/party-09.png';
})();