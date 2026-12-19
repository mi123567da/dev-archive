import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import {
  ARGON_5H,
  ARGON_WEEKLY,
  GPT_GROUP,
  MAGPIE_QUOTAS_URL,
  REFRESH_INTERVAL_MS,
  argonDetailLines,
  argonWindowCompactLine,
  buildArgonSummary,
  buildGptSummary,
  buildSummaries,
  createPlugin,
  gptCompactLine,
  gptDetailLines,
  isArgonAccount,
  isFiveHourWindow,
  isGptAccount,
  isWeeklyWindow,
  pickGptWindow,
  pickPrimaryAccount,
  windowPercents,
} from '../lib.mjs';
import {
  NOW,
  quotas,
  quotasAntigravityNamedArgon,
  quotasArgonPartial,
  quotasNoArgon,
  quotasTwoArgon,
} from './fixtures.mjs';

function makeContext() {
  const context = {
    statusBarCalls: 0,
    items: [],
    registeredCommands: [],
    disposedCommands: [],
    quickPicks: [],
    ui: {},
    commands: {
      register(name, definition) {
        context.registeredCommands.push({ name, definition });
        return {
          dispose() {
            context.disposedCommands.push(name);
          },
        };
      },
    },
  };
  context.ui = {
    createStatusBarItem() {
      context.statusBarCalls += 1;
      throw new Error('v0.2.3 must not create status bar items');
    },
    async showQuickPick(picks, options) {
      context.quickPicks.push({ picks, options });
      return undefined;
    },
  };
  return context;
}

function makeGetJson({ payload = quotas, error = null, urls = null } = {}) {
  return async (url) => {
    if (urls) urls.push(url);
    if (url !== MAGPIE_QUOTAS_URL) throw new Error(`unexpected URL: ${url}`);
    if (error) throw new Error(error);
    return payload;
  };
}

function scriptedQuickPick(context, answers) {
  let index = 0;
  context.ui.showQuickPick = async (picks, options) => {
    context.quickPicks.push({ picks, options });
    const answer = answers[index];
    index += 1;
    return typeof answer === 'function' ? answer(picks) : answer;
  };
}

function command(context, name) {
  const found = context.registeredCommands.find((entry) => entry.name === name);
  assert.ok(found, `command missing: ${name}`);
  return found.definition;
}

test('GPT group is one account-level entry, not a per-model split', () => {
  const summary = buildGptSummary(quotas, NOW);
  assert.equal(summary.kind, 'ok');
  assert.equal(summary.accounts.length, 2, 'Argon alias must not be counted in the GPT group');
  assert.equal(summary.primaryIndex, 0);
  assert.equal(summary.window.name, '7 days');
  assert.equal(summary.remaining, 50);
  assert.equal(summary.used, 50);
  assert.ok(summary.accounts.every((account) => account.windows.length === 1));
  assert.deepEqual(summary.accounts[0].windows.map((window) => window.name), ['7 days']);
  assert.deepEqual(summary.accounts[1].windows.map((window) => window.name), ['30 days']);

  const line = gptCompactLine(summary);
  assert.equal(line, 'GPT 整体 剩 50% / 已用 50% · 重置 11-17 10:22（主参考账号1）');
  assert.doesNotMatch(line, /Sol|Astra|GPT-6|模型/);
});

test('GPT multi-account details keep every account and never print a total percentage', () => {
  const summary = buildGptSummary(quotas, NOW);
  const text = gptDetailLines(summary, { now: NOW }).join('\n');
  assert.match(text, /账号1（主参考）/);
  assert.match(text, /账号2/);
  assert.match(text, /76%/);
  assert.match(text, /不做合计/);
  assert.doesNotMatch(text, /63%/, 'must not sum 50% + 76% into an aggregate');
  assert.doesNotMatch(text, /primary-account@example\.invalid/);
  assert.doesNotMatch(text, /secondary-account@example\.invalid/);
  assert.doesNotMatch(text, /Image generation/);
  assert.doesNotMatch(text, /WorkBuddy/);
  assert.doesNotMatch(text, /deepseek|V4\.1/i);
  assert.match(text, /整体窗口：7 days/);
  assert.match(text, /账号2，套餐 free：30 days/);
});

