import fs from 'node:fs';
import path from 'node:path';
import crypto from 'node:crypto';
import vm from 'node:vm';
import { fileURLToPath } from 'node:url';

const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);

const LOCAL_APPDATA = process.env.LOCALAPPDATA || path.join(process.env.USERPROFILE || '', 'AppData', 'Local');
const ANTIGRAVITY_DIR = path.join(LOCAL_APPDATA, 'Programs', 'antigravity');
const ASAR_PATH = path.join(ANTIGRAVITY_DIR, 'resources', 'app.asar');
const VERSION_PATH = path.join(ANTIGRAVITY_DIR, 'version');
const DICT_PATH = path.join(__dirname, 'dict.json');
const BACKUP_DIR = path.join(__dirname, '备份-修改前');
const ORIG_BACKUP_PATH = path.join(BACKUP_DIR, 'app.asar.orig');
const SHA_FILE_PATH = path.join(BACKUP_DIR, 'sha256.txt');

const PATCH_START = '/* === ANTIGRAVITY_ZH_PATCH_START === */';
const PATCH_END = '/* === ANTIGRAVITY_ZH_PATCH_END === */';
const BLOCK_SIZE = 4 * 1024 * 1024;

function sha256(buf) {
  return crypto.createHash('sha256').update(buf).digest('hex');
}

function computeIntegrity(buf) {
  const blocks = [];
  if (buf.length === 0) {
    blocks.push(sha256(buf));
  } else {
    for (let off = 0; off < buf.length; off += BLOCK_SIZE) {
      blocks.push(sha256(buf.subarray(off, Math.min(buf.length, off + BLOCK_SIZE))));
    }
  }
  return {
    algorithm: 'SHA256',
    hash: sha256(buf),
    blockSize: BLOCK_SIZE,
    blocks,
  };
}

function parseAsar(buf) {
  if (buf.length < 16) {
    throw new Error('Invalid ASAR buffer: too small');
  }
  const u0 = buf.readUInt32LE(0);
  const u1 = buf.readUInt32LE(4);
  const u2 = buf.readUInt32LE(8);
  const u3 = buf.readUInt32LE(12);
  if (u0 !== 4 || 16 + u3 > buf.length) {
    throw new Error(`Unexpected ASAR pickle header: u0=${u0}, u1=${u1}, u2=${u2}, u3=${u3}`);
  }
  const dataOffset = 8 + u1;
  const header = JSON.parse(buf.subarray(16, 16 + u3).toString('utf8'));
  return { header, dataOffset };
}

function getFileNode(header, relPath) {
  const parts = relPath.split('/').filter(Boolean);
  let cur = header;
  for (const part of parts) {
    if (!cur.files || !cur.files[part]) {
      return null;
    }
    cur = cur.files[part];
  }
  return cur;
}

function readPackedFile(buf, parsed, relPath) {
  const node = getFileNode(parsed.header, relPath);
  if (!node || node.unpacked || node.link || typeof node.size !== 'number') {
    throw new Error(`Packed file not found in ASAR: ${relPath}`);
  }
  const start = parsed.dataOffset + Number(node.offset);
  return buf.subarray(start, start + node.size);
}

function buildAsar(buf, parsed, replacements) {
  const newHeader = JSON.parse(JSON.stringify(parsed.header));
  const packedChunks = [];
  let curOffset = 0;

  function walk(node, prefix = '') {
    if (!node || !node.files) return;
    for (const [name, child] of Object.entries(node.files)) {
      const rel = prefix ? `${prefix}/${name}` : name;
      if (child.files) {
        walk(child, rel);
      } else if (child.unpacked || child.link || typeof child.size !== 'number') {
        // Keep unpacked / symlink entries and their metadata untouched.
        continue;
      } else {
        let fileBuf;
        if (replacements.has(rel)) {
          fileBuf = replacements.get(rel);
        } else {
          const start = parsed.dataOffset + Number(child.offset);
          fileBuf = buf.subarray(start, start + child.size);
        }
        child.offset = String(curOffset);
        child.size = fileBuf.length;
        child.integrity = computeIntegrity(fileBuf);
        packedChunks.push(fileBuf);
        curOffset += fileBuf.length;
      }
    }
  }

  walk(newHeader);

  const headerBuf = Buffer.from(JSON.stringify(newHeader), 'utf8');
  const padLen = (4 - (headerBuf.length % 4)) % 4;
  const paddedJsonLen = headerBuf.length + padLen;

  const pickle = Buffer.alloc(16);
  pickle.writeUInt32LE(4, 0);
  pickle.writeUInt32LE(paddedJsonLen + 8, 4);
  pickle.writeUInt32LE(paddedJsonLen + 4, 8);
  pickle.writeUInt32LE(headerBuf.length, 12);

  return Buffer.concat([pickle, headerBuf, Buffer.alloc(padLen, 0), ...packedChunks]);
}

