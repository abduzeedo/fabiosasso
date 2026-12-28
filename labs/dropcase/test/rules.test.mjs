import { readFileSync } from 'node:fs';
import { test } from 'node:test';
import assert from 'node:assert/strict';
import {
  Run,
  collapse,
  readCase,
  matches,
  WIDTH,
  HEIGHT,
  levelFor,
  fallTime,
  landing,
  index,
  dispenser,
} from '../rules.mjs';

const dictionary = new Set(
  readFileSync(new URL('../assets/words.txt', import.meta.url), 'utf8')
    .trim()
    .split(/\s+/),
);
const words = (r) => r.ready.words.map((w) => w.text);
const board = (...lines) => readCase([...Array(HEIGHT - lines.length).fill('......'), ...lines]);

// Keep the tutorial's expected crossings and chains independent of changes
// to the playable dictionary. Separate tests exercise the bundled word list.
const tutorialWords = new Set(['ART', 'TART', 'START', 'CART', 'CLUE', 'FOE', 'INK', 'SEAL', 'PINK', 'TYPEWRITER']);
function tutorial(lexicon = tutorialWords) {
  const r = new Run(lexicon, seed(31));
  r.board = board('...IN.', '..ARTK', 'DLNPTE', 'YUFSWA', 'OEGCIL');
  r.queue = ['TCME', 'SEAR', 'DION'];
  r.scan();
  r.spawn(1);
  return r;
}

for (const [opening, score] of [
  ['ART', 300],
  ['TART', 450],
  ['START', 700],
  ['CART', 1200],
]) {
  test(opening + ' has the right opening score and one INK cascade', () => {
    const r = tutorial();
    assert.deepEqual(words(r), ['ART']);
    if (opening === 'CART') r.flip();
    if (opening !== 'ART') {
      r.lock();
      r.spawn(0);
    }
    if (opening === 'START') {
      r.lock();
      r.spawn();
    }
    const before = r.active;
    assert.deepEqual(words(r), opening === 'CART' ? ['CART', 'CLUE'] : [opening]);
    const first = r.clear();
    if (opening === 'CART') {
      assert.equal(first.cells.size, 7);
      assert.equal(first.total, 1000);
    }
    assert.deepEqual(words(r), ['INK']);
    assert.equal(r.clear(2).total, 200);
    assert.deepEqual(words(r), []);
    assert.equal(r.clear(3), null);
    assert.equal(r.score, score);
    assert.equal(r.active, before);
  });
}

test('Reading directions, gaps, adjacent words and overlapping subwords', () => {
  const lexicon = new Set(['DOG', 'CAT', 'STAR', 'TART', 'START', 'ART', 'CART']);
  const read = (...lines) => matches(board(...lines), lexicon).words.map((w) => w.text);
  assert.deepEqual(read('CATDOG'), ['CAT', 'DOG']);
  assert.deepEqual(read('START.'), ['START']);
  assert.deepEqual(read('TACGOD'), []);
  assert.deepEqual(read('CA..T.'), []);
  assert.deepEqual(read('.D....', '.O....', '.G....'), ['DOG']);
  assert.deepEqual(read('.D....', '..O...', '...G..'), []);
});

test('LUST scores in both reading directions with the bundled dictionary', () => {
  const horizontal = matches(board('LUST..'), dictionary);
  const vertical = matches(board('.L....', '.U....', '.S....', '.T....'), dictionary);
  for (const result of [horizontal, vertical]) {
    assert.deepEqual(result.words.map((word) => word.text), ['LUST']);
    assert.equal(result.points, 250);
  }
});

test('Unrelated words outside a crossing score once, shared type clears once', () => {
  const b = board('..C...', '..A...', 'ARTDOG');
  const hits = matches(b, new Set(['CAT', 'DOG', 'ART']));
  assert.equal(hits.points, 500);
  assert.equal(hits.cells.size, 8);
  assert.equal(hits.cells.get(index(2, HEIGHT - 1)), 3);
  assert.ok(collapse(b, hits.cells).every((x) => !x));
});

test('Gravity preserves the order and identities of remaining type', () => {
  const b = board('..X...', '..Y...', 'CAT...', '..Z...');
  const hit = matches(b, new Set(['CAT']));
  const settled = collapse(b, hit.cells);
  const z = index(2, HEIGHT - 1);
  assert.equal(settled[z - 2 * WIDTH], b[z - 3 * WIDTH]);
  assert.equal(settled[z - WIDTH], b[z - 2 * WIDTH]);
  assert.equal(settled[z], b[z]);
  assert.equal(landing(settled, 2), HEIGHT - 4);
  assert.equal(landing(settled, 0), HEIGHT - 1);
});

