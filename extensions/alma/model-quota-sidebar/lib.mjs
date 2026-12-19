import http from 'node:http';

export const MAGPIE_QUOTAS_URL = 'http://127.0.0.1:3425/v1/magpie/quotas';
export const REFRESH_INTERVAL_MS = 5 * 60 * 1000;
export const STALE_AFTER_MS = 15 * 60 * 1000;

const PLUGIN_ID = 'model-quota-sidebar';
const MAX_RESPONSE_BYTES = 2 * 1024 * 1024;

export const GPT_GROUP = 'gpt';
export const ARGON_5H = 'argon-5h';
export const ARGON_WEEKLY = 'argon-weekly';

export function toFiniteNumber(value) {
  if (typeof value === 'number') return Number.isFinite(value) ? value : null;
  if (typeof value === 'string' && /^-?\d+(?:\.\d+)?$/.test(value.trim())) {
    const parsed = Number(value);
    return Number.isFinite(parsed) ? parsed : null;
  }
  return null;
}

export function isUnknownWindow(window) {
  return Boolean(window && typeof window === 'object'
    && typeof window.display === 'string'
    && /^unknown$/i.test(window.display.trim()));
}

export function windowName(window) {
  return String(window && window.name || '').trim();
}

export function normalizeWindowName(value) {
  return String(value || '')
    .toLowerCase()
    .replace(/[_\-–—]+/g, ' ')
    .replace(/\s+/g, ' ')
    .trim();
}

export function isImageWindow(window) {
  if (!window || typeof window !== 'object') return false;
  if (String(window.lane || '').toLowerCase() === 'images') return true;
  return /image/i.test(windowName(window));
}

export function isFiveHourWindow(window) {
  const name = normalizeWindowName(windowName(window));
  return /(^|\b)5\s*(hours?|hrs?|h)\b/.test(name)
    || /(^|\b)five\s*hours?\b/.test(name)
    || name.includes('5小时')
    || name.includes('五小时');
}

export function isWeeklyWindow(window) {
  const name = normalizeWindowName(windowName(window));
  return /(^|\b)7\s*days?\b/.test(name)
    || /(^|\b)weekly\b/.test(name)
    || /(^|\b)week\b/.test(name)
    || /(^|\b)7d\b/.test(name)
    || name.includes('周额度')
    || name === '周';
}

/**
 * Returns remaining/used percentages from one Magpie window.
 * Unknown lanes (display=Unknown) are treated as missing, never as 100%.
 * Used/remaining are complements; a missing side is derived from the other.
 */
export function windowPercents(window) {
  if (!window || typeof window !== 'object') {
    return { remaining: null, used: null, remainingDerived: false, usedDerived: false };
  }
  if (isUnknownWindow(window)) {
    return { remaining: null, used: null, remainingDerived: false, usedDerived: false };
  }

  let remaining = toFiniteNumber(window.remaining);
  if (remaining !== null && (remaining < 0 || remaining > 100.001)) remaining = null;
  let used = toFiniteNumber(window.used);
  if (used !== null && (used < 0 || used > 100.001)) used = null;

  const amount = toFiniteNumber(window.amount);
  const limit = toFiniteNumber(window.limit);
  if (remaining === null && amount !== null && limit !== null && limit > 0) {
    const computed = (amount / limit) * 100;
    if (computed >= 0 && computed <= 100.001) remaining = computed;
  }

  const remainingDerived = remaining === null && used !== null;
  const usedDerived = used === null && remaining !== null;
  if (remaining === null && used !== null) remaining = 100 - used;
  if (used === null && remaining !== null) used = 100 - remaining;

  return { remaining, used, remainingDerived, usedDerived };
}

export function remainingPercent(window) {
  return windowPercents(window).remaining;
}

export function formatPercent(value) {
  if (value === null || value === undefined) return '暂无数据';
  const rounded = Math.round(value * 10) / 10;
  return Number.isInteger(rounded) ? `${rounded}%` : `${rounded.toFixed(1)}%`;
}

export function formatPair(percents) {
  if (!percents || percents.remaining === null || percents.used === null) return '暂无数据';
  return `剩 ${formatPercent(percents.remaining)} / 已用 ${formatPercent(percents.used)}`;
}

export function parseTimestamp(value) {
  if (!value) return null;
  const time = Date.parse(value);
  return Number.isFinite(time) ? time : null;
}

