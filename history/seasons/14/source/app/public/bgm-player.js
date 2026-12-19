// Local CC0 recordings; decode as audio buffers to avoid media-element GPU allocation.
// Original synthesized music remains the load-error fallback.
export const TRACKS={town:{title:'Town Theme RPG',file:'town.mp3'},field:{title:'The Field Of Dreams',file:'field.mp3'},explore:{title:'Unexplored Expansion',file:'explore.mp3'},battle:{title:'Fairy Battles',file:'battle.ogg'}};
export function recordingFor(s){return s.boss?'battle':!s.playing||s.camp?'town':['summer','autumn'].includes(s.season)?'explore':'field';}
export function createRecordedMusic(context, mood, onFailure) {
  const master = context.createGain(), buffers = new Map();
  master.gain.value = 0;
  master.connect(context.destination);
  let current = null, wanted = null, serial = 0, destroyed = false, failed = false;

  function load(id) {
    if (!buffers.has(id)) {
      const pending = fetch(`/music/${TRACKS[id].file}`).then(response => {
        if (!response.ok) throw Error(`BGM HTTP ${response.status}`);
        return response.arrayBuffer();
      }).then(data => context.decodeAudioData(data)).catch(error => {
        buffers.delete(id); // Stale failure must not poison a later visit.
        throw error;
      });
      buffers.set(id, pending);
    }
    return buffers.get(id);
  }

  function stop() {
    if (!current) return;
    const { source, gain } = current;
    current = null;
    try { source.stop(); } catch {}
    source.disconnect();
    gain.disconnect();
  }

  function target(state) {
    return state.enabled && !state.hidden && context.state === 'running' && state.volume > 0
      ? recordingFor(state) : null;
  }

  function stillWanted(id, token) {
    if (destroyed || failed || token !== serial || id !== wanted) return false;
    // A mute or scene change may occur between 200 ms polls.
    if (target(mood()) === id) return true;
    update();
    return false;
  }

  async function switchTo(id, token) {
    try {
      const buffer = await load(id);
      if (!stillWanted(id, token)) return;
      const now = context.currentTime;
      const source = context.createBufferSource(), gain = context.createGain();
      source.buffer = buffer;
      source.loop = true;
      source.connect(gain);
      gain.connect(master);
      gain.gain.setValueAtTime(0, now);
      gain.gain.linearRampToValueAtTime(1, now + .65);
      stop();
      current = { id, source, gain };
      source.start();
    } catch (error) {
      if (!stillWanted(id, token)) return;
      failed = true;
      clearInterval(timer);
      stop();
      master.disconnect();
      console.warn('离线配乐加载失败，回退程序化配乐', error?.message);
      onFailure();
    }
  }

  function update() {
    if (destroyed || failed) return;
    const state = mood(), id = target(state);
    master.gain.setTargetAtTime(id ? Math.min(1, state.volume) * (state.rest ? .18 : .35) : 0, context.currentTime, .1);
    if (id === wanted) return;
    wanted = id;
    ++serial; // Includes A (playing) → B (loading) → A and mute during first load.
    if (!id) stop();
    else if (current?.id !== id) switchTo(id, serial);
  }

  const timer = setInterval(update, 200);
  update();
  return {
    update,
    get trackId() { return `cc0-${current?.id || wanted || 'loading'}`; },
    destroy() {
      if (destroyed) return;
      destroyed = true;
      clearInterval(timer);
      ++serial;
      stop();
      buffers.clear();
      master.disconnect();
    },
  };
}
