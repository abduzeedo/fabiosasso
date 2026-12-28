import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { gunzipSync } from 'node:zlib';
import { WordBook, findWords } from '../journal.mjs';

test('Unique words persist across games', () => {
  const storage = new Map();
  const book = new WordBook(storage);
  book.collect([{ text: 'ART' }, { text: 'INK' }, { text: 'TYPEWRITER' }, { text: 'ART' }]);
  assert.equal(book.size, 3);
  assert.deepEqual(new WordBook(storage).words, new Set(['ART', 'INK', 'TYPEWRITER']));
});

test('WordNet definitions supplement the full playable dictionary', () => {
  const file = (name) => readFileSync(new URL('../assets/' + name, import.meta.url));
  const { entries, license } = JSON.parse(gunzipSync(file('glossary.gz')));
  const words = new Set(file('words.txt').toString().trim().split(/\s+/));
  assert.match(license, /WordNet 3.1 Copyright 2011/);
  assert.doesNotMatch(license, /Wiktionary|Kaikki/);
  assert.ok(Object.keys(entries).length < words.size);
  for (const [word, [part, meaning]] of Object.entries(entries)) {
    assert.ok(words.has(word) && part.trim() && meaning.trim(), word);
  }
  assert.match(entries.CAT[1], /feline/i);
  assert.match(entries.CATS[1], /Form of cat/i);
  assert.ok(entries.TYPEWRITER[1]);
  assert.ok(words.has('ZYMITE'));
  assert.equal(entries.ZYMITE, undefined);
});

test('iOS and web ship the same playable dictionary', () => {
  const web = readFileSync(new URL('../assets/words.txt', import.meta.url));
  const native = readFileSync(new URL('../ios/Resources/words.txt', import.meta.url));
  assert.ok(web.equals(native));
});

test('Dictionary lookup finds exact words and limits prefix suggestions without requiring a collection', () => {
  const words = new Set(
    readFileSync(new URL('../assets/words.txt', import.meta.url), 'utf8')
      .trim()
      .split(/\s+/),
  );
  // Prefix search stops at the first later spelling in this set.
  assert.deepEqual([...words], [...words].sort());
  assert.deepEqual(findWords(words, 'CAT', 30), ['CAT']);
  assert.deepEqual(findWords(words, 'AARD', 1), ['AARDVARK', 'AARDVARKS']);
  assert.deepEqual(findWords(words, 'ZZZZZZZZ', 30), []);
  const prefix = findWords(words, 'ZY', 30);
  assert.ok(prefix.length > 0 && prefix.length <= 31);
  assert.ok(prefix.every((word) => word.startsWith('ZY')));
});