export function isStale(readAt, now, maxAgeMs = STALE_AFTER_MS) {
  const time = parseTimestamp(readAt);
  if (time === null) return true;
  return now - time > maxAgeMs;
}

export function formatReset(value) {
  const time = parseTimestamp(value);
  if (time === null) return null;
  const date = new Date(time);
  const pad = (n) => String(n).padStart(2, '0');
  return `${pad(date.getMonth() + 1)}-${pad(date.getDate())} ${pad(date.getHours())}:${pad(date.getMinutes())}`;
}

export function resetText(window) {
  const source = window && (window.resetsAt || window.runsOutAt);
  const formatted = formatReset(source);
  return formatted ? `重置 ${formatted}` : '重置时间未提供';
}

export function formatReadAt(value) {
  const time = parseTimestamp(value);
  if (time === null) return '读取时间暂无';
  const date = new Date(time);
  const pad = (n) => String(n).padStart(2, '0');
  return `${date.getFullYear()}-${pad(date.getMonth() + 1)}-${pad(date.getDate())} ${pad(date.getHours())}:${pad(date.getMinutes())}`;
}

export function ageMinutes(value, now) {
  const time = parseTimestamp(value);
  if (time === null) return null;
  return Math.max(0, Math.round((now - time) / 60000));
}

export function formatReadAtLabel(value) {
  const formatted = formatReadAt(value);
  return formatted === '读取时间暂无' ? formatted : `读取 ${formatted}`;
}

function accountTextFields(account) {
  if (!account || typeof account !== 'object') return [];
  // `user` is deliberately excluded: it is an arbitrary identity string and
  // must never reclassify a GPT/Codex account as Argon. Only explicit
  // account-level labels are considered.
  return [
    account.name,
    account.provider,
    account.plan,
    account.label,
    account.displayName,
    account.accountName,
  ].filter((value) => typeof value === 'string');
}

/**
 * Argon is identified only by an explicit account-level label in the Magpie
 * quota payload. This is an optional data-layer source, not a claim that the
 * label is the user's Argon account. The official Antigravity quota source is
 * not wired in this version; a future verified Antigravity Argon account is
 * not hard-excluded, but model names such as "Gemini 4 Argon" are not accounts.
 */
export function isArgonAccount(account) {
  if (!account || typeof account !== 'object') return false;
  const name = String(account.name || '');
  // Model-style entries (e.g. Antigravity's "Gemini 4 Argon") are not
  // subscription accounts and must not produce quota rows.
  if (/^gemini\b/i.test(name) && /argon/i.test(name)) return false;
  return accountTextFields(account).some((value) => /argon/i.test(value));
}

/**
 * GPT/Codex account group: Magpie provider "codex" (or a name/label that is
 * clearly GPT/Codex). Argon accounts are kept in their own group so the same
 * account is not shown twice.
 */
export function isGptAccount(account) {
  if (!account || typeof account !== 'object') return false;
  if (isArgonAccount(account)) return false;
  const provider = String(account.provider || '');
  if (/^codex$/i.test(provider) || /codex|openai/i.test(provider)) return true;
  const name = String(account.name || '');
  return /^(codex|gpt)\b/i.test(name);
}

const SAFE_WINDOW_FIELDS = [
  'name',
  'used',
  'remaining',
  'resetsAt',
  'runsOutAt',
  'display',
  'amount',
  'limit',
  'unit',
  'lane',
  'estimated',
];

/**
 * Keep only quota fields. Never expose Magpie `user`, `holds`, routed-cost
 * details, tokens or credentials through commands, details or logs.
 */
export function sanitizeWindow(window) {
  if (!window || typeof window !== 'object') return null;
  const safe = {};
  for (const key of SAFE_WINDOW_FIELDS) {
    if (window[key] !== undefined) safe[key] = window[key];
  }
  return safe;
}

export function sanitizeAccount(account) {
  if (!account || typeof account !== 'object') return null;
  const windows = Array.isArray(account.windows) ? account.windows.map(sanitizeWindow).filter(Boolean) : [];
  const safe = {
    provider: account.provider,
    name: account.name,
    kind: account.kind,
    plan: account.plan,
    windows,
    readAt: account.readAt,
    lastServedAt: account.lastServedAt,
    last: account.last === true,
  };
  return safe;
}

