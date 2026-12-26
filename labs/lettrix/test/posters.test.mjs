import { readFileSync } from 'node:fs';
import assert from 'node:assert/strict';
import { test } from 'node:test';
import * as T from '../vendor/three.webgpu.min.js';
import { glyphsFor, makeLetter, headline, posters, splashView, viewport } from '../posters.mjs';
import { WIDTH, HEIGHT } from '../rules.mjs';

import { typeset, demoLetter, pauseLetter } from '../interlude.mjs';

const outlines = JSON.parse(readFileSync(new URL('../assets/posters.json', import.meta.url)));

test('the game camera frames the board with equal margins on all sides', () => {
  assert.equal(viewport.left, viewport.top);
  assert.equal(viewport.width + 2 * viewport.left, WIDTH);
  assert.equal(viewport.height + 2 * viewport.top, HEIGHT);
});

for (const style of Object.keys(posters)) {
  test(style + ' has a full playable alphabet and a separate splash wordmark', () => {
    const glyphs = glyphsFor(outlines[style], style);
    const title = headline(glyphs, style);
    assert.equal(title.map((s) => s.letter).join(''), 'DROPCASE');
    for (const sprite of title) {
      assert.ok(Number.isFinite(sprite.rz));
      const half = (glyphs[sprite.letter].width * sprite.sx) / 2;
      assert.ok(sprite.x + 0.5 - half >= splashView.left);
      assert.ok(sprite.x + 0.5 + half <= splashView.left + splashView.width);
      assert.ok(sprite.y + 0.5 - posters[style].title / 2 >= splashView.top);
      assert.ok(sprite.y + 0.5 + posters[style].title / 2 <= splashView.top + splashView.height);
    }
    for (const letter of 'ABCDEFGHIJKLMNOPQRSTUVWXYZ') {
      const mesh = makeLetter(T, glyphs[letter].contour, style);
      mesh.computeBoundingBox();
      const { x, y, z } = mesh.boundingBox.getSize(new T.Vector3());
      assert.ok(x > 0.1 && x < 1.08 && y > 0.67 && y < 1.08 && z > 0.08, letter);
      assert.ok(mesh.attributes.normal.array.every(Number.isFinite), letter);
      mesh.dispose();
    }
  });
}

for (const style of Object.keys(posters)) {
  test(style + ' fits every score digit, pause and tutorial in the camera', () => {
    const glyphs = glyphsFor(outlines[style], style);
    for (const text of ['0', '1,234,567,890', 'PAUSED', 'CAT']) {
      const { letters, view } = typeset(glyphs, style, text);
      assert.equal(letters.map((s) => s.letter).join(''), text);
      let end = view.left;
      for (const s of letters) {
        const half = (glyphs[s.letter].width * s.scale) / 2;
        assert.ok(s.x + 0.5 - half >= end);
        end = s.x + 0.5 + half;
        assert.ok(end < view.left + view.width);
        const halfHeight = s.scale * (posters[style].height / 2 + posters[style].bevel);
        assert.ok(s.y + 0.5 - halfHeight >= view.top);
        assert.ok(s.y + 0.5 + halfHeight < view.top + view.height);
      }
    }
    for (const num of '0123456789,') {
      const mesh = makeLetter(T, glyphs[num].contour, style);
      assert.ok(mesh.attributes.position.count > 0);
      assert.ok(mesh.attributes.normal.array.every(Number.isFinite));
      mesh.dispose();
    }
    const { letters } = typeset(glyphs, style, 'CAT');
    assert.ok(demoLetter(letters[2], 2, 0).y < letters[2].y);
    letters.forEach((s, i) => {
      assert.equal(demoLetter(s, i, 1200).kind, 2);
      assert.equal(demoLetter(s, i, 2900).letter, s.letter);
    });
  });
}

test('pause title lands in sequence and settles into an arch without moving the base letters', () => {
  const base = { rz: 0 };
  const contact = pauseLetter(base, 0, 260);
  assert.ok(contact.sx > 1 && contact.sy < 1);
  assert.ok(pauseLetter(base, 5, 260).rx < 0);
  const end = Array.from({ length: 6 }, (_, i) => pauseLetter(base, i, 800));
  assert.ok(end[0].y > end[2].y);
  assert.equal(end[0].y, end[5].y);
  assert.deepEqual(
    end.map((s) => s.kind),
    [0, 0, 2, 0, 0, 0],
  );
  end.forEach((s, i) => assert.deepEqual(s, pauseLetter(base, i, 1000)));
  assert.deepEqual(base, { rz: 0 });
});

test('lesson poses slide, flip, land, and clear without changing the source glyph', () => {
  const glyph = { letter: 'T' };
  const pose = (lesson, ms) => demoLetter(glyph, 2, ms, lesson);
  assert.equal(pose(0, 300).letter, 'X');
  assert.deepEqual(pose(0, 300), pose(0, 12000));
  assert.equal(pose(1, 1200).x - pose(0, 300).x, 1);
  assert.equal(pose(1, 12000).letter, 'X');
  assert.equal(pose(2, 0).letter, 'X');
  assert.equal(pose(2, 1200).letter, 'T');
  assert.ok(Math.abs(pose(2, 120).ry) > 1);
  assert.equal(pose(2, 1200).x, pose(3, 1200).x);
  assert.ok(pose(2, 12000).y < pose(3, 1200).y);
  assert.ok(pose(3, 280).sx > 1);
  assert.deepEqual(pose(3, 1200), pose(3, 12300));
  assert.deepEqual(glyph, { letter: 'T' });
});
