const { app, BrowserWindow, ipcMain, clipboard, shell, dialog, session } = require('electron');
const crypto = require('node:crypto');
const fs = require('node:fs');
const path = require('node:path');
const os = require('node:os');
const { isIPv4 } = require('node:net');
const { pathToFileURL } = require('node:url');
const { spawn } = require('node:child_process');

const root = path.resolve(__dirname, '..');
const metadata = require('../package.json');
const edition = metadata.seasonsEdition || 'online';
const internetAvailable = edition !== 'solo';
// 打包态只认包内 package.json 的 seasonsBuild，避免本机残留的 SEASONS_BUILD 串味；
// 开发未打包态允许环境变量覆盖，方便同机一次拉起两套入口做对照测试。
const envBuild = app.isPackaged ? '' : String(process.env.SEASONS_BUILD || '');
const rawBuild = String(envBuild || metadata.seasonsBuild || 'dev').toLowerCase();
const seasonsBuild = rawBuild === 'demo' ? 'demo' : 'dev';
const buildLabel = seasonsBuild === 'demo' ? '演示版' : '开发版';
const appTitle = `四季同行 · ${buildLabel}`;
const zipName = `四季同行-${metadata.version}-${buildLabel}-Windows-x64.zip`;
const qaDir = process.env.SEASONS_QA_DATA;

// 关键防坑：必须在 requestSingleInstanceLock() 之前完成 setName 与 setPath('userData')，
// 确保开发版与演示版拥有独立档案目录与单实例锁，支持双开互不抢锁。
const profileDirName = seasonsBuild === 'demo' ? 'seasons-together-demo' : 'seasons-together-dev';
const userDataPath = qaDir ? path.resolve(qaDir, seasonsBuild) : path.join(app.getPath('appData'), profileDirName);
fs.mkdirSync(userDataPath, { recursive: true });
app.setName(seasonsBuild === 'demo' ? '四季同行-演示版' : '四季同行-开发版');
app.setPath('userData', userDataPath);

const directorToken = crypto.randomBytes(32).toString('hex');

let launcher, gameWindow, service, tunnel;
let localUrl = '', publicUrl = '', currentGameOrigin = '';
let tunnelStatus = '尚未开启互联网联机', closing = false, ready = false;

const dataDir = () => path.join(app.getPath('userData'), 'data');
const runtimeFile = () => path.join(dataDir(), 'runtime.json');
function packageFile() {
  return [
    path.join(path.dirname(process.execPath), '..', zipName),
    path.join(path.dirname(process.execPath), zipName),
    path.join(root, 'dist', zipName),
  ].find(p => fs.existsSync(p));
}

// Only advertise IPv4 addresses on the currently running service's actual port.
// The renderer gets URLs, never adapter metadata or permission to copy arbitrary text.
function currentLan() {
  if (!ready || !internetAvailable || !localUrl) return [];
  const port = new URL(localUrl).port || '80';
  const lan = new Set();
  let adapters;
  try { adapters = os.networkInterfaces(); } catch { return []; }
  for (const entries of Object.values(adapters || {})) {
    for (const n of entries || []) {
      if (!n || n.internal !== false || !['IPv4', 4].includes(n.family) || !isIPv4(n.address)) continue;
      const first = Number(n.address.split('.')[0]);
      if (first === 0 || first === 127 || first >= 224) continue;
      lan.add(`http://${n.address}:${port}`);
    }
  }
  return [...lan];
}

let listedLan = [];
let invitationLan = '';
function state() {
  listedLan = currentLan();
  return {
    ready,
    localUrl,
    publicUrl,
    internetAvailable,
    edition,
    buildMode: seasonsBuild,
    buildLabel,
    tunnelStatus: internetAvailable ? tunnelStatus : '单机精简版 · 公网与局域网入口已关闭',
    downloadUrl: publicUrl && packageFile() ? publicUrl + '/download' : '',
    lan: listedLan,
    dataDir: dataDir(),
    version: app.getVersion(),
  };
}

function publish() {
  if (launcher && !launcher.isDestroyed()) launcher.webContents.send('desktop:state', state());
}

function allowSender(event) {
  if (event.sender !== launcher?.webContents || event.senderFrame?.url !== pathToFileURL(path.join(__dirname, 'index.html')).href) {
    throw new Error('Invalid launcher sender');
  }
}

function blockLauncherNavigation(event) {
  event.preventDefault();
}

