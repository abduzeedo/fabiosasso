import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { Run, WIDTH } from '../rules.mjs';
import { glyphsFor, posters, viewport } from '../posters.mjs';
import { typeset } from '../interlude.mjs';
import { Readouts, frameReadouts, scoreLine } from '../readouts.mjs';

const outlines = JSON.parse(readFileSync(new URL('../assets/posters.json', import.meta.url)));
const rect = (left, top, width, height) => ({ left, top, width, height, bottom: top + height });
const desktop = [rect(460, 24, 360, 600), rect(236, 236, 147, 49), rect(897, 236, 147, 49)];
const phone = [rect(31, 109, 328, 546.67), rect(31, 702, 96, 27), rect(282, 702, 77, 27)];
const close = (a, b) => assert.ok(Math.abs(a - b) < 1e-6, a + ' ≠ ' + b);
const text = (line) => line.map((s) => s.letter).join('');

test('the camera covers the playing field and projects the score and queue into their slots', () => {
  for (const boxes of [desktop, phone]) {
    const layout = frameReadouts(...boxes);
    const { view, score, next } = layout;
    const board = boxes[0];
    const unit = board.width / WIDTH;
    assert.equal(layout.stacked, boxes === phone);
    assert.ok(view.left <= viewport.left && view.top <= viewport.top);
    assert.ok(view.left + view.width >= viewport.left + viewport.width);
    for (const [i, slot] of [score, next].entries()) {
      assert.ok(slot.x >= view.left && slot.x + slot.w <= view.left + view.width);
      assert.ok(slot.y >= view.top && slot.y + slot.h <= view.top + view.height);
      close(board.left + slot.x * unit, boxes[i + 1].left);
      close(board.top + slot.y * unit, boxes[i + 1].top);
    }
  }
});

for (const style of Object.keys(posters)) {
  const glyphs = glyphsFor(outlines[style], style);
  test(style + ' uses the Game over numerals and accent comma, fitting even a long score', () => {
    for (const boxes of [desktop, phone]) {
      const { score, stacked } = frameReadouts(...boxes);
      for (const value of ['0', '5,100', '1,234,567,890']) {
        const digits = scoreLine(glyphs, style, value, score, !stacked);
        const { letters } = typeset(glyphs, style, value);
        assert.equal(text(digits), value);
        const scale = digits[0].scale;
        let edge = score.x;
        for (const [i, digit] of digits.entries()) {
          assert.equal(digit.kind, letters[i].kind);
          assert.equal(digit.rz, letters[i].rz);
          close(digit.scale, letters[i].scale * scale);
          const half = (glyphs[digit.letter].width * digit.scale) / 2;
          const left = digit.x + 0.5 - half;
          if (stacked && !i) close(left, score.x);
          assert.ok(left >= edge - 1e-6);
          edge = left + half * 2;
          assert.ok(edge <= score.x + score.w + 1e-6);
        }
        if (!stacked) close(edge, score.x + score.w);
      }
    }
  });
}

function fixture() {
  const run = new Run(new Set(['CAT', 'DOG', 'INK']), () => 0.5);
  const readouts = new Readouts({}, {});
  readouts.layout = frameReadouts(...phone);
  readouts.updateScore('0', 0);
  readouts.preview(run, 0, 1);
  const glyphs = glyphsFor(outlines.gloss, 'gloss');
  function draw(t, still = false) {
    const line = [];
    const moving = readouts.draw(line, glyphs, 'gloss', t, still);
    return { line, moving };
  }
  return { readouts, run, draw };
}

test('rapid turns in both directions keep alternatives hidden and leave Next alone', () => {
  const { readouts, run, draw } = fixture();
  const first = draw(300);
  const queue = run.queue
    .slice(0, 2)
    .map((q) => q[0])
    .join('');
  assert.ok(first.line[1].scale > first.line[2].scale);
  assert.equal(readouts.next.textContent, queue.split('').join(' '));
  let t = 300;
  for (const direction of [1, 1, -1, 1, -1, -1]) {
    run.flip(direction);
    t += 35;
    readouts.preview(run, t, direction);
    const { line, moving } = draw(t + 10);
    assert.equal(moving, false);
    assert.equal(text(line), '0' + queue);
    assert.equal(line.length, 3);
    assert.deepEqual(line.slice(1, 3), first.line.slice(1, 3));
  }
  assert.deepEqual(draw(t + 200), first);
});

test('a drop removes old choices and advances the second preview into the first slot', () => {
  const { readouts, run, draw } = fixture();
  const { line } = draw(300);
  run.lock();
  readouts.preview(run, 310, 1);
  assert.equal(draw(310).line.length, 3);
  run.spawn();
  readouts.preview(run, 600, 1);
  const start = draw(600).line;
  assert.equal(run.active.letter, line[1].letter);
  assert.equal(start[1].letter, line[2].letter);
  close(start[1].x, line[2].x);
  close(start[1].scale, line[2].scale);
  const final = draw(900).line;
  close(final[1].x, line[1].x);
  assert.equal(final.length, 3);
});

test('reduced motion settles a new score immediately and a reset clears cached type', () => {
  const { readouts, draw } = fixture();
  draw(300);
  readouts.updateScore('5,100', 400);
  assert.ok(draw(450).moving);
  const result = draw(450, true);
  assert.equal(result.moving, false);
  assert.equal(text(result.line.slice(0, 5)), readouts.score.textContent);
  assert.deepEqual(draw(800), result);
  readouts.reset();
  assert.deepEqual(draw(900).line, []);
});
