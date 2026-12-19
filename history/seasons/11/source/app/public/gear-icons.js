// 职业专属武器命名、四季元素配色与 6 部位矢量 SVG 图标（纯表现层，不改变底层 item.id 与数值）
export const SEASON_PALETTES = Object.freeze({
  spring: { main: '#8fd19e', glow: '#f5c8d8', accent: '#c9f0b8', trail: '#a5df9e', stroke: '#6cb882', bg: 'rgba(143, 209, 158, 0.16)', label: '春木' },
  summer: { main: '#ff9b54', glow: '#ffe194', accent: '#ffb770', trail: '#ffa65c', stroke: '#e87e3c', bg: 'rgba(255, 155, 84, 0.16)', label: '夏火' },
  autumn: { main: '#e6a24c', glow: '#f7d89c', accent: '#f0b868', trail: '#e09d44', stroke: '#cc8634', bg: 'rgba(230, 162, 76, 0.16)', label: '秋金' },
  winter: { main: '#8be4f5', glow: '#def7ff', accent: '#b7f0fb', trail: '#9ce6f5', stroke: '#5fc0d8', bg: 'rgba(139, 228, 245, 0.16)', label: '冬冰' },
});

export const FORGE_TIERS = Object.freeze(['初锻', '精炼', '灵淬', '神铸']);

export const CHARACTER_WEAPONS = Object.freeze({
  shade: { spring: '春木·青藤长弓', summer: '夏火·流萤炎弓', autumn: '秋金·落枫猎弓', winter: '冬冰·霜月寒弓' },
  blade: { spring: '春木·青岚太刀', summer: '夏火·赤焰长刀', autumn: '秋金·断枫斩刀', winter: '冬冰·寒霜御刀' },
  bloom: { spring: '春木·繁樱花杖', summer: '夏火·向阳灵杖', autumn: '秋金·桂魄花杖', winter: '冬冰·雪莲圣杖' },
  gale:  { spring: '春木·拂柳风铃', summer: '夏火·炽翼灵铃', autumn: '秋金·肃风金铃', winter: '冬冰·冰晶唤灵铃' },
});

const SLOT_BASE_NAMES = Object.freeze({
  head: '兜帽',
  chest: '护甲',
  legs: '护腿',
  boots: '行靴',
  charm: '护符',
  weapon: '战刃',
});

export function forgeTierLabel(level = 1) {
  const idx = Math.max(0, Math.min(FORGE_TIERS.length - 1, (Number(level) || 1) - 1));
  return FORGE_TIERS[idx];
}

export function gearDisplayName(slotId, season, character, fallbackElement = '') {
  if (slotId === 'weapon') {
    const byChar = CHARACTER_WEAPONS[character]?.[season];
    if (byChar) return byChar;
  }
  const el = SEASON_PALETTES[season]?.label || (fallbackElement ? `${fallbackElement}·` : '');
  const prefix = SEASON_PALETTES[season] ? `${SEASON_PALETTES[season].label}·` : (fallbackElement ? `${fallbackElement}·` : '');
  return `${prefix}${SLOT_BASE_NAMES[slotId] || '装备'}`;
}

export function weaponEffectStyle(weapon, fallbackSeason = null) {
  const season = weapon?.season || fallbackSeason;
  const palette = SEASON_PALETTES[season];
  if (!palette) return null;
  const level = Math.max(1, Math.min(4, Number(weapon?.level) || 1));
  return {
    season,
    level,
    palette,
    glowAlpha: 0.28 + (level - 1) * 0.14,
    widthScale: 1 + (level - 1) * 0.22,
  };
}