test('Top row can be saved by a ten-letter word, clear bonus only once', () => {
  const r = tutorial();
  r.board = board(...[...'YPEWRITER'].map((l) => '..' + l + '...'));
  r.active.x = 2;
  r.active.y = 0;
  assert.equal(r.floor, 0);
  r.lock();
  assert.equal(r.full, true);
  assert.equal(r.clear().total, 21000);
  assert.equal(r.full, false);
  assert.equal(r.clear(), null);
  r.spawn();
  assert.equal(r.floor, HEIGHT - 1);
});

test('History accounts for one board bonus across simultaneous words', () => {
  const r = new Run(new Set(['CAT', 'DOG']));
  r.board = board('CATDOG');
  r.scan();
  const receipt = r.clear(2);
  assert.equal(receipt.total, 5400);
  assert.equal(r.history.filter((w) => w.bonus).length, 1);
  assert.equal(
    r.history.reduce((sum, w) => sum + w.points + w.bonus, 0),
    r.score,
  );
});

test('A falling piece respects the tray and the stack', () => {
  const r = tutorial();
  assert.ok(r.move(-1));
  assert.equal(r.move(-1), false);
  r.active.x = 2;
  r.active.y = HEIGHT - 5;
  assert.equal(r.move(1), false);
  const original = structuredClone(r.active);
  const queue = r.queue.slice();
  r.flip();
  assert.equal(r.active.letter, 'C');
  r.flip();
  assert.equal(r.active.letter, original.alternatives[1]);
  r.flip();
  assert.equal(r.active.letter, original.alternatives[2]);
  r.flip();
  assert.deepEqual(r.active, original);
  r.flip(-1);
  assert.equal(r.active.letter, original.alternatives[2]);
  r.flip(1);
  assert.deepEqual(r.active, original);
  for (let i = 0; i < 4; i++) r.flip(-1);
  assert.deepEqual(r.active, original);
  assert.deepEqual(r.queue, queue);
  r.lock();
  assert.equal(r.board[index(2, HEIGHT - 5)].letter, 'T');
});

test('All letters can appear and each deal includes four distinct choices', () => {
  const letters = new Set();
  const next = dispenser(seed(96));
  for (let i = 0; i < 1500; i++) {
    const faces = next();
    assert.equal(faces.length, 4);
    assert.equal(new Set(faces).size, 4);
    assert.match(faces, /[AEIOU]/);
    assert.match(faces, /[^AEIOU]/);
    for (const letter of faces) letters.add(letter);
  }
  assert.equal(letters.size, 26);
  assert.equal(levelFor(4), 1);
  assert.equal(levelFor(5), 2);
  assert.ok(fallTime(6) < fallTime(5));
});

function seed(n) {
  return () => (n = (Math.imul(1664525, n) + 1013904223) >>> 0) / 4294967296;
}

test('Long runs keep all columns compact and every tile unique', () => {
  for (let i = 1; i <= 35; i++) {
    const rng = seed(i),
      r = new Run(dictionary, rng);
    for (let j = 0; j < 120; j++) {
      for (let flips = Math.floor(rng() * 4); flips > 0; flips--) r.flip();
      r.active.x = Math.floor(rng() * WIDTH);
      r.lock();
      let chain = 1;
      if (r.full || rng() < 0.5) while (r.clear(chain)) chain++;
      const ids = r.board.filter(Boolean).map((t) => t.id);
      assert.equal(new Set(ids).size, ids.length);
      for (let x = 0; x < WIDTH; x++) {
        const floor = landing(r.board, x);
        for (let y = 0; y < HEIGHT; y++) assert.equal(!!r.board[index(x, y)], y > floor);
      }
      if (r.full) break;
      r.spawn();
    }
  }
});

test('The next piece survives automatic clearing and can still make SEAL', () => {
  const r = tutorial();
  r.flip();
  r.lock();
  r.spawn();
  r.clear();
  r.clear(2);
  assert.equal(r.active.letter, 'S');
  while (r.move(1)) {}
  r.lock();
  assert.deepEqual(words(r), ['SEAL']);
  assert.equal(r.score, 1200);
  assert.equal(r.clear().total, 250);
});

