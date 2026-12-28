import { WIDTH, HEIGHT } from './rules.mjs';
// Camera space is measured in cells, with a small bleed for the cast shadows.
export const viewport = { left: -0.4, top: -0.4, width: WIDTH + 0.8, height: HEIGHT + 0.8 };
export const splashView = { left: -0.4, top: -0.2, width: 6.8, height: 2.4 };
export const posters = {
  gloss: {
    height: 0.71,
    width: 0.765,
    depth: 0.215,
    bevel: 0.039,
    lip: 0.065,
    shift: [0.055, 0.115],
    title: 1.04,
    pitch: 0.072,
    face: '#101012',
    active: '#ff5026',
    side: '#09090b',
    mark: '#eb4827',
    paper: '#f5f0e5',
  },
  relief: {
    height: 0.76,
    width: 0.74,
    depth: 0.09,
    bevel: 0.007,
    lip: 0.011,
    shift: [-0.035, 0.048],
    title: 1.16,
    pitch: 0,
    face: '#fffdf7',
    active: '#72c9be',
    side: '#ccd0d4',
    mark: '#23757b',
    paper: '#e5e9ed',
  },
  punch: {
    height: 0.85,
    width: 0.835,
    depth: 0.19,
    bevel: 0,
    lip: 0,
    shift: [-0.204, 0.172],
    title: 1.22,
    pitch: 0,
    face: '#ffda4b',
    active: '#fff5df',
    side: '#100e0a',
    mark: '#fffae6',
    paper: '#ec4d32',
  },
};

export function glyphsFor(raw, style) {
  const spec = posters[style];
  return Object.fromEntries(
    Object.entries(raw).map(([letter, commands]) => {
      const width =
        2 * Math.max(...commands.flatMap(([, ...args]) => args.filter((_, i) => i % 2 === 0).map(Math.abs)));
      const sx = Math.min(spec.width / width, spec.height * (style === 'punch' ? 1.48 : 1));
      const contour = commands.map(([op, ...args]) => {
        const scaled = args.map((v, i) => v * (i % 2 ? spec.height : sx));
        return [op, ...scaled];
      });
      return [letter, { contour, width: width * sx + spec.bevel * 2 }];
    }),
  );
}

export function headline(glyphs, style) {
  const spec = posters[style];
  const letters = [...'DROPCASE'];
  const gap = style === 'gloss' ? 0.083 : style === 'punch' ? 0.024 : 0.057;
  const width = letters.reduce((n, letter) => n + glyphs[letter].width + gap, -gap);
  const sx = Math.min(6.02 / width, 1.65);
  const sy = spec.title / (spec.height + 2 * spec.bevel);
  let cursor = -width / 2;
  return letters.map((letter, i) => {
    const w = glyphs[letter].width;
    const x = (cursor + w * 0.5) * sx;
    cursor += w + gap;
    return {
      letter,
      x: x + 2.5,
      y: 0.45 + spec.pitch * Math.sin(i * 2.2) * 0.42,
      rz: [-0.8, 0.5, -0.2, 0.3, -0.68, 0.38, -0.42, 0.75][i] * spec.pitch,
      rx: 0,
      ry: 0,
      z: 0,
      scale: 1,
      sx,
      sy,
      kind: 0,
      heading: true,
    };
  });
}

function threeShape(T, contour) {
  const path = new T.ShapePath();
  for (const [op, ...args] of contour) {
    const a = args.map((v, i) => (i % 2 ? -v : v));
    if (op === 'M') path.moveTo(...a);
    if (op === 'L') path.lineTo(...a);
    if (op === 'Q') path.quadraticCurveTo(...a);
    if (op === 'C') path.bezierCurveTo(...a);
    if (op === 'Z') path.currentPath.closePath();
  }
  const rings = path.subPaths
    .map((p) => p.getPoints())
    .sort((a, b) => Math.abs(T.ShapeUtils.area(b)) - Math.abs(T.ShapeUtils.area(a)));
  return path.toShapes(!T.ShapeUtils.isClockWise(rings[0]));
}

