import { test } from 'node:test';
import assert from 'node:assert/strict';
import { HEIGHT, WIDTH, readCase, index, collapse, matches, fallTime } from '../rules.mjs';
import { drift, flight, fallingY, rebound, contacts, collapseFlights, popOrder } from '../physics.mjs';

const board = (...lines) => readCase([...Array(HEIGHT - lines.length).fill('......'), ...lines]);

test('drift accelerates toward the level speed, independent of frame rate', () => {
  const a = { y: 0, speed: 0 },
    b = { ...a };
  for (let i = 0; i < 120; i++) assert.equal(drift(a, 6, 1, 1000 / 60), false);
  drift(b, 6, 1, 2000);
  assert.ok(Math.abs(a.y - b.y) < 1e-10);
  assert.ok(Math.abs(a.speed - b.speed) < 1e-10);
  assert.ok(a.speed > 0.9 && a.speed < 1000 / fallTime(1));
  assert.equal(drift(b, 6, 1, 6000), true);
  assert.equal(b.y, 6);
});

test('fall distance controls time and impact velocity without crossing the floor', () => {
  const long = flight(0.27, 8, 200, 0.76, true);
  const short = flight(0.27, 2, 200, 0.76, true);
  assert.equal(fallingY(long, 0), 0.27);
  assert.ok(long.speed > short.speed);
  assert.ok(long.duration > short.duration);
  assert.ok(fallingY(long, 200 + long.duration / 2) < 4);
  assert.ok(Math.abs(fallingY(long, long.end) - long.to) < 1e-10);
  assert.equal(fallingY(long, 5000), long.to);
  assert.equal(flight(2, 2, 200, 0.7, true).end, 200);
});
test('a strong landing makes a higher bounce that settles well within one cell', () => {
  assert.equal(rebound(-10, 45), 0);
  assert.ok(rebound(55, 45) > rebound(55, 1));
  assert.ok(rebound(55, 45) < 0.25);
  assert.ok(rebound(155, 45) > 0 && rebound(155, 45) < rebound(55, 45));
  assert.equal(rebound(250, 45), 0);
});
test('an impact travels only to adjacent tiles with decreasing strength and a delay', () => {
  const b = board('AX...K', 'BY....', 'CZ....', 'D.....');
  const source = { id: index(0, HEIGHT - 4), x: 0, y: HEIGHT - 4 };
  const hits = contacts(b, source, 200, 8);
  const support = hits.filter((h) => !h.side);
  assert.equal(support.length, 4);
  for (let i = 1; i < support.length; i++) {
    assert.ok(support[i].strength < support[i - 1].strength);
    assert.ok(support[i].at > support[i - 1].at);
    assert.equal(support[i].id, source.id + i * WIDTH);
  }
  assert.ok(hits.some((h) => h.id === source.id + 1));
  assert.ok(!hits.some((h) => h.id === source.id + WIDTH - 1 || h.id === source.id - 1));
});
test('each surviving tile falls to its new row and the lower one lands first', () => {
  const b = board('..X...', '..Y...', 'CAT...', '..Z...');
  const hit = matches(b, new Set(['CAT']));
  const after = collapse(b, hit.cells);
  const drops = collapseFlights(b, after, 15);
  const [low, high] = [...drops.values()];
  assert.equal(drops.size, 2);
  assert.equal(after[index(2, low.to)].letter, 'Y');
  assert.equal(after[index(2, high.to)].letter, 'X');
  assert.equal(high.to, high.from + 1);
  assert.ok(low.end < high.end);
  assert.equal(low.at, 15);
});
test('a crossing pops once per letter in reading order', () => {
  const b = board('..D...', '..O...', 'RAG...');
  const hit = matches(b, new Set(['DOG', 'RAG']));
  const order = popOrder(hit);
  assert.equal(order.size, 5);
  for (const word of hit.words)
    assert.deepEqual(
      word.cells.map((i) => order.get(i)),
      [0, 1, 2],
    );
});

test('the last half row accelerates into the stack and contact speed is stable', () => {
  const speeds = [30, 60, 120].map((hz) => {
    const p = { y: 0, speed: 0 };
    for (let i = 0; i < hz * 7; i++) {
      if (drift(p, 6, 1, 1000 / hz)) break;
    }
    assert.equal(p.y, 6);
    assert.ok(p.speed > 6 && p.speed < 8);
    return p.speed;
  });
  assert.ok(Math.max(...speeds) - Math.min(...speeds) < 0.001);
});

test('Gloss compresses before takeoff, then rebounds in three diminishing arcs', () => {
  const at = (ms) => rebound(ms, 40, true);
  assert.equal(at(40), 0);
  assert.ok(at(130) > 0.37 && at(130) < 0.4);
  assert.ok(at(267) > at(338) && at(338) > 0);
  assert.equal(at(370), 0);
  assert.ok(at(130) > rebound(130, 40));
});
