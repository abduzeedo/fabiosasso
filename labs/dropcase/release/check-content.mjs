// Offline preflight. No external requests. Use --review to emit sensitive rows locally.
import {readFileSync, writeFileSync} from 'node:fs';
import {gunzipSync, gzipSync} from 'node:zlib';
import {strict as assert} from 'node:assert';
const read = path => readFileSync(new URL('../' + path, import.meta.url));
const asset = name => read('assets/' + name).toString('utf8').trim();
for (const name of ['words.txt','dictionary-credits.txt','words-LICENSE.txt',
    'anton-LICENSE.txt','barlow-semi-condensed-LICENSE.txt','fredoka-LICENSE.txt']) {
    assert(read('ios/Resources/' + name).equals(read('assets/' + name)), 'Native asset differs: ' + name);
}
const glossary = JSON.parse(gunzipSync(read('assets/glossary.gz')));
if (process.argv.includes('--sync-credits')) {
    const credits = asset('wordnet-LICENSE.txt') + '\n\n' + asset('dictionary-credits.txt') + '\n';
    if (credits !== glossary.license) {
        assert.equal(glossary.license.replaceAll('LETTRIX','DROPCASE').replaceAll('Lettrix','Dropcase'), credits,
            'Unexpected change to embedded rights notices. Review them manually.');
        glossary.license = credits;
        const packed = gzipSync(JSON.stringify(glossary), {level:9});
        assert.deepEqual(JSON.parse(gunzipSync(packed)), glossary);
        writeFileSync(new URL('../assets/glossary.gz',import.meta.url), packed);
    }
}
const {entries, license} = glossary;
const words = new Set(asset('words.txt').split(/\s+/));
assert(Object.keys(entries).length > 0 && Object.keys(entries).length <= words.size);
for (const name of ['wordnet-LICENSE.txt','dictionary-credits.txt']) {
    assert(license.includes(asset(name)), 'Embedded credits differ: ' + name);
}
const daily = JSON.parse(asset('ranking.json'));
assert.equal(daily.openings.length, daily.words.length);
for (const word of daily.words) {
    assert(words.has(word) && daily.clues[word]?.trim(), 'Missing mystery word or clue: ' + word);
}
const flags = {
    language: /fuck|shit|cunt/i,
    adult: /penis|vagina|anal sex|sexual intercourse/i,
    derogatory: /slur|derogatory|racial epithet/i,
    selfHarm: /suicide|self.harm/i,
};
const totals = Object.fromEntries(Object.keys(flags).map(k=>[k,0]));
function screen(kind, word, text) {
    const labels = Object.keys(flags).filter(k=>flags[k].test(word + ' ' + text));
    for (const label of labels) totals[label]++;
    if (labels.length && process.argv.includes('--review')) {
        console.log(JSON.stringify({kind, word, text, labels}));
    }
}
for (const [word, [part, text]] of Object.entries(entries)) {
    assert(words.has(word), 'Unexpected glossary word: ' + word);
    assert(part && text?.trim(), 'Incomplete meaning: ' + word);
    screen('definition', word, text);
}
for (const word of daily.words) screen('clue', word, daily.clues[word]);
console.error(Object.keys(entries).length, 'definitions for', words.size, 'playable words and', daily.words.length, 'daily clues. Triage hits:', totals);
console.error('Review potential matches manually. The patterns miss content and include false positives.');
