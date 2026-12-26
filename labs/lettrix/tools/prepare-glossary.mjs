// Optional offline build with Node, wordnet-db 3.1.14 and the Kaikki English Wiktionary export.
// node tools/prepare-glossary.mjs path/to/wordnet-db/dict path/to/english.jsonl.gz
// See assets/dictionary-credits.txt for sources and license terms.
// The game only reads the prebuilt glossary when a player opens the word sheet.
import { readFileSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import { gzipSync } from 'node:zlib';

import { wiktionary } from './wiktionary.mjs';
import { buildEntries } from './definitions.mjs';
const [folder, dump] = process.argv.slice(2);
if (!folder || !dump) throw Error('Provide wordnet-db/dict and the English Wiktionary .jsonl.gz dump');
const read = (file) => readFileSync(join(folder, file), 'utf8').split(/\r?\n/);
const output = (file) => new URL('../assets/' + file, import.meta.url);
const accepted = new Set(readFileSync(output('words.txt'), 'utf8').trim().split(/\s+/));
const wordnetLicense = read('data.noun')
  .slice(0, 29)
  .map((s) => s.replace(/^\s*\d+\s?/, '').trimEnd())
  .join('\n');
const data = new Map();
for (const type of ['noun', 'verb', 'adj', 'adv']) {
  for (const line of read('data.' + type)) {
    if (!/^\d/.test(line)) continue;
    const [header, raw] = line.split(' | ');
    const [offset, , part, count, ...tokens] = header.split(' ');
    const forms = tokens.slice(0, parseInt(count, 16) * 2).filter((_, i) => i % 2 === 0);
    const gloss = raw.split(';')[0].trim();
    if (
      gloss.length < 5 ||
      gloss.length > 195 ||
      /offensive|vulgar|obscene|derogatory|slur|racial epithet/i.test(gloss)
    )
      continue;
    data.set(part + offset, { forms, gloss, type });
  }
}
const senses = new Map();
for (const line of read('index.sense')) {
  if (!line) continue;
  const [token, offset, order, uses] = line.trim().split(/\s+/);
  const [lemma, code] = token.split('%');
  const word = lemma.toUpperCase();
  if (!accepted.has(word)) continue;
  const synset = data.get(' nvars'[Number(code[0])] + offset);
  if (!synset || !synset.forms.includes(lemma)) continue;
  const score = Number(uses) * 5 - Number(order);
  if (senses.has(word) && senses.get(word).score >= score) continue;
  senses.set(word, { score, definition: [synset.type, synset.gloss] });
}
const wordnet = new Map([...senses].map(([word, sense]) => [word, sense.definition]));
const supplement = new Map();
const wanted = new Set(accepted);
// The supplement includes original definitions, variant spellings (~), and
// inflections (=) absent from the source data. Only letters in the game can score.
const rows = readFileSync(new URL('supplement.tsv', import.meta.url), 'utf8')
  .trim()
  .split(/\r?\n/);
for (const row of rows) {
  const [word, part, text] = row.split('\t');
  if (!accepted.has(word) || !part || !text || supplement.has(word))
    throw Error('Invalid supplemental entry ' + word);
  supplement.set(word, { part, text });
  if (/^[=~]/.test(text)) wanted.add(text.slice(1));
}
const { senses: wiki, forms } = await wiktionary(dump, wanted);
const entries = buildEntries(accepted, wordnet, wiki, forms, supplement);
const license = wordnetLicense + '\n\n' + readFileSync(output('dictionary-credits.txt'), 'utf8');
writeFileSync(output('wordnet-LICENSE.txt'), wordnetLicense + '\n');
writeFileSync(output('glossary.gz'), gzipSync(JSON.stringify({ license, entries }), { level: 9 }));
console.log(accepted.size + ' playable words with definitions');
