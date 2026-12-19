/* ============================================================================
   四季同行 · 出发营地（桌面启动器）· launcher.js
   ----------------------------------------------------------------------------
   与 desktop/main.cjs 的契约（务必保持一致）：
     state()  → { ready, localUrl, publicUrl, internetAvailable, edition,
                  buildMode, buildLabel, tunnelStatus, downloadUrl,
                  lan[], dataDir, version }            // 失败时附带 error
     action('play', { intent, mode, room, companion, preset } | { panel })
              → openGame(localUrl, arg)：intent/mode/room/companion/preset 写入 query，
                panel 写入 hash（#forge / #bestiary / #profile）
                preset: 'standard' → 12:00 标准局；'stage' → 03:30 舞台局
     action('join', url)        加入好友房间（需要 internetAvailable）
     action('internet')         开启公网通道
     action('copy', 'play' | 'download' | 'local' | 'lan')
     action('saves')            打开存档文件夹
   浏览器直接预览：?build=demo / ?build=dev 观察两套入口，?solo=1 观察单机精简版。
   ========================================================================== */

(() => {
  'use strict';

  const $ = id => document.getElementById(id);
  const bridge = window.seasonsDesktop || null;
  const params = new URLSearchParams(location.search);
  const previewMode = ['demo', 'dev'].includes(params.get('build')) ? params.get('build') : '';
  const previewSolo = params.get('solo') === '1';

  /* ---------------- 版本入口文案（严格按 buildMode 区分） ---------------- */
  const MODES = {
    demo: {
      badge: '演示版 · 课堂展示',
      primary: '开始 5 分钟舞台演示',
      note: '已预配 影猎 + 花医 AI 同伴 · 3分30秒紧凑节奏 · 按 F9/F1–F7 舞台导控 · 零存档污染',
      alts: [
        { label: '双人联机互动', sub: '创建双人房间 · 邀请现场同学加入', play: { intent: 'online', mode: 'online' } },
        { label: '加入好友房间', sub: '粘贴好友发来的游戏链接', join: true },
        { label: '自由试玩（标准局）', sub: '体验完整 12 分钟四季征途', play: { intent: 'solo', mode: 'solo', companion: true, preset: 'standard' } },
      ],
    },
    dev: {
      badge: '开发版',
      primary: '开始游戏',
      note: '完整 12 分钟四季征途 · 联机双人 / 单人 AI 协战 · 按 F8 开关开发者调试',
      alts: [
        { label: '继续上次配置', sub: '优先重连活跃房间，或沿用上次角色难度', play: { intent: 'continue' } },
        { label: '加入房间', sub: '粘贴好友发来的游戏地址', join: true },
        { label: '单人练习 · AI 同行', sub: '携 AI 伙伴练习操作与四季协作技', play: { intent: 'solo', mode: 'solo', companion: true, preset: 'standard' } },
      ],
    },
  };

  // 主按钮点名舞台节奏，备选按钮点名标准节奏：preset 必须显式传给主进程。
  const DEMO_PRIMARY = { intent: 'stage', mode: 'solo', companion: true, preset: 'stage' };
  const DEV_PRIMARY = { intent: 'lobby' };

  const COPY_TOAST = {
    play: '游戏链接已复制，可以发给朋友。',
    download: '安装包下载链接已复制，可以发给朋友。',
    local: '本机地址已复制。',
    lan: '局域网地址已复制。',
  };

  /* ---------------- 运行态 ---------------- */
  // 占位 state：首帧就把入口收成"待命"，避免状态到达前的空白点击
  let state = { ready: false };
  let busy = false;
  let appliedMode = '';
  let toast = '';
  let toastError = false;

  const modeOf = s => {
    if (previewMode) return previewMode;
    return s && s.buildMode === 'demo' ? 'demo' : 'dev';
  };

  const shortVersion = v => {
    const parts = String(v || '').split('.').filter(Boolean);
    if (!parts.length) return '2.0';
    return parts.slice(0, 2).join('.');
  };

  function say(text, isError) {
    toast = text || '';
    toastError = !!isError;
    const el = $('message');
    if (!el) return;
    el.textContent = toast;
    el.title = toast;
    el.classList.toggle('is-error', toastError);
  }

  /* ---------------- 按 buildMode 装配入口 ---------------- */
  function applyMode(mode) {
    appliedMode = mode;
    const conf = MODES[mode] || MODES.dev;
    document.body.classList.toggle('mode-demo', mode === 'demo');
    document.body.classList.toggle('mode-dev', mode !== 'demo');

    $('primary-label').textContent = conf.primary;
    $('primary-note').textContent = conf.note;

    conf.alts.forEach((alt, index) => {
      const btn = $('alt-' + (index + 1));
      if (!btn) return;
      btn.querySelector('.btn-secondary__label').textContent = alt.label;
      btn.querySelector('.btn-secondary__sub').textContent = alt.sub;
      btn.dataset.join = alt.join ? '1' : '';
      btn.setAttribute('aria-label', alt.label + ' · ' + alt.sub);
    });

    $('alt-2').setAttribute('aria-expanded', String(!$('join-bar').hidden));
  }

  /* ---------------- 渲染 ---------------- */
  function paint() {
    const s = state;
    if (!s) return;

    const mode = modeOf(s);
    if (mode !== appliedMode) applyMode(mode);

    const solo = s.internetAvailable === false;
    document.body.classList.toggle('solo-edition', solo);

    // 真实 state 抵达后才写版本信息，避免首帧闪一下不准确的版号
    if (s.buildMode) {
      $('build-badge').textContent = mode === 'demo' ? MODES.demo.badge : '开发版 · v' + shortVersion(s.version);
      $('edition').textContent = 'Windows 免安装 · ' + (solo ? '单机精简版' : '联机完整版') + ' · v' + shortVersion(s.version);
    }

    const status = $('status');
    $('status-text').textContent = s.tunnelStatus || '营地待命';
    status.title = s.tunnelStatus || '营地待命';
    status.classList.toggle('is-online', !!s.publicUrl);

    $('public-url').value = s.publicUrl || '';
    $('download-url').value = s.downloadUrl || '';
    const hasDownload = !!s.downloadUrl;
    $('host-download').hidden = !hasDownload;
    $('download-hint').hidden = hasDownload;
    $('copy-play').disabled = !s.publicUrl || busy;
    $('copy-download').disabled = !hasDownload || busy;

    const idle = !s.ready || busy;
    $('primary').disabled = idle;
    $('alt-1').disabled = idle;
    $('alt-3').disabled = idle;
    $('alt-2').disabled = idle || solo;
    document.querySelectorAll('.tile[data-panel]').forEach(t => { t.disabled = idle; });

    $('internet').disabled = idle || solo || !!s.publicUrl;
    $('saves').disabled = busy;
    $('join').disabled = idle || solo;
    $('friend-url').disabled = solo || busy;

    const lan = $('lan');
    lan.replaceChildren(...(Array.isArray(s.lan) ? s.lan : []).map(url => {
      const line = document.createElement('div');
      line.textContent = url;
      return line;
    }));
    if (!lan.childElementCount) {
      const empty = document.createElement('div');
      empty.textContent = solo ? '单机精简版不含局域网入口' : '开启互联网联机或使用同一 Wi-Fi 时显示';
      lan.replaceChildren(empty);
    }

    if (s.error) say(s.error, true);

    $('message').textContent = toast;
    $('message').classList.toggle('is-error', toastError);
  }

  /* ---------------- 调用主进程 ---------------- */
  function previewState() {
    const mode = previewMode || 'dev';
    return {
      ready: true,
      localUrl: '',
      publicUrl: '',
      internetAvailable: !previewSolo,
      edition: previewSolo ? 'solo' : 'online',
      buildMode: mode,
      buildLabel: mode === 'demo' ? '演示版' : '开发版',
      tunnelStatus: '浏览器预览模式 · 桌面功能不可用',
      downloadUrl: '',
      lan: previewSolo ? [] : ['http://192.0.2.16:3210'],
      dataDir: '',
      version: '2.0.0',
    };
  }

  async function run(name, value) {
    if (busy) return;
    busy = true;
    say('');
    paint();
    try {
      if (!bridge) {
        if (name !== 'state') say('浏览器预览模式：该功能需要在桌面启动器中运行。');
        state = previewState();
      } else {
        state = await bridge.action(name, value);
        if (name === 'copy' && state && !state.error) say(COPY_TOAST[value] || '已复制到剪贴板。');
        if (name === 'internet' && state && !state.error) say('正在建立互联网通道，通常需要 10–40 秒…');
        if (name === 'saves' && state && !state.error) say('已打开存档文件夹。');
      }
    } catch (e) {
      say((e && e.message) || '操作失败，请重试。', true);
    } finally {
      busy = false;
      paint();
    }
  }

  /* ---------------- 加入房间输入条 ---------------- */
  function toggleJoin(force) {
    const bar = $('join-bar');
    const open = typeof force === 'boolean' ? force : bar.hidden;
    bar.hidden = !open;
    $('alt-2').setAttribute('aria-expanded', String(open));
    // 两个浮层互斥，避免同时展开时互相遮挡
    const hostTools = document.querySelector('.host-tools');
    if (open && hostTools && hostTools.open) hostTools.open = false;
    if (open) $('friend-url').focus();
  }

  function submitJoin() {
    const url = $('friend-url').value.trim();
    if (!url) {
      say('请先粘贴好友发来的游戏地址，例如 https://xxx.trycloudflare.com', true);
      $('friend-url').focus();
      return;
    }
    run('join', url);
  }

  /* ---------------- 绑定 ---------------- */
  function bind() {
    $('primary').addEventListener('click', () => {
      run('play', appliedMode === 'demo' ? DEMO_PRIMARY : DEV_PRIMARY);
    });

    ['alt-1', 'alt-3'].forEach(id => {
      $(id).addEventListener('click', () => {
        const conf = MODES[appliedMode] || MODES.dev;
        const alt = conf.alts[id === 'alt-1' ? 0 : 2];
        if (alt && alt.play) run('play', alt.play);
      });
    });

    $('alt-2').addEventListener('click', () => toggleJoin());
    $('join').addEventListener('click', submitJoin);
    $('join-close').addEventListener('click', () => toggleJoin(false));
    $('friend-url').addEventListener('keydown', e => {
      if (e.key === 'Enter') submitJoin();
    });

    $('internet').addEventListener('click', () => run('internet'));
    $('copy-play').addEventListener('click', () => run('copy', 'play'));
    $('copy-download').addEventListener('click', () => run('copy', 'download'));
    $('saves').addEventListener('click', () => run('saves'));

    document.querySelectorAll('.tile[data-panel]').forEach(tile => {
      tile.addEventListener('click', () => run('play', { panel: tile.dataset.panel }));
    });

    const hostTools = document.querySelector('.host-tools');
    hostTools?.addEventListener('toggle', () => {
      if (hostTools.open) toggleJoin(false);
    });

    document.addEventListener('keydown', e => {
      if (e.key !== 'Escape') return;
      if (!$('join-bar').hidden) toggleJoin(false);
      if (hostTools && hostTools.open) hostTools.open = false;
    });

    bridge?.onState?.(next => {
      state = next;
      paint();
    });
  }

  /* ---------------- 营地音乐 ---------------- */
  function initMusic() {
    const bgm = $('bgm-audio');
    const btn = $('music-btn');
    if (!bgm || !btn) return;

    const KEY = 'seasons-together-music';
    const read = () => {
      try {
        return localStorage.getItem(KEY);
      } catch {
        return null;
      }
    };
    const write = value => {
      try { localStorage.setItem(KEY, value); } catch { /* 忽略无存储环境 */ }
    };

    let on = read() !== 'off';
    bgm.volume = 0.35;

    const paintMusic = () => {
      btn.classList.toggle('is-on', on);
      btn.setAttribute('aria-pressed', String(on));
      btn.title = on ? '营地音乐 · 开（点击关闭）' : '营地音乐 · 关（点击开启）';
    };

    btn.addEventListener('click', () => {
      on = !on;
      write(on ? 'on' : 'off');
      paintMusic();
      if (on) bgm.play().catch(() => {});
      else bgm.pause();
    });

    // 首次交互后再播放：符合浏览器/Electron 的自动播放策略
    document.addEventListener('pointerdown', function firstGesture() {
      document.removeEventListener('pointerdown', firstGesture);
      if (on) bgm.play().catch(() => {});
    });

    paintMusic();
  }

  /* ---------------- 四季微粒（尊重 prefers-reduced-motion） ---------------- */
  function initFx() {
    const canvas = $('launcher-fx');
    if (!canvas) return;
    const ctx = canvas.getContext('2d');
    if (!ctx) return;

    const reduce = window.matchMedia('(prefers-reduced-motion: reduce)');

    /* 春樱淡粉 / 夏萤暖金 / 秋枫绯橙 / 冬雪霜白 */
    const SEASONS = [
      { color: '#f7c9d9', radius: [1.1, 2.4], speed: [9, 19], alpha: [.16, .4], sway: [9, 26], drift: [-7, 5] },
      { color: '#f7d489', radius: [0.9, 1.9], speed: [6, 13], alpha: [.14, .34], sway: [14, 40], drift: [-4, 4] },
      { color: '#e88c5c', radius: [1.3, 2.7], speed: [13, 27], alpha: [.13, .3], sway: [16, 44], drift: [-9, 6] },
      { color: '#e8f2f7', radius: [0.8, 2.0], speed: [7, 15], alpha: [.12, .3], sway: [6, 20], drift: [-3, 3] },
    ];

    let width = 0;
    let height = 0;
    let dpr = 1;
    let parts = [];
    let raf = 0;
    let prev = 0;
    let clock = 0;

    const rand = (min, max) => min + Math.random() * (max - min);

    function spawn(initial) {
      const spec = SEASONS[(Math.random() * SEASONS.length) | 0];
      return {
        color: spec.color,
        x: rand(0, width),
        y: initial ? rand(0, height) : rand(-height * 0.12, -8),
        r: rand(spec.radius[0], spec.radius[1]),
        vy: rand(spec.speed[0], spec.speed[1]),
        vx: rand(spec.drift[0], spec.drift[1]),
        alpha: rand(spec.alpha[0], spec.alpha[1]),
        swayAmp: rand(spec.sway[0], spec.sway[1]),
        swaySpeed: rand(0.25, 0.75),
        phase: Math.random() * Math.PI * 2,
      };
    }

    function resize() {
      dpr = Math.min(window.devicePixelRatio || 1, 2);
      width = window.innerWidth;
      height = window.innerHeight;
      canvas.width = Math.max(1, Math.round(width * dpr));
      canvas.height = Math.max(1, Math.round(height * dpr));
      ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
      const target = Math.round(Math.min(48, Math.max(20, (width * height) / 34000)));
      if (parts.length > target) parts.length = target;
      while (parts.length < target) parts.push(spawn(true));
    }

    function draw() {
      ctx.clearRect(0, 0, width, height);
      for (const p of parts) {
        // 横向摆动与下落叠加，让微粒像花瓣/流萤而不是雨点
        const wobble = Math.sin(clock * p.swaySpeed + p.phase) * p.swayAmp * 0.5;
        ctx.globalAlpha = p.alpha;
        ctx.fillStyle = p.color;
        ctx.beginPath();
        ctx.arc(p.x + wobble, p.y, p.r, 0, Math.PI * 2);
        ctx.fill();
      }
      ctx.globalAlpha = 1;
    }

    function step(now) {
      const dt = Math.min(0.05, (now - prev) / 1000 || 0.016);
      prev = now;
      clock += dt;
      for (const p of parts) {
        p.y += p.vy * dt;
        p.x += p.vx * dt;
        if (p.y - p.r > height + 12 || p.x < -40 || p.x > width + 40) {
          Object.assign(p, spawn(false));
        }
      }
      draw();
      raf = requestAnimationFrame(step);
    }

    function start() {
      stop();
      resize();
      draw();
      if (reduce.matches) return;
      prev = performance.now();
      raf = requestAnimationFrame(step);
    }

    function stop() {
      if (raf) cancelAnimationFrame(raf);
      raf = 0;
    }

    start();
    window.addEventListener('resize', () => {
      stop();
      start();
    });
    document.addEventListener('visibilitychange', () => {
      if (document.hidden) stop();
      else start();
    });
    reduce.addEventListener?.('change', start);
  }

  /* ---------------- 启动 ---------------- */
  applyMode(previewMode || 'dev');
  bind();
  initMusic();
  initFx();
  paint();
  run('state');
})();