test('summaries and refresh results are anonymized: no user, holds or routed cost', async () => {
  const gpt = buildGptSummary(quotas, NOW);
  const argon = buildArgonSummary(quotas, NOW);
  const serialized = JSON.stringify({ gpt, argon });
  assert.doesNotMatch(serialized, /example\.invalid/);
  assert.doesNotMatch(serialized, /"user"/);
  assert.doesNotMatch(serialized, /"holds"/);
  assert.doesNotMatch(serialized, /routed|cacheRead|cost/);
  assert.ok(!('user' in gpt.accounts[0]));
  assert.ok(gpt.accounts[0].windows.every((window) => !('holds' in window)));

  const context = makeContext();
  const plugin = createPlugin(context, {
    now: () => NOW,
    setIntervalFn: () => 1,
    clearIntervalFn: () => {},
    getJson: makeGetJson(),
  });
  const handle = await plugin.activate();
  const result = await handle.refresh();
  assert.doesNotMatch(JSON.stringify(result), /example\.invalid/);
  handle.dispose();
});

test('explicit Argon account label is found in Magpie fields; 5h and weekly are both reported', () => {
  const summary = buildArgonSummary(quotas, NOW);
  assert.equal(summary.kind, 'account');
  assert.equal(summary.accounts.length, 1);
  assert.equal(summary.primaryIndex, 0);
  assert.equal(summary.fiveHour.state, 'ok');
  assert.equal(summary.fiveHour.remaining, 72);
  assert.equal(summary.fiveHour.used, 28);
  assert.equal(summary.weekly.state, 'ok');
  assert.equal(summary.weekly.remaining, 45);
  assert.equal(summary.weekly.used, 55);
  assert.deepEqual(summary.accounts[0].windows.map((window) => window.name), ['5 hours', '7 days']);

  assert.equal(
    argonWindowCompactLine(summary, ARGON_5H),
    'Argon 5h 剩 72% / 已用 28% · 重置 11-16 14:00',
  );
  assert.equal(
    argonWindowCompactLine(summary, ARGON_WEEKLY),
    'Argon 周 剩 45% / 已用 55% · 重置 11-20 08:30',
  );

  const fiveDetail = argonDetailLines(summary, ARGON_5H, { now: NOW }).join('\n');
  assert.match(fiveDetail, /5 hours/);
  assert.match(fiveDetail, /账号1（主参考）/);
  assert.match(fiveDetail, /官方额度来源尚未接入/);
  assert.match(fiveDetail, /不声称就是用户的 Argon 账户/);
  assert.doesNotMatch(fiveDetail, /argon-alias@example\.invalid/);
});

test('Argon absent: both windows show 暂无数据, never 0', () => {
  const summary = buildArgonSummary(quotasNoArgon, NOW);
  assert.equal(summary.kind, 'no-data');
  assert.equal(summary.fiveHour.state, 'no-data');
  assert.equal(summary.weekly.state, 'no-data');
  assert.equal(argonWindowCompactLine(summary, ARGON_5H), 'Argon 5h：暂无数据');
  assert.equal(argonWindowCompactLine(summary, ARGON_WEEKLY), 'Argon 周：暂无数据');
  const detail = argonDetailLines(summary, ARGON_5H, { now: NOW }).join('\n');
  assert.match(detail, /未知不等于 0/);
  assert.doesNotMatch(detail, /0%/);
});

test('Argon partial data: missing 5h is 暂无数据 while weekly stays real', () => {
  const summary = buildArgonSummary(quotasArgonPartial, NOW);
  assert.equal(summary.kind, 'account');
  assert.equal(summary.fiveHour.state, 'no-data');
  assert.equal(summary.weekly.state, 'ok');
  assert.equal(summary.weekly.remaining, 45);
  assert.equal(argonWindowCompactLine(summary, ARGON_5H), 'Argon 5h：暂无数据');
  assert.match(argonWindowCompactLine(summary, ARGON_WEEKLY), /^Argon 周 剩 45%/);
});

test('Antigravity model named "Gemini 4 Argon" is not treated as the Argon account', () => {
  const antigravity = quotasAntigravityNamedArgon.data[3];
  assert.equal(isArgonAccount(antigravity), false);
  const summary = buildArgonSummary(quotasAntigravityNamedArgon, NOW);
  assert.equal(summary.kind, 'no-data');
  assert.equal(summary.accounts.length, 0);
});