function stripPatch(code) {
  const re = new RegExp(
    `[\\r\\n]*${escapeRegExp(PATCH_START)}[\\s\\S]*?${escapeRegExp(PATCH_END)}[\\r\\n]*`,
    'g'
  );
  return code.replace(re, '\n');
}

function escapeRegExp(str) {
  return str.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
}

function assertJsSyntax(code, filename) {
  try {
    new vm.Script(code, { filename });
  } catch (err) {
    throw new Error(`JS syntax check failed for ${filename}: ${err.message}`);
  }
}

function buildPreloadPatch(dict) {
  const dictPayload = JSON.stringify({
    exact: dict.exact || {},
    patterns: dict.patterns || [],
  });
  return `
${PATCH_START}
;(function () {
  try {
    if (typeof window === 'undefined' || typeof document === 'undefined') return;
    try {
      if (window.localStorage && window.localStorage.getItem('agy_zh_disabled') === '1') return;
    } catch (_) {}

    const DICT = ${dictPayload};
    const exactMap = new Map(Object.entries(DICT.exact || {}));
    const regexRules = (DICT.patterns || []).map((p) => ({
      re: new RegExp(p.pattern, p.flags || ''),
      replace: p.replace,
    }));

    const SKIP_SELECTOR = [
      'script',
      'style',
      'noscript',
      'code',
      'pre',
      'kbd',
      'svg',
      'textarea',
      '[data-markdown-root]',
      '[data-markdown-block-index]',
      '[data-markdown-virtualized]',
      '.markdown-root',
      '.user-message-content',
      '[data-lexical-editor]',
      '[contenteditable="true"]',
      '[contenteditable=""]',
      '.monaco-editor',
      '.xterm',
      '.cm-editor',
      '[data-no-zh]'
    ].join(',');

    const translatedTexts = new WeakMap();
    const HAS_CJK_RE = /[\\u4e00-\\u9fff]/;
    const SKIP_STR_RE = /^(https?:\\/\\/|[A-Za-z]:\\\\|\\/[^\\s]+$|\\s*$)/;

    function translateRaw(raw) {
      if (!raw || typeof raw !== 'string') return null;
      const m = raw.match(/^(\\s*)([\\s\\S]*?)(\\s*)$/);
      if (!m) return null;
      const core = m[2];
      if (!core || core.length > 140 || HAS_CJK_RE.test(core) || SKIP_STR_RE.test(core)) {
        return null;
      }
      if (exactMap.has(core)) {
        return m[1] + exactMap.get(core) + m[3];
      }
      for (let i = 0; i < regexRules.length; i++) {
        const rule = regexRules[i];
        if (rule.re.test(core)) {
          const out = core.replace(rule.re, rule.replace);
          if (out !== core) {
            return m[1] + out + m[3];
          }
        }
      }
      return null;
    }

    function isSkippedElement(el) {
      if (!el || el.nodeType !== 1) return false;
      try {
        if (el.matches && el.matches(SKIP_SELECTOR)) return true;
        if (el.closest && el.closest(SKIP_SELECTOR)) return true;
      } catch (_) {}
      return false;
    }

    function processTextNode(node) {
      if (!node || node.nodeType !== 3) return;
      const parent = node.parentElement;
      if (!parent || isSkippedElement(parent)) return;
      const val = node.nodeValue;
      if (!val || translatedTexts.get(node) === val) return;
      const next = translateRaw(val);
      if (next !== null && next !== val) {
        translatedTexts.set(node, next);
        node.nodeValue = next;
      }
    }

    const ATTRS = ['placeholder', 'title', 'aria-label'];
    function processElementAttrs(el) {
      if (!el || el.nodeType !== 1 || isSkippedElement(el)) return;
      for (let i = 0; i < ATTRS.length; i++) {
        const attr = ATTRS[i];
        const val = el.getAttribute && el.getAttribute(attr);
        if (val) {
          const next = translateRaw(val);
          if (next !== null && next !== val) {
            el.setAttribute(attr, next);
          }
        }
      }
    }

    function walkSubtree(root) {
      if (!root) return;
      if (root.nodeType === 3) {
        processTextNode(root);
        return;
      }
      if (root.nodeType !== 1 && root.nodeType !== 9) return;
      const startEl = root.nodeType === 9 ? root.documentElement : root;
      if (!startEl || isSkippedElement(startEl)) return;

      processElementAttrs(startEl);

      const walker = document.createTreeWalker(
        startEl,
        NodeFilter.SHOW_ELEMENT | NodeFilter.SHOW_TEXT,
        {
          acceptNode: function (n) {
            if (n.nodeType === 1) {
              if (isSkippedElement(n)) return NodeFilter.FILTER_REJECT;
              return NodeFilter.FILTER_ACCEPT;
            }
            return NodeFilter.FILTER_ACCEPT;
          },
        }
      );

      let cur;
      while ((cur = walker.nextNode())) {
        if (cur.nodeType === 3) {
          processTextNode(cur);
        } else if (cur.nodeType === 1) {
          processElementAttrs(cur);
        }
      }
    }

    let pendingRoots = new Set();
    let scheduled = false;

    function flushQueue() {
      scheduled = false;
      const roots = Array.from(pendingRoots);
      pendingRoots.clear();
      for (let i = 0; i < roots.length; i++) {
        const r = roots[i];
        if (r && (r === document.documentElement || document.contains(r))) {
          walkSubtree(r);
        }
      }
    }

    function scheduleWalk(target) {
      if (!target) return;
      pendingRoots.add(target);
      if (scheduled) return;
      scheduled = true;
      if (typeof window.requestAnimationFrame === 'function') {
        window.requestAnimationFrame(flushQueue);
      } else {
        setTimeout(flushQueue, 16);
      }
    }

    function initObserver() {
      const root = document.documentElement;
      if (!root) return;
      root.lang = 'zh-CN';
      walkSubtree(root);

      const Obs = window.MutationObserver;
      if (typeof Obs === 'function') {
        const observer = new Obs(function (mutations) {
          for (let i = 0; i < mutations.length; i++) {
            const m = mutations[i];
            if (m.type === 'characterData') {
              scheduleWalk(m.target);
            } else if (m.type === 'attributes') {
              scheduleWalk(m.target);
            } else if (m.type === 'childList') {
              for (let j = 0; j < m.addedNodes.length; j++) {
                scheduleWalk(m.addedNodes[j]);
              }
            }
          }
        });
        observer.observe(root, {
          childList: true,
          subtree: true,
          characterData: true,
          attributes: true,
          attributeFilter: ATTRS,
        });
      }
    }

    if (document.readyState === 'loading') {
      document.addEventListener('DOMContentLoaded', function () {
        initObserver();
        setTimeout(function () { walkSubtree(document.documentElement); }, 300);
        setTimeout(function () { walkSubtree(document.documentElement); }, 1200);
      });
    } else {
      initObserver();
      setTimeout(function () { walkSubtree(document.documentElement); }, 300);
      setTimeout(function () { walkSubtree(document.documentElement); }, 1200);
    }

    window.addEventListener('load', function () {
      walkSubtree(document.documentElement);
    });
  } catch (_) {}
})();
${PATCH_END}
`;
}

