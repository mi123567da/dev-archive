export class Sound {
  constructor() {
    this.ctx = null;
    this.enabled = true;
    this.ready = false;
  }

  ensure() {
    if (this.ctx) {
      if (this.ctx.state === 'suspended') this.ctx.resume();
      return;
    }
    const AC = window.AudioContext || window.webkitAudioContext;
    if (!AC) return;
    const ctx = new AC();
    this.ctx = ctx;

    this.master = ctx.createGain();
    this.master.gain.value = this.enabled ? 0.85 : 0;
    this.master.connect(ctx.destination);

    const buf = ctx.createBuffer(1, ctx.sampleRate * 2, ctx.sampleRate);
    const data = buf.getChannelData(0);
    for (let i = 0; i < data.length; i++) data[i] = Math.random() * 2 - 1;
    this.noiseBuf = buf;

    // rain hiss
    const rainSrc = ctx.createBufferSource();
    rainSrc.buffer = buf;
    rainSrc.loop = true;
    const rainFilter = ctx.createBiquadFilter();
    rainFilter.type = 'lowpass';
    rainFilter.frequency.value = 1100;
    this.rainGain = ctx.createGain();
    this.rainGain.gain.value = 0.05;
    rainSrc.connect(rainFilter).connect(this.rainGain).connect(this.master);
    rainSrc.start();

    // river/leat rumble
    const waterSrc = ctx.createBufferSource();
    waterSrc.buffer = buf;
    waterSrc.loop = true;
    waterSrc.playbackRate.value = 0.7;
    const waterFilter = ctx.createBiquadFilter();
    waterFilter.type = 'bandpass';
    waterFilter.frequency.value = 420;
    waterFilter.Q.value = 0.7;
    this.waterGain = ctx.createGain();
    this.waterGain.gain.value = 0.022;
    waterSrc.connect(waterFilter).connect(this.waterGain).connect(this.master);
    waterSrc.start();

    this.ready = true;
  }

  setEnabled(on) {
    this.enabled = on;
    if (this.master) {
      this.master.gain.linearRampToValueAtTime(on ? 0.85 : 0, this.ctx.currentTime + 0.2);
    }
  }

  blip(freq = 620) {
    if (!this.ready) return;
    const ctx = this.ctx;
    const osc = ctx.createOscillator();
    const g = ctx.createGain();
    osc.type = 'triangle';
    osc.frequency.setValueAtTime(freq, ctx.currentTime);
    osc.frequency.exponentialRampToValueAtTime(freq * 0.72, ctx.currentTime + 0.09);
    g.gain.setValueAtTime(0.045, ctx.currentTime);
    g.gain.exponentialRampToValueAtTime(0.001, ctx.currentTime + 0.12);
    osc.connect(g).connect(this.master);
    osc.start();
    osc.stop(ctx.currentTime + 0.13);
  }

  chime() {
    if (!this.ready) return;
    const ctx = this.ctx;
    const notes = [523.25, 659.25, 783.99, 1046.5];
    notes.forEach((f, i) => {
      const t0 = ctx.currentTime + i * 0.16;
      const osc = ctx.createOscillator();
      const g = ctx.createGain();
      osc.type = 'sine';
      osc.frequency.value = f;
      g.gain.setValueAtTime(0.0001, t0);
      g.gain.exponentialRampToValueAtTime(0.05, t0 + 0.04);
      g.gain.exponentialRampToValueAtTime(0.001, t0 + 1.4);
      osc.connect(g).connect(this.master);
      osc.start(t0);
      osc.stop(t0 + 1.5);
    });
  }

  creak() {
    if (!this.ready) return;
    const ctx = this.ctx;
    const osc = ctx.createOscillator();
    const g = ctx.createGain();
    osc.type = 'sawtooth';
    osc.frequency.setValueAtTime(70, ctx.currentTime);
    osc.frequency.linearRampToValueAtTime(120, ctx.currentTime + 0.5);
    osc.frequency.linearRampToValueAtTime(95, ctx.currentTime + 1.4);
    const f = ctx.createBiquadFilter();
    f.type = 'lowpass';
    f.frequency.value = 320;
    g.gain.setValueAtTime(0.0001, ctx.currentTime);
    g.gain.exponentialRampToValueAtTime(0.05, ctx.currentTime + 0.25);
    g.gain.exponentialRampToValueAtTime(0.001, ctx.currentTime + 1.6);
    osc.connect(f).connect(g).connect(this.master);
    osc.start();
    osc.stop(ctx.currentTime + 1.7);
  }

  setEnding() {
    if (!this.ready) return;
    const t = this.ctx.currentTime;
    this.rainGain.gain.linearRampToValueAtTime(0.014, t + 4);
    this.waterGain.gain.linearRampToValueAtTime(0.035, t + 3);
  }

  reset() {
    if (!this.ready) return;
    const t = this.ctx.currentTime;
    this.rainGain.gain.linearRampToValueAtTime(0.05, t + 0.5);
    this.waterGain.gain.linearRampToValueAtTime(0.022, t + 0.5);
  }
}