test('plugin never creates a status bar item (no composer/statusbar substitute)', async () => {
  const context = makeContext();
  const plugin = createPlugin(context, {
    now: () => NOW,
    intervalMs: 10_000,
    setIntervalFn: () => 1,
    clearIntervalFn: () => {},
    getJson: makeGetJson(),
  });
  const handle = await plugin.activate();
  assert.equal(context.statusBarCalls, 0);
  assert.equal(context.items.length, 0);

  await handle.refresh();
  await command(context, 'details').handler();
  assert.equal(context.statusBarCalls, 0);
  handle.dispose();
  assert.equal(context.statusBarCalls, 0);
});

test('only refresh and details commands are registered, no statusbar contribution', async () => {
  const context = makeContext();
  const plugin = createPlugin(context, {
    now: () => NOW,
    setIntervalFn: () => 1,
    clearIntervalFn: () => {},
    getJson: makeGetJson(),
  });
  const handle = await plugin.activate();
  assert.deepEqual(context.registeredCommands.map((entry) => entry.name).sort(), ['details', 'refresh']);
  assert.equal(command(context, 'refresh').title, '刷新 GPT / Argon 额度');
  assert.equal(command(context, 'details').title, '查看 GPT / Argon 额度详情');
  assert.deepEqual(
    Object.keys(plugin).sort(),
    ['activate', 'dispose', 'refresh', 'summaries'],
  );
  handle.dispose();
});

test('details quick pick shows exactly refresh + GPT + Argon 5h + Argon weekly', async () => {
  const context = makeContext();
  scriptedQuickPick(context, [
    (picks) => picks.find((pick) => pick.value === GPT_GROUP),
    undefined,
  ]);
  const plugin = createPlugin(context, {
    now: () => NOW,
    setIntervalFn: () => 1,
    clearIntervalFn: () => {},
    getJson: makeGetJson(),
  });
  const handle = await plugin.activate();
  await command(context, 'details').handler();

  assert.equal(context.quickPicks.length, 2);
  const first = context.quickPicks[0];
  assert.equal(first.options.title, 'GPT / Argon 额度');
  assert.deepEqual(
    first.picks.map((pick) => pick.value),
    ['__refresh__', GPT_GROUP, ARGON_5H, ARGON_WEEKLY],
  );
  assert.match(first.picks[1].label, /^GPT 整体 剩 50%/);
  assert.match(first.picks[2].label, /^Argon 5h 剩 72%/);
  assert.match(first.picks[3].label, /^Argon 周 剩 45%/);

  const second = context.quickPicks[1];
  assert.equal(second.options.title, 'GPT 账户整体额度');
  assert.ok(second.picks.some((pick) => /账号1（主参考）/.test(pick.label)));
  assert.ok(second.picks.some((pick) => /账号2/.test(pick.label)));
  handle.dispose();
});

test('details Argon entry opens the 5h detail and keeps accounts separate', async () => {
  const context = makeContext();
  scriptedQuickPick(context, [
    (picks) => picks.find((pick) => pick.value === ARGON_5H),
    undefined,
  ]);
  const plugin = createPlugin(context, {
    now: () => NOW,
    setIntervalFn: () => 1,
    clearIntervalFn: () => {},
    getJson: makeGetJson(),
  });
  const handle = await plugin.activate();
  await command(context, 'details').handler();
  const second = context.quickPicks[1];
  assert.equal(second.options.title, 'Argon 5h 额度');
  const text = second.picks.map((pick) => pick.label).join('\n');
  assert.match(text, /5 hours/);
  assert.match(text, /账号1（主参考）/);
  assert.doesNotMatch(text, /argon-alias@example\.invalid/);
  handle.dispose();
});

test('refresh is re-entrant guarded and only calls Magpie', async () => {
  let release;
  const gate = new Promise((resolve) => {
    release = resolve;
  });
  let callCount = 0;
  const urls = [];
  const plugin = createPlugin(makeContext(), {
    now: () => NOW,
    getJson: async (url) => {
      urls.push(url);
      callCount += 1;
      await gate;
      return quotas;
    },
  });

  const first = plugin.refresh();
  const second = plugin.refresh();
  await Promise.resolve();
  assert.equal(callCount, 1);
  release();
  await Promise.all([first, second]);
  assert.equal(callCount, 1);
  assert.deepEqual(urls, [MAGPIE_QUOTAS_URL]);
  assert.ok(!urls.some((url) => url.includes('23001') || url.includes('antigravity')));
});