// The sides of the letter are offset from its cap. This gives a consistent
// direction of depth across the poster while preserving true 3D flips.
export function makeLetter(T, contour, style) {
  const { depth, bevel, lip, shift } = posters[style];
  const geometry = new T.ExtrudeGeometry(threeShape(T, contour), {
    depth,
    bevelEnabled: !!bevel,
    bevelSize: bevel,
    bevelThickness: lip,
    bevelSegments: style === 'gloss' ? 6 : 2,
    curveSegments: style === 'gloss' ? 8 : 5,
  });
  const { position, normal } = geometry.attributes;
  const front = depth + lip;
  if (style === 'gloss') {
    // Weld normals across the rounded lip. Cap normals bow slightly outwards
    // so the large soft-box reflection moves across each letter as it tilts.
    const sums = new Map(),
      keys = [];
    for (let i = 0; i < position.count; i++) {
      const key =
        Math.round(position.getX(i) * 1e4) +
        ':' +
        Math.round(position.getY(i) * 1e4) +
        ':' +
        Math.round(position.getZ(i) * 1e4);
      keys.push(key);
      const v = sums.get(key) || new T.Vector3();
      v.x += normal.getX(i);
      v.y += normal.getY(i);
      v.z += normal.getZ(i);
      sums.set(key, v);
    }
    const dir = new T.Vector3();
    for (let i = 0; i < position.count; i++) {
      const x = position.getX(i),
        y = position.getY(i),
        z = position.getZ(i);
      const v = sums.get(keys[i]);
      const k = Math.max(0, Math.min(1, (z - depth) / lip));
      const h = Math.max(0, Math.min(1, -z / lip));
      const weight = Math.sqrt(Math.max(0.005, 1 - k * k - h * h)) / Math.max(0.001, Math.hypot(v.x, v.y));
      dir.set(v.x * weight + x * 0.13 * k, v.y * weight + y * 0.11 * k, k - h);
      dir.normalize();
      normal.setXYZ(i, dir.x, dir.y, dir.z);
    }
  } else {
    const colors = [];
    const wall = new T.Color(posters[style].side);
    for (let i = 0; i < position.count; i++) {
      if (normal.getZ(i) > 0.98) colors.push(1, 1, 1);
      else if (style === 'punch') colors.push(0.001, 0.001, 0.001);
      else {
        const k = 0.86 + 0.1 * normal.getX(i) + 0.18 * normal.getY(i);
        colors.push(wall.r * k, wall.g * k, wall.b * k);
      }
    }
    geometry.setAttribute('color', new T.Float32BufferAttribute(colors, 3));
  }
  for (let i = 0; i < position.count; i++) {
    const z = position.getZ(i);
    geometry.attributes.uv.setXY(i, 0.5 + position.getX(i), 0.5 + position.getY(i));
    const distance = (front - z) / (depth + 2 * lip) - 0.3;
    position.setXYZ(
      i,
      position.getX(i) + shift[0] * distance,
      position.getY(i) - shift[1] * distance,
      z - depth / 2,
    );
  }
  return indexLetter(T, geometry);
}

// ExtrudeGeometry supplies three complete vertices per triangle. Weld only
// exact matches so the GPU can reuse transformed vertices across triangles
// without changing the rounded normals, texture coordinates, or sharp edges.
function indexLetter(T, geometry) {
  const attributes = Object.entries(geometry.attributes);
  const count = geometry.attributes.position.count;
  const vertices = new Map();
  const indices = new Uint16Array(count);
  const packed = attributes.map(([, attribute]) => new Float32Array(attribute.array.length));
  for (let i = 0; i < count; i++) {
    let key = '';
    for (const [, attribute] of attributes) {
      for (let n = 0; n < attribute.itemSize; n++) key += attribute.array[i * attribute.itemSize + n] + ',';
    }
    let slot = vertices.get(key);
    if (slot === undefined) {
      slot = vertices.size;
      if (slot > 65535) return geometry;
      vertices.set(key, slot);
      attributes.forEach(([, attribute], n) => {
        for (let k = 0; k < attribute.itemSize; k++) {
          packed[n][slot * attribute.itemSize + k] = attribute.array[i * attribute.itemSize + k];
        }
      });
    }
    indices[i] = slot;
  }
  attributes.forEach(([name, attribute], n) => {
    geometry.setAttribute(
      name,
      new T.BufferAttribute(packed[n].slice(0, vertices.size * attribute.itemSize), attribute.itemSize),
    );
  });
  geometry.setIndex(new T.BufferAttribute(indices, 1));
  return geometry;
}

// Studio reflection sampled by view-space surface normal. The lacquer has
// two overhead strip lights, a soft fill and a thin highlight from the right.
export function lacquer(ctx, orange = false) {
  const size = ctx.canvas.width;
  const pixels = ctx.createImageData(size, size);
  for (let j = 0; j < size; j++)
    for (let i = 0; i < size; i++) {
      const x = (i / size - 0.5) / 0.495,
        y = (0.5 - j / size) / 0.495;
      const radius = Math.hypot(x, y);
      const soft = Math.exp(-((x + 0.1) ** 2 * 4 + (y - 0.22) ** 2 * 11));
      const a = x * 0.86 - y * 0.51,
        b = x * 0.51 + y * 0.86;
      const key = Math.exp(-(((a + 0.425) / 0.058) ** 4 + (b / 0.355) ** 6));
      const strip = Math.exp(-(((b - 0.452) / 0.05) ** 4 + ((a - 0.02) / 0.36) ** 6));
      const edge = Math.exp(-(((x - 0.76) / 0.052) ** 2 + ((y - 0.06) / 0.4) ** 4));
      const bounce = Math.exp(-(((y + 0.72) / 0.12) ** 2 + ((x - 0.22) / 0.35) ** 2));
      const rim = Math.exp(-(((radius - 0.955) / 0.036) ** 2)) * (0.5 + 0.4 * y);
      const shine = key * 229 + strip * 185 + edge * 190 + bounce * 22 + rim * 36;
      const p = (j * size + i) * 4;
      const base = 4 + soft * 24 + Math.max(0, y) * 4;
      pixels.data[p] = (orange ? 181 + soft * 87 + 52 * y : base) + shine;
      pixels.data[p + 1] = (orange ? 32 + soft * 51 + 18 * y : base * 1.02) + shine;
      pixels.data[p + 2] = (orange ? 10 + soft * 30 + 7 * y : base * 1.12) + shine;
      pixels.data[p + 3] = 255;
    }
  ctx.putImageData(pixels, 0, 0);
  return ctx.canvas;
}