function buildMenuPatch(dict) {
  const menuDict = {
    File: dict.exact?.File || '文件',
    Edit: dict.exact?.Edit || '编辑',
    View: dict.exact?.View || '视图',
    Window: dict.exact?.Window || '窗口',
    Help: dict.exact?.Help || '帮助',
    Docs: dict.exact?.Docs || '文档',
    'New Window': dict.exact?.['New Window'] || '新建窗口',
    'Connect to WSL': dict.exact?.['Connect to WSL'] || '连接到 WSL',
    'Reopen Locally': dict.exact?.['Reopen Locally'] || '在本地重新打开',
    'Check for Updates...': dict.exact?.['Check for Updates...'] || '检查更新...',
    'Download Update': dict.exact?.['Download Update'] || '下载更新',
    'Restart to Update': dict.exact?.['Restart to Update'] || '重启以更新',
    'Actual Size': dict.exact?.['Actual Size'] || '实际大小',
    'Zoom In': dict.exact?.['Zoom In'] || '放大',
    'Zoom Out': dict.exact?.['Zoom Out'] || '缩小',
    'Reset Zoom': dict.exact?.['Reset Zoom'] || '重置缩放',
    'Force Reload': dict.exact?.['Force Reload'] || '强制重新加载',
    Reload: dict.exact?.Reload || '重新加载',
    'Toggle Full Screen': dict.exact?.['Toggle Full Screen'] || '切换全屏',
    Quit: dict.exact?.Quit || '退出',
    Exit: dict.exact?.Exit || '退出',
    Services: dict.exact?.Services || '服务',
    Speech: dict.exact?.Speech || '语音',
    'Bring All to Front': dict.exact?.['Bring All to Front'] || '前置全部窗口',
    Undo: dict.exact?.Undo || '撤销',
    Redo: dict.exact?.Redo || '重做',
    Cut: dict.exact?.Cut || '剪切',
    Copy: dict.exact?.Copy || '复制',
    Paste: dict.exact?.Paste || '粘贴',
    Delete: dict.exact?.Delete || '删除',
    'Select All': dict.exact?.['Select All'] || '全选',
    Minimize: dict.exact?.Minimize || '最小化',
    Close: dict.exact?.Close || '关闭',
  };

  return `
${PATCH_START}
;(function () {
  const MENU_MAP = ${JSON.stringify(menuDict)};
  const SUBMENU_ALIASES = {
    File: ['File', MENU_MAP.File],
    Edit: ['Edit', MENU_MAP.Edit],
    View: ['View', MENU_MAP.View],
    Window: ['Window', MENU_MAP.Window],
    Help: ['Help', MENU_MAP.Help],
  };

  function translateLabel(label) {
    if (typeof label !== 'string') return label;
    if (Object.prototype.hasOwnProperty.call(MENU_MAP, label)) {
      return MENU_MAP[label];
    }
    const clean = label.replace(/&/g, '');
    if (Object.prototype.hasOwnProperty.call(MENU_MAP, clean)) {
      return MENU_MAP[clean];
    }
    return label;
  }

  function localizeMenuTree(menu) {
    if (!menu || !Array.isArray(menu.items)) return menu;
    for (const item of menu.items) {
      if (item && typeof item.label === 'string') {
        item.label = translateLabel(item.label);
      }
      if (item && item.submenu) {
        localizeMenuTree(item.submenu);
      }
    }
    return menu;
  }

  function localizeTemplateItem(tpl) {
    if (!tpl || typeof tpl !== 'object') return tpl;
    if (typeof tpl.label === 'string') {
      tpl.label = translateLabel(tpl.label);
    }
    if (Array.isArray(tpl.submenu)) {
      tpl.submenu = tpl.submenu.map(localizeTemplateItem);
    }
    return tpl;
  }

  // Override hoisted addItemToSubmenu so async WSL menu items can find 'File' even after it was translated to '文件'.
  addItemToSubmenu = function (appMenu, submenuLabel, position, item) {
    if (!appMenu || !Array.isArray(appMenu.items)) return;
    const candidates = SUBMENU_ALIASES[submenuLabel] || [submenuLabel, translateLabel(submenuLabel)];
    const submenuItem = appMenu.items.find((it) => candidates.includes(it.label));
    if (!submenuItem || !submenuItem.submenu) return;
    if (item && typeof item.label === 'string') {
      item.label = translateLabel(item.label);
    }
    submenuItem.submenu.insert(position, item);
  };

  if (!electron_1.Menu.__agyOrigSetApplicationMenu) {
    electron_1.Menu.__agyOrigSetApplicationMenu = electron_1.Menu.setApplicationMenu.bind(electron_1.Menu);
    electron_1.Menu.setApplicationMenu = function (menu) {
      if (menu) localizeMenuTree(menu);
      return electron_1.Menu.__agyOrigSetApplicationMenu(menu);
    };
  }

  const __origWslConnect = wslConnectMenuTemplate;
  exports.wslConnectMenuTemplate = wslConnectMenuTemplate = async function (...args) {
    const res = await __origWslConnect.apply(this, args);
    return res ? localizeTemplateItem(res) : res;
  };

  const __origWslReopen = wslReopenLocallyTemplate;
  exports.wslReopenLocallyTemplate = wslReopenLocallyTemplate = function (...args) {
    const res = __origWslReopen.apply(this, args);
    return res ? localizeTemplateItem(res) : res;
  };
})();
${PATCH_END}
`;
}