test('quota failure with cache: keeps values, marks 缓存, and reports the error', async () => {
  let fail = false;
  const context = makeContext();
  const plugin = createPlugin(context, {
    now: () => NOW,
    setIntervalFn: () => 1,
    clearIntervalFn: () => {},
    getJson: async (url) => {
      if (url !== MAGPIE_QUOTAS_URL) throw new Error(`unexpected URL: ${url}`);
      if (fail) throw new Error('connect ECONNREFUSED');
      return quotas;
    },
  });
  const handle = await plugin.activate();
  fail = true;
  await handle.refresh();

  scriptedQuickPick(context, [
    (picks) => picks.find((pick) => pick.value === GPT_GROUP),
    undefined,
  ]);
  await command(context, 'details').handler();

  const first = context.quickPicks[0];
  assert.match(first.picks[1].label, /·缓存$/);
  assert.match(first.picks[2].label, /·缓存$/);
  const detail = context.quickPicks[1].picks.map((pick) => pick.label).join('\n');
  assert.match(detail, /ECONNREFUSED/);
  assert.match(detail, /沿用上次缓存/);
  assert.match(detail, /50%/);
  handle.dispose();
});

test('quota failure without cache: shows 暂无数据 and the error, not zero', async () => {
  const context = makeContext();
  const plugin = createPlugin(context, {
    now: () => NOW,
    setIntervalFn: () => 1,
    clearIntervalFn: () => {},
    getJson: async () => {
      throw new Error('timeout');
    },
  });
  const handle = await plugin.activate();

  scriptedQuickPick(context, [
    (picks) => picks.find((pick) => pick.value === GPT_GROUP),
    undefined,
  ]);
  await command(context, 'details').handler();

  const first = context.quickPicks[0];
  assert.equal(first.picks[1].label, 'GPT 整体：暂无数据');
  assert.equal(first.picks[2].label, 'Argon 5h：暂无数据');
  assert.equal(first.picks[3].label, 'Argon 周：暂无数据');
  const detail = context.quickPicks[1].picks.map((pick) => pick.label).join('\n');
  assert.match(detail, /暂无数据/);
  assert.match(detail, /timeout/);
  assert.doesNotMatch(detail, /0%/);
  handle.dispose();
});

test('stale readAt marks 旧 and explains the 15 minute threshold', async () => {
  const stale = structuredClone(quotas);
  stale.data.forEach((account) => {
    account.readAt = '2026-11-16T06:00:00+08:00';
  });
  const context = makeContext();
  const plugin = createPlugin(context, {
    now: () => NOW,
    setIntervalFn: () => 1,
    clearIntervalFn: () => {},
    getJson: makeGetJson({ payload: stale }),
  });
  const handle = await plugin.activate();

  scriptedQuickPick(context, [
    (picks) => picks.find((pick) => pick.value === GPT_GROUP),
    undefined,
  ]);
  await command(context, 'details').handler();

  assert.match(context.quickPicks[0].picks[1].label, /·旧$/);
  assert.match(context.quickPicks[0].picks[2].label, /·旧$/);
  const detail = context.quickPicks[1].picks.map((pick) => pick.label).join('\n');
  assert.match(detail, /已超过 15 分钟未更新/);
  handle.dispose();
});

test('freshness uses the displayed primary readAt, not a newer secondary readAt', async () => {
  const payload = structuredClone(quotasNoArgon);
  payload.data[0].readAt = '2026-11-16T09:00:00+08:00'; // 30 minutes before NOW
  payload.data[1].readAt = '2026-11-16T09:29:00+08:00'; // 1 minute before NOW

  const summary = buildGptSummary(payload, NOW);
  assert.equal(summary.primaryIndex, 0, 'account 1 stays the displayed primary');
  assert.equal(summary.readAt, payload.data[0].readAt, 'summary time must be the primary readAt');
  assert.equal(summary.stale, true, 'a fresh secondary must not hide a stale primary');

  const detail = gptDetailLines(summary, { now: NOW }).join('\n');
  assert.match(detail, /主参考账号读取：2026-11-16 09:00/);
  assert.match(detail, /主参考账号数据已超过 15 分钟未更新/);
  assert.match(detail, /账号2.*读取 2026-11-16 09:29/, 'secondary read time is listed separately');

  const context = makeContext();
  scriptedQuickPick(context, [
    (picks) => picks.find((pick) => pick.value === GPT_GROUP),
    undefined,
  ]);
  const plugin = createPlugin(context, {
    now: () => NOW,
    setIntervalFn: () => 1,
    clearIntervalFn: () => {},
    getJson: makeGetJson({ payload }),
  });
  const handle = await plugin.activate();
  await command(context, 'details').handler();
  assert.match(context.quickPicks[0].picks[1].label, /·旧$/, 'UI stale marker follows the primary readAt');
  handle.dispose();
});