export function pickPrimaryAccount(accounts) {
  const list = Array.isArray(accounts) ? accounts.filter(Boolean) : [];
  if (!list.length) return null;
  const marked = list.find((account) => account.last === true);
  if (marked) return marked;
  let newest = null;
  let newestTime = -Infinity;
  for (const account of list) {
    const time = parseTimestamp(account.lastServedAt);
    if (time !== null && time > newestTime) {
      newestTime = time;
      newest = account;
    }
  }
  return newest || list[0];
}

/**
 * The GPT account "overall" window is the account's main rate-limit window.
 * Preference: 7 days / weekly, then 5 hours, then 30 days / monthly, then the
 * first usable non-image window. This is one account-level window, not a
 * per-model split.
 */
export function pickGptWindow(account) {
  const windows = Array.isArray(account && account.windows) ? account.windows : [];
  const usable = windows.filter((window) => !isImageWindow(window) && windowPercents(window).remaining !== null);
  const preferred = [
    (window) => isWeeklyWindow(window),
    (window) => isFiveHourWindow(window),
    (window) => /^(30 days?|monthly|month)$/.test(normalizeWindowName(windowName(window))),
  ];
  for (const matches of preferred) {
    const found = usable.find(matches);
    if (found) return found;
  }
  return usable[0] || null;
}

function accountIndex(accounts, target) {
  const index = accounts.indexOf(target);
  return index < 0 ? null : index;
}

function gptScopedAccount(account) {
  const overall = pickGptWindow(account);
  return { ...account, windows: overall ? [overall] : [] };
}

function argonScopedAccount(account) {
  const windows = Array.isArray(account && account.windows) ? account.windows : [];
  return {
    ...account,
    windows: windows.filter((window) => isFiveHourWindow(window) || isWeeklyWindow(window)),
  };
}

function baseSummary(accounts, now) {
  const primary = pickPrimaryAccount(accounts);
  // Freshness must describe the account actually shown as primary. Using the
  // newest readAt across all accounts lets a freshly read secondary account
  // disguise a stale primary value. Other accounts' read times are listed in
  // the detail lines instead.
  const readAt = primary ? primary.readAt : null;
  return {
    accounts,
    primary,
    primaryIndex: accountIndex(accounts, primary),
    readAt,
    stale: primary ? isStale(readAt, now) : false,
  };
}

export function buildGptSummary(payload, now = Date.now()) {
  const all = payload && Array.isArray(payload.data) ? payload.data : [];
  const accounts = all.filter(isGptAccount).map(sanitizeAccount).filter(Boolean).map(gptScopedAccount);
  const base = baseSummary(accounts, now);

  if (!accounts.length) {
    return {
      ...base,
      kind: 'no-data',
      reason: 'Magpie 未返回 GPT/Codex 账户',
      window: null,
      remaining: null,
      used: null,
    };
  }

  const window = pickGptWindow(base.primary);
  const percents = windowPercents(window);
  if (!window || percents.remaining === null) {
    return {
      ...base,
      kind: 'no-data',
      reason: '主参考账号没有可用的整体额度窗口',
      window: window || null,
      remaining: null,
      used: null,
    };
  }

  return {
    ...base,
    kind: 'ok',
    reason: null,
    window,
    remaining: percents.remaining,
    used: percents.used,
    remainingDerived: percents.remainingDerived,
    usedDerived: percents.usedDerived,
  };
}

function argonWindowSummary(window) {
  if (!window) {
    return { state: 'no-data', reason: '未返回该窗口', window: null, remaining: null, used: null };
  }
  const percents = windowPercents(window);
  if (percents.remaining === null) {
    return { state: 'no-data', reason: '窗口数值缺失或非法', window, remaining: null, used: null };
  }
  return {
    state: 'ok',
    reason: null,
    window,
    remaining: percents.remaining,
    used: percents.used,
    remainingDerived: percents.remainingDerived,
    usedDerived: percents.usedDerived,
  };
}

/**
 * Argon account data is an optional Magpie-only source: accounts explicitly
 * labeled Argon in account-level fields. The official Antigravity quota source
 * is not wired, so absent a Magpie Argon label both windows stay "暂无数据".
 */
export function buildArgonSummary(payload, now = Date.now()) {
  const all = payload && Array.isArray(payload.data) ? payload.data : [];
  const accounts = all.filter(isArgonAccount).map(sanitizeAccount).filter(Boolean).map(argonScopedAccount);
  const base = baseSummary(accounts, now);
  const windows = Array.isArray(base.primary && base.primary.windows) ? base.primary.windows : [];
  const fiveHour = windows.find(isFiveHourWindow) || null;
  const weekly = windows.find(isWeeklyWindow) || null;

  return {
    ...base,
    kind: accounts.length ? 'account' : 'no-data',
    reason: accounts.length
      ? null
      : 'Magpie 未返回明确 Argon 账户；Antigravity 官方额度来源尚未接入',
    fiveHour: argonWindowSummary(fiveHour),
    weekly: argonWindowSummary(weekly),
  };
}

