const labels = {
  adj: 'adjective',
  adv: 'adverb',
  intj: 'interjection',
  pron: 'pronoun',
  conj: 'conjunction',
  prep: 'preposition',
  det: 'determiner',
  num: 'number',
  name: 'proper noun',
  prep_phrase: 'phrase',
  postp: 'postposition',
};
function sentence(text) {
  const clean = text.trim().replace(/\x60/g, '‘').replace(/\s+/g, ' ');
  return clean[0].toUpperCase() + clean.slice(1) + (/[.!?…]$/.test(clean) ? '' : '.');
}
function formName(key, part, root, source = '') {
  const name = root.toLowerCase();
  if (/plural of/i.test(source) || part === 'noun') return 'Plural of ' + name + '.';
  if (part === 'adj' || part === 'adv')
    return (key.endsWith('EST') ? 'Superlative' : 'Comparative') + ' of ' + name + '.';
  if (/past participle/i.test(source) && !source.includes('simple past'))
    return 'Past participle of ' + name + '.';
  if (/past/i.test(source) || key.endsWith('ED')) return 'Past tense of ' + name + '.';
  if (key.endsWith('ING')) return 'Present participle of ' + name + '.';
  if (key.endsWith('S')) return 'Present tense of ' + name + '.';
  return 'Form of ' + name + '.';
}

export function buildEntries(accepted, wordnet, wiki, forms, supplement) {
  // Resolve an inflection against the matching sense of its root. A link
  // like "plural of cats" should never be the only explanation when we have
  // the root. Stop at cycles between alternate spellings.
  function resolve(key, preferred, seen = new Set()) {
    if (seen.has(key) || seen.size >= 6) return;
    const path = new Set(seen).add(key);
    const linked = (root, part, variant, source) => {
      const def = resolve(root, part, path);
      if (!def) return;
      const prefix = variant ? '' : formName(key, part, root, source) + ' ';
      return [part, prefix + def[1]];
    };
    const extra = supplement.get(key);
    if (
      extra &&
      (!preferred || preferred === extra.part || !wiki.get(key)?.some((s) => s.part === preferred))
    ) {
      if (!/^[=~]/.test(extra.text)) return [extra.part, sentence(extra.text)];
      const result = linked(extra.text.slice(1), extra.part, extra.text[0] === '~');
      if (result) return result;
    }
    const wn = wordnet.get(key);
    if (wn && (!preferred || wn[0] === preferred)) return [wn[0], sentence(wn[1])];
    const senses = wiki.get(key) || [];
    // Prefer the familiar plural even when there's another specialized sense.
    if (!preferred && key.endsWith('S')) {
      const plural = senses.find(
        (s) => s.part === 'noun' && s.score < 27 && /^plural of /i.test(s.text) && s.root,
      );
      if (plural) {
        const result = linked(plural.root, plural.part, false, plural.text);
        if (result) return result;
      }
    }
    const ranked = preferred
      ? [...senses.filter((s) => s.part === preferred), ...senses.filter((s) => s.part !== preferred)]
      : senses;
    for (const { part, text, root } of ranked) {
      if (!root) return [part, sentence(text)];
      const inflected =
        /^(plural |simple past |past participle |present participle |third-person |comparative |superlative )/i.test(
          text,
        );
      if (!inflected && !/^(?:[^.]{0,60}(?:form|spelling) of |variant of |synonym of )/i.test(text))
        return [part, sentence(text)];
      const result = linked(root, part, !inflected, text);
      if (result) return result;
    }
    for (const { root, part } of forms.get(key) || []) {
      const result = linked(root, part, false);
      if (result) return result;
    }
    if (wn) return [wn[0], sentence(wn[1])];
    if (senses.length) return [senses[0].part, sentence(senses[0].text)];
  }
  const entries = {},
    missing = [];
  for (const word of accepted) {
    const pair = resolve(word);
    if (!pair) {
      missing.push(word);
      continue;
    }
    const [part, text] = pair;
    entries[word] = [labels[part] || part, text];
  }
  if (missing.length)
    throw Error(
      'Missing definitions for ' + missing.length + ' words including ' + missing.slice(0, 30).join(' '),
    );
  return entries;
}
