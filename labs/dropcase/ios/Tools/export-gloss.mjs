// Run with Node from any directory. Pillow is used to bake the outline masks.
import { readFileSync, writeFileSync, mkdirSync, copyFileSync } from 'node:fs';
import { execFileSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import * as Three from '../../vendor/three.webgpu.min.js';
import { glyphsFor, makeLetter, headline, lacquer } from '../../posters.mjs';

const resource = (name) => fileURLToPath(new URL('../Resources/' + name, import.meta.url));
const webAsset = (name) => new URL('../../assets/' + name, import.meta.url);
const raw = JSON.parse(readFileSync(webAsset('posters.json')));
for (const style of ['gloss', 'relief', 'punch']) {
  const glyphs = glyphsFor(raw[style], style);
  const entries = {};
  const meshData = [];
  const indexData = [];
  let offset = 0;
  let baseVertex = 0;
  mkdirSync(resource(''), { recursive: true });
  for (const [slot, [letter, glyph]] of Object.entries(glyphs).entries()) {
    const geometry = makeLetter(Three, glyph.contour, style);
    const { position, normal, uv, color } = geometry.attributes;
    // The flat posters use baked linear RGB in place of the lacquer normal.
    const surface = color ?? normal;
    const vertices = Buffer.alloc(position.count * 32);
    for (let i = 0; i < position.count; i++) {
      [
        position.getX(i),
        position.getY(i),
        position.getZ(i),
        surface.getX(i),
        surface.getY(i),
        surface.getZ(i),
        uv.getX(i),
        1 - uv.getY(i),
      ].forEach((value, j) => vertices.writeFloatLE(value, i * 32 + j * 4));
    }
    const indices = geometry.index?.array ?? Array.from({ length: position.count }, (_, i) => i);
    const indexBytes = Buffer.alloc(indices.length * 4);
    for (let i = 0; i < indices.length; i++) indexBytes.writeUInt32LE(baseVertex + indices[i], i * 4);
    entries[letter] = { offset, count: indices.length, width: glyph.width, slot };
    offset += indices.length;
    baseVertex += position.count;
    meshData.push(vertices);
    indexData.push(indexBytes);
  }

  writeFileSync(resource(style + '.mesh'), Buffer.concat(meshData));
  writeFileSync(resource(style + '.indices'), Buffer.concat(indexData));
  writeFileSync(
    resource(style + '.json'),
    JSON.stringify({ glyphs: entries, title: headline(glyphs, style) }),
  );
}
for (const [name, orange] of [
  ['black', false],
  ['orange', true],
]) {
  const canvas = { width: 384 };
  lacquer(
    {
      canvas,
      createImageData: (w, h) => ({ data: new Uint8ClampedArray(w * h * 4) }),
      putImageData: ({ data }) => writeFileSync(resource(name + '.rgba'), data),
    },
    orange,
  );
}
for (const style of ['gloss', 'relief'])
  execFileSync('python3', [fileURLToPath(new URL('./bake-masks.py', import.meta.url)), resource(''), style], {
    stdio: 'inherit',
  });
for (const name of ['words.txt', 'words-LICENSE.txt', 'dictionary-credits.txt']) {
  copyFileSync(webAsset(name), resource(name));
}
const rules = readFileSync(new URL('../../rules.mjs', import.meta.url), 'utf8');
writeFileSync(resource('starters.txt'), rules.match(/const starters = `([^`]+)`/)[1].trim() + '\n');
// Share the native UV layout with the browser's batched shadows and lacquer.
for (const name of ['shadows.png', 'relief-shadows.png', 'normals.png']) {
  copyFileSync(resource(name), webAsset(name));
}