function buildTrayPatch(dict) {
  const trayDict = {
    'No agents running': dict.exact?.['No agents running'] || '暂无运行中的代理',
    'Open Antigravity': dict.exact?.['Open Antigravity'] || '打开 Antigravity',
    Quit: dict.exact?.Quit || '退出',
    'Connect to WSL': dict.exact?.['Connect to WSL'] || '连接到 WSL',
    'Reopen Locally': dict.exact?.['Reopen Locally'] || '在本地重新打开',
  };

  return `
${PATCH_START}
;(function () {
  const TRAY_MAP = ${JSON.stringify(trayDict)};

  function translateTrayLabel(label) {
    if (typeof label !== 'string') return label;
    if (Object.prototype.hasOwnProperty.call(TRAY_MAP, label)) {
      return TRAY_MAP[label];
    }
    const mAgents = label.match(/^(\\d+)\\s+agents?\\s+running$/i);
    if (mAgents) return mAgents[1] + ' 个代理运行中';
    if (/^Open\\s+Antigravity$/i.test(label)) return TRAY_MAP['Open Antigravity'];
    return label;
  }

  function localizeTrayItem(item) {
    if (!item || typeof item !== 'object') return item;
    if (typeof item.label === 'string') {
      item.label = translateTrayLabel(item.label);
    }
    if (Array.isArray(item.submenu)) {
      item.submenu = item.submenu.map(localizeTrayItem);
    }
    return item;
  }

  function localizeTrayMenuObj(menu) {
    if (!menu || !Array.isArray(menu.items)) return;
    for (const it of menu.items) {
      if (it && typeof it.label === 'string') {
        it.label = translateTrayLabel(it.label);
      }
      if (it && it.submenu) {
        localizeTrayMenuObj(it.submenu);
      }
    }
  }

  try {
    const TrayProto = electron_1.Tray && electron_1.Tray.prototype;
    if (TrayProto && typeof TrayProto.setContextMenu === 'function' && !TrayProto.__agyOrigSetContextMenu) {
      TrayProto.__agyOrigSetContextMenu = TrayProto.setContextMenu;
      TrayProto.setContextMenu = function (menu) {
        if (menu) localizeTrayMenuObj(menu);
        return TrayProto.__agyOrigSetContextMenu.call(this, menu);
      };
    }
  } catch (_) {}

  const __origCreateTray = createTray;
  exports.createTray = createTray = function (actions, onClick) {
    const nextActions = Array.isArray(actions) ? actions.map((a) => localizeTrayItem({ ...a })) : actions;
    return __origCreateTray.call(this, nextActions, onClick);
  };

  const __origInsertTrayMenuItem = insertTrayMenuItem;
  exports.insertTrayMenuItem = insertTrayMenuItem = function (position, options) {
    const nextOpts = options && typeof options === 'object' ? localizeTrayItem({ ...options }) : options;
    return __origInsertTrayMenuItem.call(this, position, nextOpts);
  };

  const __origUpdateTrayAgentCount = updateTrayAgentCount;
  exports.updateTrayAgentCount = updateTrayAgentCount = function (count) {
    const res = __origUpdateTrayAgentCount.call(this, count);
    try {
      if (contextMenu) localizeTrayMenuObj(contextMenu);
      if (tray && contextMenu) tray.setContextMenu(contextMenu);
    } catch (_) {}
    return res;
  };
})();
${PATCH_END}
`;
}