export function buildSummaries(payload, options = {}) {
  const now = options.now ?? Date.now();
  return {
    gpt: buildGptSummary(payload, now),
    argon: buildArgonSummary(payload, now),
    now,
  };
}

function accountPlan(account) {
  return account && account.plan ? `，套餐 ${account.plan}` : '';
}

function windowLine(window, label) {
  const percents = windowPercents(window);
  const derived = [];
  if (percents.remainingDerived) derived.push('剩余由已用推算');
  if (percents.usedDerived) derived.push('已用由剩余推算');
  const note = derived.length ? `（${derived.join('，')}）` : '';
  const prefix = label ? `${label}：` : '';
  return `${prefix}${windowName(window) || '未命名窗口'} ${formatPair(percents)}${note}，${resetText(window)}`;
}

export function gptCompactLine(summary) {
  if (!summary || summary.kind !== 'ok') {
    return `GPT 整体：暂无数据`;
  }
  const who = summary.primaryIndex === null ? '' : `（主参考账号${summary.primaryIndex + 1}）`;
  return `GPT 整体 ${formatPair(summary)} · ${resetText(summary.window)}${who}`;
}

export function argonWindowCompactLine(summary, kind) {
  const item = kind === ARGON_5H ? summary && summary.fiveHour : summary && summary.weekly;
  const label = kind === ARGON_5H ? 'Argon 5h' : 'Argon 周';
  if (!item || item.state !== 'ok') {
    return `${label}：暂无数据`;
  }
  const primary = summary.accounts.length > 1 && summary.primaryIndex !== null
    ? `（主参考账号${summary.primaryIndex + 1}）`
    : '';
  return `${label} ${formatPair(item)} · ${resetText(item.window)}${primary}`;
}

function dataNote(summary, now, error) {
  const lines = [];
  if (summary.primary) {
    const age = ageMinutes(summary.readAt, now);
    lines.push(`主参考账号读取：${formatReadAt(summary.readAt)}${age === null ? '' : `（约 ${age} 分钟前）`}`);
  } else {
    lines.push('主参考账号读取：暂无（没有可展示的账户）');
  }
  if (summary.primary && summary.stale) {
    lines.push('注意：主参考账号数据已超过 15 分钟未更新，显示为过期值。');
  }
  if (error) lines.push(`本次刷新失败，沿用上次缓存：${error}`);
  return lines;
}

export function gptDetailLines(summary, options = {}) {
  const now = options.now ?? Date.now();
  const error = options.error || null;
  const lines = ['口径：GPT/Codex 账户整体额度，不按具体模型拆分；多个账号不合计百分比。'];
  if (summary.kind !== 'ok') {
    lines.push(`暂无数据：${summary.reason || '没有可用的账户额度窗口'}。未知不等于 0。`);
    if (!summary.accounts.length) {
      lines.push('来源：Magpie /v1/magpie/quotas 未返回 GPT/Codex 账户。');
    }
    lines.push(...dataNote(summary, now, error));
    return lines;
  }

  const primaryLabel = summary.primaryIndex === null ? '主参考账号' : `账号${summary.primaryIndex + 1}`;
  lines.push(`主参考：${primaryLabel}${accountPlan(summary.primary)}；只作当前参考，不表示请求一定路由到该账号。`);
  lines.push(`整体窗口：${windowLine(summary.window)}。`);
  lines.push(`共 ${summary.accounts.length} 个 GPT/Codex 账号；下方保留每个账号，便于核对，不做合计。`);
  if (summary.accounts.length > 1) {
    lines.push('说明：时间新鲜度只按主参考账号判定；其他账号的读取时间单独列在对应账号行。');
  }

  summary.accounts.forEach((account, index) => {
    // One account-level overall window only. Do not leak goal-specific,
    // image-generation or other provider windows into this GPT view.
    const overall = pickGptWindow(account);
    const shown = overall ? windowLine(overall) : '未返回可用整体窗口';
    const marker = index === summary.primaryIndex ? '（主参考）' : '';
    lines.push(`账号${index + 1}${marker}${accountPlan(account)}：${shown}；${formatReadAtLabel(account.readAt)}。`);
  });

  lines.push(...dataNote(summary, now, error));
  return lines;
}