test('a Codex account whose user string contains argon stays in GPT, not Argon', () => {
  const account = {
    provider: 'codex',
    name: 'Codex',
    kind: 'subscription',
    plan: 'prolite',
    user: 'argon-looking-user@example.invalid',
    windows: [{ name: '7 days', used: 50, remaining: 50, resetsAt: '2026-11-17T10:22:19+08:00' }],
    readAt: '2026-11-16T09:20:00+08:00',
    last: true,
  };
  assert.equal(isArgonAccount(account), false);
  const payload = { data: [account] };
  const gpt = buildGptSummary(payload, NOW);
  const argon = buildArgonSummary(payload, NOW);
  assert.equal(gpt.accounts.length, 1);
  assert.equal(gpt.kind, 'ok');
  assert.equal(argon.kind, 'no-data');
  assert.equal(argon.accounts.length, 0);
});

test('invalid and unknown numbers are rejected or derived, never coerced to zero', () => {
  assert.equal(windowPercents({ remaining: 'abc', used: 'abc' }).remaining, null);
  assert.equal(windowPercents({ remaining: 150 }).remaining, null);
  assert.equal(windowPercents({ remaining: -1 }).remaining, null);
  assert.equal(windowPercents({ remaining: 100, display: 'Unknown', lane: 'images' }).remaining, null);
  assert.deepEqual(
    windowPercents({ used: 28 }),
    { remaining: 72, used: 28, remainingDerived: true, usedDerived: false },
  );
  assert.deepEqual(
    windowPercents({ remaining: 72 }),
    { remaining: 72, used: 28, remainingDerived: false, usedDerived: true },
  );

  const invalid = structuredClone(quotas);
  invalid.data[0].windows[0].remaining = 'abc';
  invalid.data[0].windows[0].used = 'abc';
  const summary = buildGptSummary(invalid, NOW);
  assert.equal(summary.kind, 'no-data');
  assert.equal(summary.remaining, null);
  assert.match(gptCompactLine(summary), /暂无数据/);
});

test('window name variants are recognized without accepting the wrong window', () => {
  assert.ok(isFiveHourWindow({ name: '5 hours' }));
  assert.ok(isFiveHourWindow({ name: '5h' }));
  assert.ok(isFiveHourWindow({ name: '5-hour limit' }));
  assert.ok(isFiveHourWindow({ name: '五小时' }));
  assert.ok(!isFiveHourWindow({ name: '7 days' }));
  assert.ok(isWeeklyWindow({ name: '7 days' }));
  assert.ok(isWeeklyWindow({ name: 'weekly' }));
  assert.ok(isWeeklyWindow({ name: 'Weekly limit' }));
  assert.ok(isWeeklyWindow({ name: '7d' }));
  assert.ok(!isWeeklyWindow({ name: '5 hours' }));
});

test('GPT window preference: weekly first, then 5h, then monthly, skipping image/unknown', () => {
  const account = {
    windows: [
      { name: 'Image generation', remaining: 100, display: 'Unknown', lane: 'images' },
      { name: '30 days', remaining: 70 },
      { name: '5 hours', remaining: 80 },
      { name: '7 days', remaining: 50 },
    ],
  };
  assert.equal(pickGptWindow(account).name, '7 days');
  assert.equal(pickGptWindow({ windows: [account.windows[0], account.windows[1], account.windows[2]] }).name, '5 hours');
  assert.equal(pickGptWindow({ windows: [account.windows[0], account.windows[1]] }).name, '30 days');
  assert.equal(pickGptWindow({ windows: [account.windows[0]] }), null);
});

test('primary account: explicit last wins, otherwise newest lastServedAt', () => {
  const marked = { id: 'marked', last: true, lastServedAt: '2026-11-01T00:00:00Z' };
  const newer = { id: 'newer', lastServedAt: '2026-11-16T00:00:00Z' };
  assert.equal(pickPrimaryAccount([newer, marked]).id, 'marked');
  assert.equal(pickPrimaryAccount([newer, { id: 'older', lastServedAt: '2026-11-10T00:00:00Z' }]).id, 'newer');
  assert.equal(pickPrimaryAccount([]), null);
});