function getAppVersion() {
  try {
    if (fs.existsSync(ASAR_PATH)) {
      const buf = fs.readFileSync(ASAR_PATH);
      const parsed = parseAsar(buf);
      const pkg = JSON.parse(readPackedFile(buf, parsed, 'package.json').toString('utf8'));
      if (pkg.version) return pkg.version;
    }
  } catch (_) {}
  try {
    if (fs.existsSync(VERSION_PATH)) {
      return fs.readFileSync(VERSION_PATH, 'utf8').trim();
    }
  } catch (_) {}
  return 'unknown';
}

function checkPatchedStatus(buf, parsed) {
  const targets = ['dist/preload.js', 'dist/menu.js', 'dist/tray.js'];
  const details = {};
  let allPatched = true;
  let anyPatched = false;
  for (const t of targets) {
    const txt = readPackedFile(buf, parsed, t).toString('utf8');
    const starts = (txt.match(new RegExp(escapeRegExp(PATCH_START), 'g')) || []).length;
    const ends = (txt.match(new RegExp(escapeRegExp(PATCH_END), 'g')) || []).length;
    details[t] = { starts, ends, ok: starts === 1 && ends === 1 };
    if (starts !== 1 || ends !== 1) allPatched = false;
    if (starts > 0 || ends > 0) anyPatched = true;
  }
  return { patched: allPatched, partiallyPatched: anyPatched && !allPatched, files: details };
}