export function argonDetailLines(summary, kind, options = {}) {
  const now = options.now ?? Date.now();
  const error = options.error || null;
  const item = kind === ARGON_5H ? summary.fiveHour : summary.weekly;
  const label = kind === ARGON_5H ? 'Argon 5h 窗口' : 'Argon 周窗口';
  const lines = [
    '来源：当前仅支持 Magpie /v1/magpie/quotas 中明确标注 Argon 的账户（可选来源，不声称就是用户的 Argon 账户）；'
    + 'Antigravity 官方额度来源尚未接入，未取得真实 5h/周窗口。',
  ];

  if (summary.kind === 'no-data') {
    lines.push(`${label}：暂无数据。${summary.reason || 'Magpie 未返回 Argon 账户'}。未知不等于 0。`);
    lines.push(...dataNote(summary, now, error));
    return lines;
  }

  if (!item || item.state !== 'ok') {
    lines.push(`${label}：暂无数据。${item && item.reason ? item.reason : '未返回该窗口'}。未知不等于 0。`);
  } else {
    const primaryLabel = summary.primaryIndex === null ? '主参考账号' : `账号${summary.primaryIndex + 1}`;
    lines.push(`主参考：${primaryLabel}${accountPlan(summary.primary)}；只作当前参考，不表示请求一定路由到该账号。`);
    lines.push(`窗口：${windowLine(item.window)}。`);
    if (item.usedDerived) lines.push('说明：Magpie 未返回 used，已用百分比由 remaining 推算。');
  }

  lines.push(`共 ${summary.accounts.length} 个 Argon 账号；下方保留每个账号的对应窗口，不做合计。`);
  if (summary.accounts.length > 1) {
    lines.push('说明：时间新鲜度只按主参考账号判定；其他账号的读取时间单独列在对应账号行。');
  }
  summary.accounts.forEach((account, index) => {
    const windows = Array.isArray(account && account.windows) ? account.windows : [];
    const matched = windows.filter((window) => (kind === ARGON_5H ? isFiveHourWindow(window) : isWeeklyWindow(window)));
    const shown = matched.length
      ? matched.map((window) => windowLine(window)).join('；')
      : '未返回该窗口';
    const marker = index === summary.primaryIndex ? '（主参考）' : '';
    lines.push(`账号${index + 1}${marker}${accountPlan(account)}：${shown}；${formatReadAtLabel(account.readAt)}。`);
  });

  lines.push(...dataNote(summary, now, error));
  return lines;
}

export function httpGetJson(url, timeoutMs = 4000) {
  return new Promise((resolve, reject) => {
    const request = http.get(url, (response) => {
      let body = '';
      response.setEncoding('utf8');
      response.on('data', (chunk) => {
        body += chunk;
        if (body.length > MAX_RESPONSE_BYTES) {
          request.destroy(new Error('响应过大，已拒绝'));
        }
      });
      response.on('end', () => {
        const status = response.statusCode || 0;
        if (status < 200 || status >= 300) {
          reject(new Error(`HTTP ${status}`));
          return;
        }
        try {
          resolve(JSON.parse(body));
        } catch {
          reject(new Error('响应不是合法 JSON'));
        }
      });
    });
    request.setTimeout(timeoutMs, () => {
      request.destroy(new Error(`请求超时（${timeoutMs}ms）`));
    });
    request.on('error', reject);
  });
}

function errorText(reason) {
  if (reason instanceof Error) return reason.message;
  return String(reason || '未知错误');
}

/**
 * v0.2.3 registers commands only. It deliberately never calls
 * context.ui.createStatusBarItem and never mounts a composer/statusbar
 * substitute. The current Alma host exposes no public left-sidebar-bottom
 * slot; this conclusion was re-checked against 0.4.694 and is evidence-based,
 * not inherited from an older host version.
 */
