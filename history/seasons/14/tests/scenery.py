"""Offline renderer regression. Run with python -B tests/scenery.py."""
from contextlib import closing
from ui import check, demo, sync_playwright

# Append a test handle only to the in-memory browser response. The demo stays in
# the lobby. Run one real frame at a time without advancing the simulation.
PROBE = """
window.sceneReady = () => online && artReady && !!winterTrail;
window.finishTerrain = () => winterTrail.settled;
window.sceneFrame = (place, lead, robe='shade') => {
  show('game-screen');
  const tree = winterTrail.props.find(t => t.id === 'tree-54');
  const site = catalog.explorationSites.find(s => s.season === 'spring');
  const [x,y] = place==='snow' ? [1640,2140] : place==='pine' ? [tree.x+12,tree.y-57] : [site.x+18,site.y-5];
  const base = {skills:[],runGear:{},hp:100,maxHp:120,choices:[],name:'test',character:'shade'};
  const p = {...base, id:playerId, x:x-188, y:y-40, inCamp:true};
  const ally = {...base,id:'ally',x:x+lead,y,character:robe};
  const now=6500;
  previousFrame=now-16;
  lastSnapshotAt=lastMinimap=now;
  state={status:'playing',stage:0,world:WORLD,players:[p,ally],time:6,enemies:[],
         effects:[],projectiles:[],pets:[],pickups:[],monuments:[]};
  camera.x=p.x;camera.y=p.y;
  motion.clear();
  motion.ingest([p,{...ally,x}],now-150,{localId:playerId});
  motion.jitter=90;
  motion.ingest([p,ally],now,{localId:playerId});
  const draw=drawPlayer;
  // For snow compare the underlying terrain only, with no sprite painted.
  if(place==='snow')drawPlayer=()=>{};
  try {frame(now);} finally {drawPlayer=draw;state=null;}
  if (motion.tracks.get(ally.id).x!==x || ally.x!==x+lead) throw Error('invalid interpolation fixture');
  const scale=effectiveScale();
  const cx=innerWidth/2+188*scale,cy=innerHeight/2+40*scale;
  if(place==='snow'){
    const sample=dx=>ctx.getImageData(cx+dx*scale,cy-36*scale,1,1).data[1];
    return [sample(0),sample(70)];
  }
  const pixels=ctx.getImageData(cx-60*scale,cy-80*scale,120*scale,94*scale).data;
  if (!lead) {window.referencePixels=pixels;return;}
  let changed=0;
  for (let i=0;i<pixels.length;i+=4) {
    if (Math.abs(pixels[i+1]-window.referencePixels[i+1])>3) changed++;
  }
  return changed;
};
"""


def verify():
    with demo() as url, sync_playwright() as pw, closing(pw.chromium.launch(headless=True)) as browser:
        base = url.partition('?')[0]
        page = browser.new_page(service_workers='block', reduced_motion='reduce')

        def local(route):
            if not route.request.url.startswith(base):
                return route.abort()
            if route.request.url == base + 'app.js':
                response = route.fetch()
                source = response.text().replace('requestAnimationFrame(frame);', '')
                return route.fulfill(response=response, body=source+PROBE)
            route.continue_()

        page.route('**/*', local)
        page.goto(base+'?nopostfx')
        page.wait_for_function('() => window.sceneReady?.()')
        check(page.evaluate('finishTerrain()') == 9, 'missing field cell')
        failures = []
        for width, height in [(960, 540), (1600, 900)]:
            page.set_viewport_size(dict(width=width, height=height))
            for place in ('pine', 'site'):
                changed = page.evaluate('p=>{sceneFrame(p,0);return sceneFrame(p,135)}', place)
                print(f'{width}x{height} {place}: {changed} changed pixels')
                if changed:
                    failures.append(place)
            reference, far = page.evaluate("()=>sceneFrame('snow',0)")
            for robe in ('bloom','gale'):
                center, edge = page.evaluate("r=>sceneFrame('snow',0,r)", robe)
                print(f'{width}x{height} {robe}: snow green channel {reference} -> {center}, outside {far} -> {edge}')
                if reference-center<25 or far!=edge:
                    failures.append(robe)
        check(not failures, 'Scenery visibility regression: '+', '.join(failures))


if __name__ == '__main__':
    verify()