test('A dry spell changes only the last choice and leaves a real play', () => {
  const r = new Run(new Set(['DOG']));
  r.board = board('....O.', '....G.');
  r.scan();
  r.queue[0] = 'ABCF';
  r.dryDrops = 3;
  r.spawn(4);
  assert.equal(r.active.letter, 'A');
  assert.equal(r.active.alternatives, 'BCD');
  r.flip();
  r.flip();
  r.flip();
  r.lock();
  assert.deepEqual(words(r), ['DOG']);
});

test('An unplanned PINK cascade can save a full tray', () => {
  const r = tutorial();
  r.board = readCase([
    '..Q...',
    '..Q...',
    '..P...',
    '..F...',
    '..O...',
    '..EIN.',
    'STARTK',
    'DLNPTE',
    'YUFSWA',
    'OEGCIL',
  ]);
  r.active = null;
  r.scan();
  assert.equal(r.full, true);
  assert.equal(r.clear().total, 600);
  assert.deepEqual(words(r), ['PINK']);
  r.clear(2);
  assert.equal(r.full, false);
  assert.equal(r.score, 1100);
});

test('the extension window requires a playable improvement on any of the four choices', () => {
  const run = tutorial(new Set(['ART', 'TART', 'START', 'SIN']));
  run.lock();
  const original = JSON.stringify(run.board);
  run.queue[0] = 'EXQS';
  assert.equal(run.canExtend(), true);
  assert.equal(JSON.stringify(run.board), original);
  run.dictionary.delete('START');
  assert.equal(run.canExtend(), false, 'a separate SIN is not an extension');
  run.dictionary.add('SIR');
  assert.equal(run.canExtend(), true, 'SIR crosses TART');
  run.board[0] = { letter: 'B', id: 100 };
  assert.equal(run.canExtend(), false, 'clear before resolving a full case');
});

test('a tile that does not finish a word never triggers extension time', () => {
  const run = tutorial(new Set(['START']));
  run.lock();
  assert.equal(run.canExtend(), false);
});

test('a fresh letter can slide onto the top of a tall column until it has passed the gap', () => {
  const r = tutorial();
  r.board = board(...Array(HEIGHT - 1).fill('..Q...'));
  r.active.y = 0.14;
  assert.equal(r.move(1), false);
  r.active.y = 0.06;
  assert.equal(r.move(1), true);
  assert.equal(r.active.y, 0);
  assert.equal(r.floor, 0);
  r.lock();
  assert.ok(r.full);
});
test('every run starts empty with three playable opening words and four choices per piece', () => {
  const random = seed(770);
  const seen = new Set();
  for (let i = 0; i < 300; i++) {
    const r = new Run(dictionary, random);
    assert.deepEqual(r.board, Array(HEIGHT * WIDTH).fill(null));
    assert.equal(r.ready.points, 0);
    assert.equal(r.score, 0);
    assert.equal(r.floor, HEIGHT - 1);
    assert.equal(r.count, 0);
    const pieces = [r.active.letter + r.active.alternatives, ...r.queue.slice(0, 2)];
    assert.equal(pieces.length, 3);
    for (const faces of pieces) {
      assert.equal(faces.length, 4);
      assert.equal(new Set(faces).size, 4);
      assert.match(faces, /[AEIOU]/);
      assert.match(faces, /[^AEIOU]/);
    }
    const plays = [0, 1, 2].map((i) => pieces.map((p) => p[i]).join(''));
    for (const word of plays) assert.ok(dictionary.has(word), word);
    seen.add(plays[0]);
    const turns = i % 3;
    for (let n = 0; n < 3; n++) {
      if (n) r.spawn();
      for (let j = 0; j < turns; j++) r.flip();
      if (n) assert.ok(r.move(1));
      if (n === 2) assert.ok(r.move(1));
      r.lock();
      if (n < 2) assert.equal(r.ready.points, 0);
    }
    assert.deepEqual(words(r), [plays[turns]]);
    assert.equal(r.clear().total, 5100);
    assert.ok(r.board.every((tile) => !tile));
  }
  assert.ok(seen.size > 100);
});

test('a limited dictionary still starts empty with a full queue', () => {
  const r = new Run(new Set(['DOG']), () => 0);
  assert.ok(r.board.every((tile) => !tile));
  assert.equal(r.active.alternatives.length, 3);
  assert.equal(r.queue.length, 3);
});

test('a nine-letter vertical word uses the extended dictionary and score table', () => {
  const hits = matches(board(...[...'BLUEBERRY'].map((l) => '....' + l + '.')), dictionary);
  assert.equal(hits.points, 8000);
  assert.equal(hits.words[0].text, 'BLUEBERRY');
});