let blockGameNavigation;
function returnToLauncher() {
  if (!launcher || launcher.isDestroyed()) return;
  invitationLan = '';
  gameWindow = null;
  currentGameOrigin = '';
  if (blockGameNavigation) launcher.webContents.removeListener('will-navigate', blockGameNavigation);
  launcher.setTitle(appTitle);
  launcher.loadFile(path.join(__dirname, 'index.html')).then(() => {
    launcher?.webContents.on('will-navigate', blockLauncherNavigation);
  }).catch(() => {});
}

async function openGame(raw, panelOrQuery) {
  const target = new URL(raw);
  if (!['http:', 'https:'].includes(target.protocol) || target.username || target.password) {
    throw new Error('请输入 http:// 或 https:// 开头的游戏地址');
  }
  target.pathname = '/';
  if (panelOrQuery && typeof panelOrQuery === 'object') {
    for (const key of ['intent', 'mode', 'room', 'companion']) {
      if (panelOrQuery[key]) target.searchParams.set(key, String(panelOrQuery[key]));
    }
    // 启动器点名的节奏（standard = 12:00 标准局，stage = 03:30 舞台局）必须透传到游戏页。
    if (panelOrQuery.preset === 'standard' || panelOrQuery.preset === 'stage') target.searchParams.set('preset', panelOrQuery.preset);
    if (panelOrQuery.panel) target.hash = '#' + String(panelOrQuery.panel).replace(/^#/, '');
  } else {
    const extra = String(panelOrQuery || '').trim();
    if (extra) {
      if (extra.startsWith('?') || extra.includes('=')) {
        const [queryPart, hashPart] = extra.replace(/^\?/, '').split('#');
        const extraParams = new URLSearchParams(queryPart);
        for (const [k, v] of extraParams.entries()) target.searchParams.set(k, v);
        if (hashPart) target.hash = '#' + hashPart;
      } else {
        target.hash = '#' + extra.replace(/^#/, '');
      }
    }
  }

  const health = await fetch(new URL('/api/health', target), { signal: AbortSignal.timeout(10000) }).then(r => r.json());
  if (health.game !== 'seasons-together') {
    throw new Error('这个地址不是 四季同行 服务器，请核对朋友发来的链接');
  }
  if (gameWindow && !gameWindow.isDestroyed()) {
    launcher.focus();
    if (new URL(launcher.webContents.getURL() || target.href).origin !== target.origin) {
      throw new Error('请先返回出发营地，再连接另一座营地');
    }
    return;
  }

  gameWindow = launcher;
  currentGameOrigin = target.origin;
  launcher.webContents.removeListener('will-navigate', blockLauncherNavigation);
  launcher.setTitle(appTitle);
  blockGameNavigation = (event, url) => {
    try {
      if (new URL(url).origin !== target.origin) event.preventDefault();
    } catch {
      event.preventDefault();
    }
  };
  launcher.webContents.on('will-navigate', blockGameNavigation);
  await launcher.loadURL(target.href);
}

function startTunnel() {
  if (!internetAvailable) throw new Error('这是单机精简版；如需双人联机，请使用联机完整版');
  if (tunnel) return state();
  const binary = app.isPackaged ? path.join(process.resourcesPath, 'cloudflared.exe') : path.join(root, 'tools', 'cloudflared.exe');
  if (!fs.existsSync(binary)) throw new Error('缺少联机组件，请重新解压完整应用包');
  publicUrl = '';
  tunnelStatus = '正在建立互联网连接，通常需要 10–40 秒…';
  publish();
  const log = fs.createWriteStream(path.join(dataDir(), 'tunnel.log'), { flags: 'w' });
  let buffer = '', registered = false;
  tunnel = spawn(binary, ['tunnel', '--no-autoupdate', '--protocol', 'auto', '--url', localUrl], { windowsHide: true, stdio: ['ignore', 'pipe', 'pipe'] });
  const ingest = chunk => {
    const text = chunk.toString();
    log.write(text);
    buffer = (buffer + text).slice(-20000);
    const match = buffer.match(/https:\/\/[a-z0-9-]+\.trycloudflare\.com/);
    if (match && !publicUrl) {
      publicUrl = match[0];
      fs.writeFileSync(runtimeFile(), JSON.stringify({ pid: process.pid, publicUrl, updatedAt: Date.now() }));
      publish();
    }
    if (!registered && buffer.includes('Registered tunnel connection')) {
      registered = true;
      tunnelStatus = '互联网通道已连接，房主请打开本机营地创建房间';
      publish();
    }
  };
  tunnel.stdout.on('data', ingest);
  tunnel.stderr.on('data', ingest);
  tunnel.on('error', e => { tunnelStatus = '连接失败：' + e.message; publish(); });
  tunnel.on('exit', () => {
    tunnel = null;
    publicUrl = '';
    log.end();
    try { fs.unlinkSync(runtimeFile()); } catch {}
    if (!closing) {
      tunnelStatus = '互联网通道已关闭，可再次点击开启';
      publish();
    }
  });
  setTimeout(() => {
    if (tunnel && !registered) {
      tunnelStatus = '通道仍在连接，请检查网络；同一局域网可直接使用下方地址';
      publish();
    }
  }, 45000).unref();
  return state();
}

if (!app.requestSingleInstanceLock()) {
  try {
    fs.mkdirSync(app.getPath('userData'), { recursive: true });
    fs.writeFileSync(path.join(app.getPath('userData'), 'startup-error.log'), `${new Date().toISOString()}\nAnother instance owns the application lock.\n`);
  } catch {}
  app.quit();
} else {
  app.on('second-instance', () => {
    if (launcher) {
      if (launcher.isMinimized()) launcher.restore();
      launcher.show();
      launcher.focus();
    }
  });

  app.whenReady().then(async () => {
    fs.mkdirSync(dataDir(), { recursive: true });
    session.defaultSession.setPermissionRequestHandler((_webContents, _permission, callback) => callback(false));
    const { createService } = await import(pathToFileURL(path.join(root, 'server.js')).href);
    service = createService({
      dataFile: path.join(dataDir(), 'profiles.json'),
      runtimeFile: runtimeFile(),
      downloadFile: packageFile(),
      buildMode: seasonsBuild,
      directorToken,
    });

    const portPool = seasonsBuild === 'demo' ? [3220, 3221, 3222, 0] : [3210, 3211, 3212, 0];
    let address;
    for (const port of portPool) {
      try {
        address = await service.listen(port, internetAvailable ? '0.0.0.0' : '127.0.0.1');
        break;
      } catch (e) {
        if (e.code !== 'EADDRINUSE' && e.code !== 'EACCES') throw e;
      }
    }
    if (!address) throw new Error('无法绑定本地服务端口');

    localUrl = `http://127.0.0.1:${address.port}`;
    ready = true;
    launcher = new BrowserWindow({
      title: appTitle,
      width: 1280,
      height: 850,
      minWidth: 780,
      minHeight: 620,
      backgroundColor: '#172720',
      autoHideMenuBar: true,
      webPreferences: {
        preload: path.join(__dirname, 'preload.cjs'),
        nodeIntegration: false,
        contextIsolation: true,
        sandbox: true,
        // 壳层版本通过启动参数下发给 preload（同步可用，前端首帧就能判断 devTools 权限）。
        additionalArguments: [`--seasons-build=${seasonsBuild}`],
      },
    });
    launcher.webContents.setWindowOpenHandler(() => ({ action: 'deny' }));
    launcher.webContents.on('will-navigate', blockLauncherNavigation);
    // 页面 <title> 变化（游戏页也是同一个窗口）不得改写窗口标题，标题永远稳定为版本文案。
    launcher.on('page-title-updated', event => {
      event.preventDefault();
      if (launcher && !launcher.isDestroyed()) launcher.setTitle(appTitle);
    });
    launcher.on('closed', () => { launcher = null; gameWindow = null; currentGameOrigin = ''; });
    launcher.on('close', e => {
      if (!closing && gameWindow) {
        const selected = dialog.showMessageBoxSync(launcher, {
          type: 'question',
          buttons: ['继续游玩', '返回出发营地', '退出并关闭房间'],
          defaultId: 0,
          cancelId: 0,
          message: '返回出发营地会结束当前页面；退出会关闭正在进行的房间和互联网连接。',
        });
        if (selected === 0) { e.preventDefault(); return; }
        if (selected === 1) { e.preventDefault(); returnToLauncher(); return; }
      } else if (!closing && tunnel) {
        const selected = dialog.showMessageBoxSync(launcher, {
          type: 'question',
          buttons: ['继续使用', '退出并关闭房间'],
          defaultId: 0,
          cancelId: 0,
          message: '退出后，互联网连接会关闭。',
        });
        if (selected === 0) { e.preventDefault(); return; }
      }
      app.quit();
    });

    function allowGameSender(event) {
      if (event.sender !== launcher?.webContents) return false;
      try {
        const u = new URL(event.senderFrame?.url || '');
        return u.origin === new URL(localUrl).origin
          || (!!publicUrl && u.origin === new URL(publicUrl).origin)
          || (!!currentGameOrigin && u.origin === currentGameOrigin);
      } catch {
        return false;
      }
    }

    ipcMain.handle('desktop:directorToken', async event => {
      if (event.sender !== launcher?.webContents) return null;
      try {
        const u = new URL(event.senderFrame?.url || '');
        if (u.origin === new URL(localUrl).origin) return directorToken;
      } catch {}
      return null;
    });

    ipcMain.handle('desktop:back', async event => {
      if (!allowGameSender(event)) throw new Error('Invalid game sender');
      returnToLauncher();
      return state();
    });

    // A room opened on loopback cannot share location.origin with another PC.
    // Never expose the adapter list to game pages or trust a renderer-provided URL.
    ipcMain.handle('desktop:invitationLan', event => {
      if (!invitationLan || !gameWindow || currentGameOrigin !== localUrl ||
          event.sender !== launcher?.webContents) return '';
      try {
        if (new URL(event.senderFrame?.url).origin !== localUrl) return '';
      } catch { return ''; }
      if (!currentLan().includes(invitationLan)) invitationLan = '';
      return invitationLan;
    });

    ipcMain.handle('desktop:action', async (event, action, value) => {
      allowSender(event);
      try {
        if (action === 'state') return state();
        if (action === 'play') {
          const arg = value && typeof value === 'object' ? value : String(value || '').trim();
          await openGame(localUrl, arg);
          return state();
        }
        if (action === 'join') {
          if (!internetAvailable) throw new Error('单机精简版不提供加入房间功能');
          await openGame(String(value || '').trim());
          return state();
        }
        if (action === 'internet') return startTunnel();
        if (action === 'copy') {
          const previous = listedLan;
          const snapshot = state();
          const lanRequest = value === 'lan' || value?.kind === 'lan';
          if (lanRequest || value === 'play') invitationLan = '';
          let text;
          if (lanRequest) {
            // Legacy callers may omit the URL only for one unambiguous, unchanged row.
            if (value === 'lan' && (previous.length !== 1 || snapshot.lan.length !== 1)) {
              return { ...snapshot, error: '请从列表选择一个局域网地址。' };
            }
            const url = value === 'lan' ? previous[0] : value.url;
            if (!previous.includes(url) || !snapshot.lan.includes(url)) {
              return { ...snapshot, error: '局域网地址已变化，请从当前列表重新选择。' };
            }
            text = url;
          } else {
            // Preserve the three named desktop actions without a prototype lookup.
            if (value === 'play') text = publicUrl;
            if (value === 'download') text = snapshot.downloadUrl;
            if (value === 'local') text = localUrl;
          }
          if (!text) return { ...snapshot, error: '地址尚未就绪' };
          try {
            await clipboard.writeText(text);
            if (lanRequest && (await clipboard.readText()) !== text) throw new Error('copy failed');
            if (lanRequest) invitationLan = text;
          } catch {
            return { ...snapshot, error: '未能复制地址。' };
          }
          return snapshot;
        }
        if (action === 'saves') {
          await shell.openPath(dataDir());
          return state();
        }
        throw new Error('未知操作');
      } catch (e) {
        return { ...state(), error: e.message };
      }
    });

    await launcher.loadFile(path.join(__dirname, 'index.html'));
  }).catch(e => {
    try {
      fs.mkdirSync(app.getPath('userData'), { recursive: true });
      fs.writeFileSync(path.join(app.getPath('userData'), 'startup-error.log'), `${new Date().toISOString()}\n${e.stack || e.message}\n`);
    } catch {}
    console.error(e);
    dialog.showErrorBox(`${appTitle} 启动失败`, e.message);
    app.quit();
  });

  app.on('before-quit', () => {
    closing = true;
    tunnel?.kill();
    try { fs.unlinkSync(runtimeFile()); } catch {}
    service?.close();
  });
  app.on('window-all-closed', () => app.quit());
}