function weaponShapeSvg(character, stroke, fill) {
  if (character === 'shade') {
    return `<path d="M11 26c6-2 11-7 13-15" stroke="${stroke}" stroke-width="2.1"/><path d="M11 26 24 11" stroke-opacity=".65" stroke-width="1.2"/><path d="M10 20 27 9m0 0-4.2.5m4.2-.5-.8 4.1" stroke="${fill}" stroke-width="1.8"/>`;
  }
  if (character === 'blade') {
    return `<path d="M9 27 26 8c1 2.2-.3 5.2-3 8.2L12 27Z" fill="${fill}" fill-opacity=".28" stroke="${stroke}" stroke-width="1.9"/><path d="m8 22 6 6" stroke-width="2"/>`;
  }
  if (character === 'bloom') {
    return `<path d="M10 27 22 14" stroke="${stroke}" stroke-width="2"/><circle cx="24" cy="12" r="4.2" fill="${fill}" fill-opacity=".3" stroke="${stroke}" stroke-width="1.7"/><circle cx="24" cy="12" r="1.4" fill="${fill}"/>`;
  }
  if (character === 'gale') {
    return `<path d="M18 8c3.6 0 6 2.8 6 6.5l1.6 3.5H10.4L12 14.5C12 10.8 14.4 8 18 8Z" fill="${fill}" fill-opacity=".28" stroke="${stroke}" stroke-width="1.8"/><circle cx="18" cy="21" r="2.2" fill="${fill}"/><path d="M12 24.5c2 1.2 4 1.5 6 .6 2 .9 4 .6 6-.6" stroke-width="1.4" stroke-opacity=".8"/>`;
  }
  return `<path d="M9 27 26 8l-2 6-11 13Z" fill="${fill}" fill-opacity=".28" stroke="${stroke}" stroke-width="1.9"/>`;
}

function slotShapeSvg(slotId, character, stroke, fill) {
  if (slotId === 'weapon') return weaponShapeSvg(character, stroke, fill);
  if (slotId === 'head') {
    return `<path d="M10 22c0-6.5 3.6-11 8-12.5 4.4 1.5 8 6 8 12.5l-3.5 3h-9Z" fill="${fill}" fill-opacity=".26" stroke="${stroke}" stroke-width="1.8"/><path d="M13.5 20.5c1.5-1.5 7.5-1.5 9 0" stroke-width="1.5"/>`;
  }
  if (slotId === 'chest') {
    return `<path d="M10 11.5 14.5 9l3.5 2 3.5-2 4.5 2.5-1.5 5.5-2-.5V26h-9v-9.5l-2 .5Z" fill="${fill}" fill-opacity=".26" stroke="${stroke}" stroke-width="1.8"/>`;
  }
  if (slotId === 'legs') {
    return `<path d="M12 10h12l1.2 16h-4.8l-2.4-8.5L15.6 26h-4.8Z" fill="${fill}" fill-opacity=".26" stroke="${stroke}" stroke-width="1.8"/>`;
  }
  if (slotId === 'boots') {
    return `<path d="M12 10h6v9l6.5 2.5V26H11.5v-5.5L12 10Z" fill="${fill}" fill-opacity=".26" stroke="${stroke}" stroke-width="1.8"/>`;
  }
  return `<polygon points="18,8 25,18 18,28 11,18" fill="${fill}" fill-opacity=".3" stroke="${stroke}" stroke-width="1.8"/><circle cx="18" cy="18" r="2.2" fill="${fill}"/>`;
}

export function gearIconSvg(slotId, season = 'spring', character = 'shade', level = 0, size = 36) {
  const palette = SEASON_PALETTES[season] || { main: '#d8c59e', glow: '#f3e7c6', stroke: '#c7b287', bg: 'rgba(216,197,158,0.12)' };
  const lvl = Math.max(0, Math.min(4, Number(level) || 0));
  const stars = lvl > 0
    ? `<g transform="translate(0,0)">${Array.from({ length: lvl }, (_, i) => `<circle cx="${8 + i * 4.6}" cy="30.5" r="1.5" fill="${palette.glow}"/>`).join('')}</g>`
    : '';
  return `<svg class="gear-svg-icon" viewBox="0 0 36 36" width="${size}" height="${size}" fill="none" stroke="${palette.main}" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><rect x="2" y="2" width="32" height="32" rx="8" fill="${palette.bg}" stroke="${palette.stroke}" stroke-opacity="${lvl > 0 ? '0.85' : '0.4'}" stroke-width="${lvl > 0 ? '1.6' : '1.1'}"/>${slotShapeSvg(slotId, character, palette.main, palette.glow)}${stars}</svg>`;
}
