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
     action('copy', 'play' | 'download' | 'local' | { kind: 'lan', url })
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
  const STANDARD_SOLO = { intent: 'solo', mode: 'solo', companion: true, preset: 'standard' };
  const JOIN = { label: '加入好友房间', sub: '粘贴游戏链接', online: true };
  const MODES = {
    demo: {
      badge: '演示版',
      preset: '舞台演示', time: '03:30', duration: 'PT3M30S', bosses: 4,
      primary: '开始舞台演示',
      play: { intent: 'stage', mode: 'solo', companion: true, preset: 'stage' },
      note: '你扮演影猎，花医 AI 同行 · 本局不计入存档',
      alts: [
        { label: '双人联机', sub: '进入大厅创建房间', online: true, play: { intent: 'online', mode: 'online' } },
        JOIN,
        { label: '单人试玩', sub: '标准局 · 12:00 · 8 位首领', play: STANDARD_SOLO },
      ],
    },
    dev: {
      badge: '开发版',
      preset: '标准征途', time: '12:00', duration: 'PT12M', bosses: 8,
      primary: '进入游戏大厅', play: { intent: 'lobby' },
      note: '选择角色与难度，单人或双人出发',
      soloNote: '选择角色、难度与 AI 同伴',
      alts: [
        { label: '继续上次配置', sub: '优先重连，否则沿用角色与难度', play: { intent: 'continue' } },
        JOIN,
        { label: '单人练习', sub: '标准局 · AI 同行', play: STANDARD_SOLO },
      ],
    },
  };

  const COPY_TOAST = {
    play: '已复制游戏链接。',
    download: '已复制安装包下载链接。',
    local: '已复制本机地址。',
  };

  /* ---------------- 运行态 ---------------- */
  let state = { ready: false, buildMode: bridge?.buildMode };
  let busy = false;
  let appliedMode = '';
  let appliedSolo = false;
  const hostTools = document.querySelector('.host-tools');
  const lanTools = hostTools.querySelector('.lan-tools');
  let shownUrls = [];

  function say(text, isError = false) {
    const el = $('message');
    el.textContent = text;
    el.title = text;
    el.classList.toggle('is-error', isError);
  }

  function applyMode(mode, solo) {
    appliedMode = mode;
    appliedSolo = solo;
    const conf = MODES[mode];
    document.body.classList.toggle('mode-demo', mode === 'demo');
    document.body.classList.toggle('mode-dev', mode === 'dev');
    document.body.classList.toggle('solo-edition', solo);
    $('build-badge').textContent = conf.badge;
    $('saves').hidden = mode === 'demo';
    document.querySelector('[data-panel="profile"]').title = mode === 'demo' ? '临时档案（本次试玩改名）' : '玩家档案（改名与恢复档案）';
    $('lecture-key').hidden = mode !== 'demo';
    $('preset-name').textContent = conf.preset;
    $('run-time').textContent = conf.time;
    $('run-time').dateTime = conf.duration;
    $('boss-count').textContent = conf.bosses;
    $('primary-label').textContent = conf.primary;
    $('primary-note').textContent = solo && conf.soloNote ? conf.soloNote : conf.note;

    conf.alts.forEach((alt, index) => {
      const btn = $('alt-' + (index + 1));
      btn.querySelector('.btn-secondary__label').textContent = alt.label;
      btn.querySelector('.btn-secondary__sub').textContent = alt.sub;
      btn.hidden = solo && !!alt.online;
    });
    if (solo) {
      hostTools.open = false;
      toggleJoin(false);
    }
  }

  function paint() {
    const s = state;
    const mode = (s.buildMode || bridge?.buildMode || previewMode) === 'demo' ? 'demo' : 'dev';
    const solo = s.internetAvailable === false || s.edition === 'solo';
    if (mode !== appliedMode || solo !== appliedSolo) applyMode(mode, solo);

    if (s.version) {
      const usage = mode === 'demo' ? '演示版 · 临时进度' : solo ? '开发版 · 单机' : '开发版 · 本机存档';
      $('edition').textContent = usage + ' · v' + String(s.version);
    }

    const status = $('status');
    const info = s.tunnelStatus || '';
    const connecting = /^(正在建立|通道仍在连接)/.test(info);
    status.hidden = solo || !info || info === '尚未开启互联网联机';
    status.title = info;
    $('status-text').textContent = info.startsWith('互联网通道已连接')
      ? '已连接 · 在房主工具复制链接' : info;
    status.classList.toggle('is-online', !!s.publicUrl && !connecting);

    $('public-url').value = s.publicUrl || '';
    $('download-url').value = s.downloadUrl || '';
    $('host-download').hidden = !s.downloadUrl;
    $('download-hint').hidden = !s.publicUrl || !!s.downloadUrl;
    $('copy-play').disabled = !s.publicUrl || busy;
    $('copy-download').disabled = !s.downloadUrl || busy;

    const idle = !s.ready || busy;
    $('primary').disabled = idle;
    document.querySelectorAll('.btn-secondary, .tile[data-panel]').forEach(btn => {
      btn.disabled = idle || btn.hidden;
    });
    $('internet').disabled = idle || solo || connecting || !!s.publicUrl;
    $('saves').disabled = busy;
    $('join').disabled = idle || solo;
    $('friend-url').disabled = idle || solo;

    paintLan(solo || idle);
  }

  function paintLan(disabled) {
    const lan = $('lan');
    const urls = Array.isArray(state.lan) ? state.lan : [];
    $('lan-refresh').disabled = disabled || !bridge;
    const hint = !bridge ? '请在桌面启动器查看本机地址。'
      : !state.ready ? '正在读取本机地址…'
      : !urls.length ? '未找到局域网地址。两台设备连上同一无线或有线网络后，点“刷新地址”。'
      : '先复制与好友同一网络的地址，建房后另发房间码。无需开启公网。';
    if ($('lan-hint').textContent !== hint) $('lan-hint').textContent = hint;
    // Keep each input alive through a busy repaint so selection and keyboard focus survive.
    if (urls.length !== shownUrls.length || urls.some((url, i) => url !== shownUrls[i])) {
      shownUrls = urls.slice();
      lan.replaceChildren(...urls.map((url, i) => {
        const row = document.createElement('div');
        row.className = 'link-row';
        const input = document.createElement('input');
        input.readOnly = true;
        input.spellcheck = false;
        input.value = url;
        input.setAttribute('aria-label', '局域网地址 ' + (i + 1));
        input.addEventListener('click', () => input.select());
        const copy = document.createElement('button');
        copy.type = 'button';
        copy.textContent = '复制';
        copy.setAttribute('aria-label', '复制局域网地址 ' + (i + 1) + '，' + url);
        copy.addEventListener('click', () => run('copy', { kind: 'lan', url }));
        row.append(input, copy);
        return row;
      }));
    }
    lan.querySelectorAll('button').forEach(button => { button.disabled = disabled; });
  }

  /* ---------------- 调用主进程 ---------------- */
  function previewState() {
    return {
      ready: true,
      internetAvailable: !previewSolo,
      edition: previewSolo ? 'solo' : 'online',
      buildMode: previewMode || 'dev',
      tunnelStatus: '浏览器预览 · 桌面功能不可用',
      lan: [],
      version: '2.1.0',
    };
  }

  async function run(name, value) {
    if (busy) return;
    const origin = document.activeElement;
    const lanUrl = name === 'copy' && value?.kind === 'lan' ? value.url : '';
    let failed = false;
    busy = true;
    say('');
    paint();
    try {
      if (!bridge) {
        if (name !== 'state') say('浏览器预览中，请在桌面启动器使用此功能。');
        state = previewState();
      } else {
        state = await bridge.action(name, value);
        if (state.error) {
          failed = true;
          say(state.error, true);
        }
        else if (lanUrl) say('已复制 ' + lanUrl);
        else if (name === 'copy') say(COPY_TOAST[value] || '已复制到剪贴板。');
        else if (name === 'saves') say('已打开存档文件夹。');
      }
    } catch (e) {
      failed = true;
      say(e.message || '操作失败，请重试。', true);
    } finally {
      busy = false;
      paint();
      if (failed && lanUrl && hostTools.open && lanTools.open) {
        const row = [...$('lan').querySelectorAll('input')].find(input => input.value === lanUrl);
        if (row && (document.activeElement === document.body || document.activeElement === origin)) {
          row.focus();
          row.select();
          say('复制失败，已选中该地址。按 Ctrl+C 手动复制。', true);
        } else if (!row && document.activeElement === document.body) {
          $('lan-refresh').focus({ preventScroll: true });
        }
      }
      // disabled 会让 Chromium 将焦点退回 body。用户已移到别处时不抢焦点。
      if (document.activeElement === document.body && origin !== document.body) {
        if (name === 'join' && !$('join-bar').hidden) $('friend-url').focus();
        else if (name === 'internet' && origin.disabled) hostTools.querySelector('summary').focus();
        else origin.focus({ preventScroll: true });
      }
    }
  }

  /* ---------------- 加入房间输入条 ---------------- */
  function toggleJoin(open = $('join-bar').hidden) {
    $('join-bar').hidden = !open;
    $('alt-2').setAttribute('aria-expanded', String(open));
    say('');
    if (open) {
      hostTools.open = false;
      $('friend-url').focus();
    }
  }

  function closeJoin() {
    toggleJoin(false);
    $('alt-2').focus();
  }

  function submitJoin() {
    if ($('join').disabled) return;
    const input = $('friend-url');
    const url = input.value.trim();
    if (!url || !input.validity.valid || !/^https?:\/\//i.test(url)) {
      say(url ? '请粘贴以 http:// 或 https:// 开头的游戏链接。' : '请先粘贴好友发来的游戏链接。', true);
      input.focus();
      return;
    }
    run('join', url);
  }

  /* ---------------- 绑定 ---------------- */
  function bind() {
    $('primary').addEventListener('click', () => run('play', MODES[appliedMode].play));
    ['alt-1', 'alt-2', 'alt-3'].forEach((id, index) => {
      $(id).addEventListener('click', () => {
        const alt = MODES[appliedMode].alts[index];
        if (alt.play) run('play', alt.play);
        else toggleJoin();
      });
    });
    $('join').addEventListener('click', submitJoin);
    $('join-close').addEventListener('click', closeJoin);
    $('friend-url').addEventListener('input', () => say(''));
    $('friend-url').addEventListener('keydown', e => {
      if (e.key === 'Enter' && !e.isComposing && !e.repeat) {
        e.preventDefault();
        submitJoin();
      }
    });

    $('internet').addEventListener('click', () => run('internet'));
    $('copy-play').addEventListener('click', () => run('copy', 'play'));
    $('copy-download').addEventListener('click', () => run('copy', 'download'));
    $('lan-refresh').addEventListener('click', () => run('state'));
    $('saves').addEventListener('click', () => run('saves'));
    document.querySelectorAll('.tile[data-panel]').forEach(tile => {
      tile.addEventListener('click', () => run('play', { panel: tile.dataset.panel }));
    });

    hostTools.addEventListener('toggle', () => {
      if (hostTools.open && !$('join-bar').hidden) toggleJoin(false);
      if (hostTools.open && lanTools.open && bridge) run('state');
    });
    lanTools.addEventListener('toggle', () => {
      if (hostTools.open && lanTools.open && bridge) run('state');
    });
    document.addEventListener('focusin', e => {
      if (hostTools.open && !hostTools.contains(e.target)) hostTools.open = false;
    });
    document.addEventListener('keydown', e => {
      if (e.key !== 'Escape' || e.isComposing) return;
      if (hostTools.open) {
        hostTools.open = false;
        hostTools.querySelector('summary').focus();
      } else if (!$('join-bar').hidden) closeJoin();
    });

    bridge?.onState?.(next => {
      state = next;
      if (next.error) say(next.error, true);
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
    function firstGesture(e) {
      if (e.type === 'keydown' && (e.isComposing || e.key === 'Tab' || e.key === 'Escape')) return;
      document.removeEventListener('pointerdown', firstGesture);
      document.removeEventListener('keydown', firstGesture);
      if (on && !btn.contains(e.target)) bgm.play().catch(() => {});
    }
    document.addEventListener('pointerdown', firstGesture);
    document.addEventListener('keydown', firstGesture);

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
  bind();
  initMusic();
  initFx();
  paint();
  run('state');
})();
