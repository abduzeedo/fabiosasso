// Import English Wiktextract JSON Lines from Kaikki, in streaming passes.
// Keep only playable spellings and the extra roots used by the supplement.
import { createReadStream } from 'node:fs';
import { createInterface } from 'node:readline';
import { createGunzip } from 'node:zlib';

export function keyFor(word) {
  return word.normalize('NFD').replace(/\p{M}/gu, '').replace(/[ -]/g, '').toUpperCase();
}

const marked = new Set([
  'vulgar',
  'offensive',
  'derogatory',
  'slang',
  'obsolete',
  'rare',
  'archaic',
  'dated',
]);
export async function wiktionary(file, wanted) {
  const data = await readDump(file, wanted);
  // Some playable inflections have a root outside the 3–10 letter lexicon.
  // Resolve those too, without including them in search or keeping the entire dump.
  const roots = new Set();
  for (const group of data.senses.values())
    for (const { root } of group) {
      if (root && !wanted.has(root)) roots.add(root);
    }
  const extra = await readDump(file, roots);
  for (const [word, group] of extra.senses) data.senses.set(word, group);
  return data;
}
async function readDump(file, wanted) {
  const lines = createInterface({ input: createReadStream(file).pipe(createGunzip()) });
  const senses = new Map(),
    forms = new Map();
  for await (const line of lines) {
    const { word, pos, senses: meanings = [], forms: spellings = [] } = JSON.parse(line);
    const key = keyFor(word);
    if (!wanted.has(key)) continue;
    const lower = word === word.toLowerCase();
    if (lower)
      for (const form of spellings) {
        if (!form.form || form.tags?.includes('misspelling')) continue;
        const spelling = keyFor(form.form);
        if (spelling === key || !wanted.has(spelling)) continue;
        if (!forms.has(spelling)) forms.set(spelling, []);
        forms.get(spelling).push({ root: key, part: pos });
      }
    for (const [i, sense] of meanings.entries()) {
      const text = sense.glosses?.at(-1);
      const tags = sense.tags || [];
      if (!text || tags.includes('misspelling')) continue;
      const ref =
        sense.form_of?.[0]?.word ||
        sense.alt_of?.[0]?.word ||
        text.match(/(?:spelling|form|variant|synonym|plural) of (?:the )?([a-zA-Z-]+)\.?$/i)?.[1];
      const root = ref && keyFor(ref);
      // Favor lowercase dictionary senses over names and abbreviations.
      const score =
        (word === key.toLowerCase() ? 0 : lower ? 10 : word === key ? 30 : 33) +
        (pos === 'name' ? 35 : 0) +
        (ref ? 16 : 0) +
        (tags.some((t) => marked.has(t)) ? 12 : 0) +
        i * 0.6 +
        (text.length > 220 ? 8 : 0) +
        (text.length < 5 ? 4 : 0);
      if (!senses.has(key)) senses.set(key, []);
      senses.get(key).push({ score, part: pos, text, root });
    }
  }
  for (const group of senses.values()) group.sort((a, b) => a.score - b.score);
  return { senses, forms };
}