test('multiple Argon accounts: primary is marked and all accounts stay in details', () => {
  const summary = buildArgonSummary(quotasTwoArgon, NOW);
  assert.equal(summary.accounts.length, 2);
  assert.equal(summary.primaryIndex, 0);
  assert.equal(summary.fiveHour.remaining, 72);
  const detail = argonDetailLines(summary, ARGON_5H, { now: NOW }).join('\n');
  assert.match(detail, /账号1（主参考）/);
  assert.match(detail, /账号2/);
  assert.match(detail, /10%/);
  assert.doesNotMatch(detail, /argon-backup@example\.invalid/);
});

test('manifest is command-only: no status bar, sidebar component or DOM mount', () => {
  const manifest = JSON.parse(readFileSync(new URL('../manifest.json', import.meta.url), 'utf8'));
  assert.equal(manifest.version, '0.2.3');
  assert.deepEqual(manifest.contributes, {});
  assert.equal(manifest.permissions.length, 0);
  assert.ok(!('statusBar' in manifest.contributes));
  assert.ok(!('components' in manifest.contributes));
  assert.ok(!('sidebar' in manifest.contributes));
  assert.doesNotMatch(manifest.description, /composer|statusbar|状态栏/i);
});

test('Argon compact lines name the primary account only when multiple accounts exist', () => {
  const one = buildArgonSummary(quotas, NOW);
  assert.equal(argonWindowCompactLine(one, ARGON_5H), 'Argon 5h 剩 72% / 已用 28% · 重置 11-16 14:00');
  assert.doesNotMatch(argonWindowCompactLine(one, ARGON_WEEKLY), /主参考账号/);

  const two = buildArgonSummary(quotasTwoArgon, NOW);
  assert.match(argonWindowCompactLine(two, ARGON_5H), /（主参考账号1）$/);
  assert.match(argonWindowCompactLine(two, ARGON_WEEKLY), /（主参考账号1）$/);
});

test('summary payload exposes only GPT and Argon groups; WorkBuddy/image stay hidden', () => {
  const data = buildSummaries(quotas, NOW);
  assert.deepEqual(Object.keys(data).sort(), ['argon', 'gpt', 'now']);
  const serialized = JSON.stringify(data);
  assert.doesNotMatch(serialized, /WorkBuddy|workbuddy|deepseek|Image generation|Credits|Total credits/);
  assert.doesNotMatch(serialized, /Sol|Astra|GPT-6/);
  assert.ok(data.gpt.accounts.every((account) => account.windows.length === 1));
  assert.ok(data.argon.accounts.every((account) => account.windows.every((window) => /^(5 hours|7 days)$/.test(window.name))));
});

test('derived percentage side is disclosed instead of being presented as source data', () => {
  const summary = buildGptSummary({
    data: [{
      provider: 'codex',
      name: 'Codex',
      windows: [{ name: '7 days', used: 40, resetsAt: '2026-11-17T10:22:19+08:00' }],
      readAt: '2026-11-16T09:20:00+08:00',
      last: true,
    }],
  }, NOW);
  const detail = gptDetailLines(summary, { now: NOW }).join('\n');
  assert.match(detail, /剩 60% \/ 已用 40%/);
  assert.match(detail, /剩余由已用推算/);
});

test('lifecycle: timer cleared, commands disposed, no items created', async () => {
  const context = makeContext();
  let timerCallback = null;
  let timerCleared = false;
  let fetches = 0;
  const plugin = createPlugin(context, {
    now: () => NOW,
    intervalMs: REFRESH_INTERVAL_MS,
    setIntervalFn: (callback) => {
      timerCallback = callback;
      return 42;
    },
    clearIntervalFn: (id) => {
      assert.equal(id, 42);
      timerCleared = true;
    },
    getJson: async () => {
      fetches += 1;
      return quotas;
    },
  });
  const handle = await plugin.activate();
  assert.equal(fetches, 1);
  assert.equal(typeof timerCallback, 'function');

  handle.dispose();
  assert.equal(timerCleared, true);
  assert.deepEqual(context.disposedCommands.sort(), ['details', 'refresh']);
  assert.equal(context.statusBarCalls, 0);

  timerCallback();
  await new Promise((resolve) => setImmediate(resolve));
  assert.equal(fetches, 1, 'disposed plugin must not refresh');
  assert.equal(context.statusBarCalls, 0);
});
