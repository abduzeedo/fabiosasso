// Rebuild the optional definition layer from the official Princeton WordNet 3.1 dump.
// node tools/prepare-glossary.mjs path/to/wn3.1/dict
import { readFileSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import { gzipSync } from 'node:zlib';

const [folder] = process.argv.slice(2);
if (!folder) throw Error('Provide the Princeton WordNet 3.1 dict directory');
const read = (file) => readFileSync(join(folder, file), 'utf8').split(/\r?\n/);
const asset = (file) => new URL('../assets/' + file, import.meta.url);
const accepted = readFileSync(asset('words.txt'), 'utf8').trim().split(/\s+/);
const license = read('data.noun').slice(0, 29)
  .map((s) => s.replace(/^\s*\d+\s?/, '').trimEnd()).join('\n');
if (!license.includes('WordNet 3.1 Copyright 2011 by Princeton University')) {
  throw Error('Expected the original WordNet 3.1 license header');
}

const parts = [
  ['noun', 'noun', [['s',''], ['ses','s'], ['xes','x'], ['zes','z'], ['ches','ch'], ['shes','sh'], ['men','man'], ['ies','y']]],
  ['verb', 'verb', [['s',''], ['ies','y'], ['es','e'], ['es',''], ['ed','e'], ['ed',''], ['ing','e'], ['ing','']]],
  ['adj', 'adjective', [['er',''], ['est',''], ['er','e'], ['est','e']]],
  ['adv', 'adverb', []],
];

const data = new Map();
for (const [file, part] of parts) {
  for (const line of read('data.' + file)) {
    if (!/^\d/.test(line)) continue;
    const [header, raw] = line.split(' | ');
    const [offset, , code] = header.split(' ');
    const gloss = raw.split(';')[0].trim();
    if (gloss.length < 5 || gloss.length > 195 ||
        /offensive|vulgar|obscene|derogatory|slur|racial epithet/i.test(gloss)) continue;
    const sentence = gloss[0].toUpperCase() + gloss.slice(1) + (/[.!?…]$/.test(gloss) ? '' : '.');
    data.set(code + offset, { part, sentence });
  }
}

const senses = new Map();
const byPart = new Map();
for (const line of read('index.sense')) {
  if (!line) continue;
  const [token, offset, order, uses] = line.trim().split(/\s+/);
  const [lemma, code] = token.split('%');
  if (!/^[a-z]+$/.test(lemma)) continue;
  const synset = data.get(' nvars'[Number(code[0])] + offset);
  if (!synset) continue;
  const { part, sentence } = synset;
  const sense = { score: Number(uses) * 5 - Number(order), entry: [part, sentence] };
  const key = part + ':' + lemma;
  if (!senses.has(lemma) || senses.get(lemma).score < sense.score) senses.set(lemma, sense);
  if (!byPart.has(key) || byPart.get(key).score < sense.score) byPart.set(key, sense);
}

const exceptions = new Map(parts.map(([file, part]) => [part, new Map(
  read(file + '.exc').filter(Boolean).map((line) => {
    const [form, ...roots] = line.trim().split(/\s+/);
    return [form, roots];
  })
)]));
function entry(word) {
  if (senses.has(word)) return senses.get(word).entry;
  for (const [, part, suffixes] of parts) {
    const roots = exceptions.get(part).get(word) ?? suffixes
      .filter(([suffix]) => word.endsWith(suffix))
      .map(([suffix, replacement]) => word.slice(0, -suffix.length) + replacement);
    for (const root of roots) {
      const sense = byPart.get(part + ':' + root);
      if (sense && root !== word) return [part, 'Form of ' + root + '. ' + sense.entry[1]];
    }
  }
}

const entries = {};
for (const word of accepted) {
  const definition = entry(word.toLowerCase());
  if (definition) entries[word] = definition;
}
const credits = readFileSync(asset('dictionary-credits.txt'), 'utf8').trim();
writeFileSync(asset('wordnet-LICENSE.txt'), license + '\n');
writeFileSync(asset('glossary.gz'), gzipSync(JSON.stringify({ license: license + '\n\n' + credits, entries }), { level: 9 }));
console.log(Object.keys(entries).length + ' definitions for ' + accepted.length + ' playable words');