function ensureOriginalBackup(currentBuf, parsed, version) {
  fs.mkdirSync(BACKUP_DIR, { recursive: true });
  const status = checkPatchedStatus(currentBuf, parsed);
  if (status.patched || status.partiallyPatched) {
    // Current app.asar is already patched; do NOT overwrite orig backup with a patched file.
    if (!fs.existsSync(ORIG_BACKUP_PATH)) {
      throw new Error('app.asar is already patched and app.asar.orig backup is missing');
    }
    return;
  }

  const currentHash = sha256(currentBuf);
  if (!fs.existsSync(ORIG_BACKUP_PATH)) {
    fs.writeFileSync(ORIG_BACKUP_PATH, currentBuf);
    fs.writeFileSync(SHA_FILE_PATH, `${currentHash}  app.asar.orig (${currentBuf.length} bytes, v${version})\n`, 'utf8');
    console.log(`[backup] Created original backup: ${ORIG_BACKUP_PATH}`);
  } else {
    const existingHash = sha256(fs.readFileSync(ORIG_BACKUP_PATH));
    if (existingHash !== currentHash) {
      const verBackup = path.join(BACKUP_DIR, `app.asar.v${version}.orig`);
      if (!fs.existsSync(verBackup)) {
        fs.writeFileSync(verBackup, currentBuf);
      }
      fs.writeFileSync(ORIG_BACKUP_PATH, currentBuf);
      fs.writeFileSync(SHA_FILE_PATH, `${currentHash}  app.asar.orig (${currentBuf.length} bytes, v${version})\n`, 'utf8');
      console.log(`[backup] Updated original backup for new unpatched version v${version}`);
    }
  }
}

function cmdStatus() {
  const version = getAppVersion();
  const exists = fs.existsSync(ASAR_PATH);
  const backupExists = fs.existsSync(ORIG_BACKUP_PATH);
  const out = {
    version,
    asarPath: ASAR_PATH,
    asarExists: exists,
    backupExists,
  };
  if (exists) {
    const buf = fs.readFileSync(ASAR_PATH);
    const parsed = parseAsar(buf);
    out.asarSize = buf.length;
    out.asarSha256 = sha256(buf);
    out.patch = checkPatchedStatus(buf, parsed);
  }
  if (backupExists) {
    const origBuf = fs.readFileSync(ORIG_BACKUP_PATH);
    out.backupSize = origBuf.length;
    out.backupSha256 = sha256(origBuf);
  }
  console.log(JSON.stringify(out, null, 2));
}