export function createPlugin(context, overrides = {}) {
  const getJson = overrides.getJson || httpGetJson;
  const now = overrides.now || (() => Date.now());
  const intervalMs = overrides.intervalMs ?? REFRESH_INTERVAL_MS;
  const setIntervalFn = overrides.setIntervalFn || setInterval;
  const clearIntervalFn = overrides.clearIntervalFn || clearInterval;
  const quotasUrl = overrides.quotasUrl || MAGPIE_QUOTAS_URL;

  let disposed = false;
  let refreshing = false;
  let timer = null;
  let cachedQuotas = null;
  let quotaError = null;
  let lastSummaries = null;
  const disposables = [];

  function summaries() {
    if (!lastSummaries) {
      lastSummaries = buildSummaries(cachedQuotas, { now: now() });
    }
    return lastSummaries;
  }

  async function refresh() {
    if (disposed || refreshing) return summaries();
    refreshing = true;
    try {
      try {
        const payload = await getJson(quotasUrl);
        if (payload && Array.isArray(payload.data)) {
          cachedQuotas = payload;
          quotaError = null;
        } else {
          quotaError = '响应格式非法：缺少 data 数组';
        }
      } catch (reason) {
        quotaError = errorText(reason);
      }
      lastSummaries = buildSummaries(cachedQuotas, { now: now() });
      return lastSummaries;
    } finally {
      refreshing = false;
    }
  }

  function cacheMarker(summary) {
    if (!summary || !summary.accounts.length) return '';
    if (quotaError && cachedQuotas) return '·缓存';
    if (summary.stale) return '·旧';
    return '';
  }

  async function showDetails() {
    const data = summaries();
    const gpt = gptCompactLine(data.gpt) + cacheMarker(data.gpt);
    const five = argonWindowCompactLine(data.argon, ARGON_5H) + cacheMarker(data.argon);
    const weekly = argonWindowCompactLine(data.argon, ARGON_WEEKLY) + cacheMarker(data.argon);

    const picks = [
      { label: '↻ 立即刷新', description: '重新读取 Magpie 账户额度', value: '__refresh__' },
      { label: gpt, description: 'GPT 账户整体 · 主参考（不合计、不表示路由）', value: GPT_GROUP },
      { label: five, description: 'Argon 账户 5h 窗口', value: ARGON_5H },
      { label: weekly, description: 'Argon 账户周窗口', value: ARGON_WEEKLY },
    ];

    const selected = await context.ui.showQuickPick(picks, {
      title: 'GPT / Argon 额度',
      placeholder: '选择条目查看详情；只显示 GPT 整体与 Argon 5h/周',
    });
    if (selected === undefined || selected === null) return;
    const value = typeof selected === 'object' ? selected.value : selected;

    if (value === '__refresh__') {
      await refresh();
      return;
    }
    if (value !== GPT_GROUP && value !== ARGON_5H && value !== ARGON_WEEKLY) return;

    const current = summaries();
    const lines = value === GPT_GROUP
      ? gptDetailLines(current.gpt, { now: now(), error: quotaError })
      : argonDetailLines(current.argon, value, { now: now(), error: quotaError });
    const title = value === GPT_GROUP
      ? 'GPT 账户整体额度'
      : value === ARGON_5H
        ? 'Argon 5h 额度'
        : 'Argon 周额度';

    await context.ui.showQuickPick(
      lines.map((line) => ({ label: line, value: '__close__' })),
      { title, placeholder: 'Esc 关闭详情' },
    );
  }

  async function activate() {
    if (disposed) return { dispose() {} };

    const refreshCommand = context.commands.register('refresh', {
      title: '刷新 GPT / Argon 额度',
      description: 'Refresh GPT account overall and Argon 5h/weekly quota from Magpie',
      handler: refresh,
    });
    if (refreshCommand && typeof refreshCommand.dispose === 'function') disposables.push(refreshCommand);

    const detailsCommand = context.commands.register('details', {
      title: '查看 GPT / Argon 额度详情',
      description: 'Show GPT account overall and Argon 5h/weekly quota details',
      handler: showDetails,
    });
    if (detailsCommand && typeof detailsCommand.dispose === 'function') disposables.push(detailsCommand);

    await refresh();

    if (!disposed) {
      timer = setIntervalFn(() => {
        void refresh();
      }, intervalMs);
      if (timer && typeof timer.unref === 'function') timer.unref();
    }

    return {
      dispose,
      refresh,
      details: showDetails,
    };
  }

  function dispose() {
    if (disposed) return;
    disposed = true;
    if (timer !== null) {
      clearIntervalFn(timer);
      timer = null;
    }
    lastSummaries = null;
    for (const disposable of disposables) {
      try {
        disposable.dispose();
      } catch {
        // Best-effort cleanup only.
      }
    }
    disposables.length = 0;
  }

  return {
    activate,
    refresh,
    dispose,
    // Exposed for tests and for a future host that adds a public sidebar slot.
    summaries,
  };
}
