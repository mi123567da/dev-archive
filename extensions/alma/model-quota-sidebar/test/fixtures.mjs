export const NOW = Date.parse('2026-11-16T09:30:00+08:00');

function codexPrimary() {
  return {
    provider: 'codex',
    name: 'Codex',
    kind: 'subscription',
    plan: 'prolite',
    user: 'primary-account@example.invalid',
    windows: [
      {
        name: '7 days',
        used: 50,
        remaining: 50,
        resetsAt: '2026-11-17T10:22:19+08:00',
      },
      {
        name: 'Image generation',
        used: 0,
        remaining: 100,
        display: 'Unknown',
        text: true,
        lane: 'images',
      },
    ],
    readAt: '2026-11-16T09:20:00+08:00',
    lastServedAt: '2026-11-16T01:21:31Z',
    last: true,
  };
}

function codexSecondary() {
  return {
    provider: 'codex',
    name: 'Codex',
    kind: 'subscription',
    plan: 'free',
    user: 'secondary-account@example.invalid',
    windows: [
      {
        name: '30 days',
        used: 24,
        remaining: 76,
        resetsAt: '2026-11-30T10:51:52+08:00',
        holdsWhy: 'credits',
      },
      {
        name: 'Image generation',
        used: 0,
        remaining: 100,
        display: 'Unknown',
        lane: 'images',
      },
    ],
    readAt: '2026-11-16T09:20:10+08:00',
    lastServedAt: '2026-11-03T02:48:51Z',
  };
}

function workbuddy() {
  return {
    provider: 'workbuddy',
    name: 'WorkBuddy',
    kind: 'subscription',
    plan: 'Free plan',
    user: 'workbuddy-account@example.invalid',
    windows: [
      { name: 'Credits', used: 0, remaining: 100, resetsAt: '2026-11-30T15:59:59Z', display: '0 / 500' },
      { name: 'Total credits', used: 7.28, remaining: 92.71, resetsAt: '2026-11-30T15:59:59Z' },
      { name: 'deepseek-v4.1-flash tokens (est.)', used: 5.14, remaining: 94.85, resetsAt: '2026-11-16T15:46:34Z' },
    ],
    readAt: '2026-11-16T09:20:20+08:00',
  };
}

/**
 * Argon is an optional Magpie account label. It is marked through an explicit
 * account label field; the arbitrary `user` string is never used for grouping
 * and must never be displayed.
 */
function argonAlias() {
  return {
    provider: 'codex',
    name: 'Codex',
    label: 'Argon',
    kind: 'subscription',
    plan: 'prolite',
    user: 'argon-alias@example.invalid',
    windows: [
      {
        name: '5 hours',
        used: 28,
        remaining: 72,
        resetsAt: '2026-11-16T14:00:00+08:00',
      },
      {
        name: '7 days',
        used: 55,
        remaining: 45,
        resetsAt: '2026-11-20T08:30:00+08:00',
      },
      {
        name: 'Image generation',
        used: 0,
        remaining: 100,
        display: 'Unknown',
        lane: 'images',
      },
    ],
    readAt: '2026-11-16T09:21:00+08:00',
    lastServedAt: '2026-11-16T01:25:00Z',
  };
}

function argonSecond() {
  return {
    provider: 'codex',
    name: 'Codex · Argon backup',
    kind: 'subscription',
    plan: 'free',
    user: 'argon-backup@example.invalid',
    windows: [
      { name: '5h', used: 90, remaining: 10, resetsAt: '2026-11-16T13:00:00+08:00' },
      { name: 'Weekly', used: 80, remaining: 20, resetsAt: '2026-11-19T09:00:00+08:00' },
    ],
    readAt: '2026-11-16T09:19:00+08:00',
    lastServedAt: '2026-11-10T01:00:00Z',
  };
}

export const quotas = {
  object: 'list',
  data: [codexPrimary(), codexSecondary(), workbuddy(), argonAlias()],
};

export const quotasNoArgon = {
  object: 'list',
  data: [codexPrimary(), codexSecondary(), workbuddy()],
};

export const quotasArgonPartial = {
  object: 'list',
  data: [
    codexPrimary(),
    codexSecondary(),
    workbuddy(),
    {
      ...argonAlias(),
      windows: [{ name: '7 days', used: 55, remaining: 45, resetsAt: '2026-11-20T08:30:00+08:00' }],
    },
  ],
};

export const quotasTwoArgon = {
  object: 'list',
  data: [codexPrimary(), codexSecondary(), workbuddy(), { ...argonAlias(), last: true }, argonSecond()],
};

export const quotasAntigravityNamedArgon = {
  object: 'list',
  data: [
    codexPrimary(),
    codexSecondary(),
    workbuddy(),
    {
      provider: 'antigravity-acp',
      name: 'Gemini 4 Argon',
      kind: 'subscription',
      plan: 'Pro',
      windows: [{ name: '5 hours', used: 99, remaining: 1 }],
      readAt: '2026-11-16T09:22:00+08:00',
    },
  ],
};