function cmdApply() {
  if (!fs.existsSync(ASAR_PATH)) {
    throw new Error(`ASAR not found: ${ASAR_PATH}`);
  }
  if (!fs.existsSync(DICT_PATH)) {
    throw new Error(`Dictionary not found: ${DICT_PATH}`);
  }

  const version = getAppVersion();
  const dict = JSON.parse(fs.readFileSync(DICT_PATH, 'utf8'));
  const origAsarBuf = fs.readFileSync(ASAR_PATH);
  const parsed = parseAsar(origAsarBuf);

  ensureOriginalBackup(origAsarBuf, parsed, version);

  const preloadBase = stripPatch(readPackedFile(origAsarBuf, parsed, 'dist/preload.js').toString('utf8'));
  const menuBase = stripPatch(readPackedFile(origAsarBuf, parsed, 'dist/menu.js').toString('utf8'));
  const trayBase = stripPatch(readPackedFile(origAsarBuf, parsed, 'dist/tray.js').toString('utf8'));

  const preloadNext = preloadBase.trimEnd() + '\n' + buildPreloadPatch(dict);
  const menuNext = menuBase.trimEnd() + '\n' + buildMenuPatch(dict);
  const trayNext = trayBase.trimEnd() + '\n' + buildTrayPatch(dict);

  assertJsSyntax(preloadNext, 'dist/preload.js');
  assertJsSyntax(menuNext, 'dist/menu.js');
  assertJsSyntax(trayNext, 'dist/tray.js');

  const replacements = new Map([
    ['dist/preload.js', Buffer.from(preloadNext, 'utf8')],
    ['dist/menu.js', Buffer.from(menuNext, 'utf8')],
    ['dist/tray.js', Buffer.from(trayNext, 'utf8')],
  ]);

  const nextAsarBuf = buildAsar(origAsarBuf, parsed, replacements);
  const tmpPath = ASAR_PATH + '.tmp';
  fs.writeFileSync(tmpPath, nextAsarBuf);

  // Verify temp ASAR integrity, unpacked metadata, and patch markers before atomic swap.
  const verifyBuf = fs.readFileSync(tmpPath);
  const verifyParsed = parseAsar(verifyBuf);
  const verifyStatus = checkPatchedStatus(verifyBuf, verifyParsed);
  if (!verifyStatus.patched) {
    fs.unlinkSync(tmpPath);
    throw new Error('Verification failed on temporary ASAR: patch markers missing');
  }
  const origMcpNode = getFileNode(parsed.header, 'node_modules/chrome-devtools-mcp/package.json');
  const nextMcpNode = getFileNode(verifyParsed.header, 'node_modules/chrome-devtools-mcp/package.json');
  if (Boolean(origMcpNode?.unpacked) !== Boolean(nextMcpNode?.unpacked)) {
    fs.unlinkSync(tmpPath);
    throw new Error('Verification failed: unpacked metadata changed');
  }

  fs.renameSync(tmpPath, ASAR_PATH);
  const finalHash = sha256(verifyBuf);
  console.log(JSON.stringify({
    ok: true,
    action: 'apply',
    version,
    exactCount: Object.keys(dict.exact || {}).length,
    patternCount: (dict.patterns || []).length,
    asarSize: verifyBuf.length,
    asarSha256: finalHash,
    files: verifyStatus.files,
  }, null, 2));
}

function cmdRestore() {
  if (!fs.existsSync(ORIG_BACKUP_PATH)) {
    throw new Error(`Original backup not found: ${ORIG_BACKUP_PATH}`);
  }
  const origBuf = fs.readFileSync(ORIG_BACKUP_PATH);
  const origHash = sha256(origBuf);

  if (fs.existsSync(SHA_FILE_PATH)) {
    const shaTxt = fs.readFileSync(SHA_FILE_PATH, 'utf8').trim();
    const expected = shaTxt.split(/\s+/)[0]?.toLowerCase();
    if (expected && /^[a-f0-9]{64}$/.test(expected) && expected !== origHash) {
      throw new Error(`Backup SHA-256 mismatch! expected=${expected}, actual=${origHash}`);
    }
  }

  const parsed = parseAsar(origBuf);
  const tmpPath = ASAR_PATH + '.restore.tmp';
  fs.writeFileSync(tmpPath, origBuf);
  fs.renameSync(tmpPath, ASAR_PATH);

  const finalStatus = checkPatchedStatus(origBuf, parsed);
  console.log(JSON.stringify({
    ok: true,
    action: 'restore',
    asarSize: origBuf.length,
    asarSha256: origHash,
    patched: finalStatus.patched || finalStatus.partiallyPatched,
  }, null, 2));
}

const cmd = process.argv[2] || 'status';
try {
  if (cmd === 'apply') cmdApply();
  else if (cmd === 'restore') cmdRestore();
  else if (cmd === 'status') cmdStatus();
  else {
    console.error(`Unknown command: ${cmd}. Use: apply | restore | status`);
    process.exit(1);
  }
} catch (err) {
  console.error(`[error] ${err.message}`);
  process.exit(1);
}
