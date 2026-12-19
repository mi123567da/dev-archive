// Markup helpers for the three upgrade-choice cards.
//
// The pet art is deliberately represented by stable CSS classes instead of
// embedding an image URL in each card.  The stylesheet can then crop the
// existing four-frame atlases at the appropriate size.

const PET_IDS = new Set(['dragon', 'dog']);

function escapeHtml(value) {
  return String(value)
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;')
    .replaceAll("'", '&#39;');
}

function choiceSource(choice) {
  if (!choice || typeof choice !== 'object') return '';
  if (typeof choice.skillId === 'string') return choice.skillId;
  if (typeof choice.skill === 'string') return choice.skill;
  return typeof choice.id === 'string' ? choice.id : '';
}

function isShadowSource(source) {
  return source === 'shadowOrb' || /(?:^|[:_-])shadow(?:Orb|[-_]orb)$/.test(source);
}

/**
 * Return safe, presentational markup for an upgrade-card icon.
 *
 * Only known IDs select special artwork.  Unknown choices never become class
 * names or attributes, and therefore fall back to the caller's text glyph.
 */
export function iconMarkup(choice, fallbackGlyph = '✧') {
  const source = choiceSource(choice);
  const petId = choice && typeof choice === 'object' ? choice.petId : undefined;

  if (typeof petId === 'string' && PET_IDS.has(petId)) {
    return `<span class="choice-icon choice-icon-${petId}" aria-hidden="true"></span>`;
  }

  const isShadowSkill = isShadowSource(source) || choice?.name === '影弹';
  if (isShadowSkill) {
    return '<span class="choice-icon choice-icon-orb" aria-hidden="true"></span>';
  }

  return `<span class="choice-icon" aria-hidden="true">${escapeHtml(fallbackGlyph ?? '')}</span>`;
}

export { escapeHtml };
