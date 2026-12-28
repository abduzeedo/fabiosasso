import { posters, glyphsFor, makeLetter, headline, lacquer } from './posters.mjs';

function canvas2d(size) {
  const canvas = document.createElement('canvas');
  canvas.width = canvas.height = size;
  return canvas.getContext('2d');
}

// Native and web glyphs use the same 8 × 5 atlas, in export order.
// Write one quad per letter into a single transparent mesh.
function shadowBatch(T, map) {
  const capacity = 128;
  const geometry = new T.BufferGeometry();
  const positions = new T.BufferAttribute(new Float32Array(capacity * 12), 3);
  const uv = new T.BufferAttribute(new Float32Array(capacity * 8), 2);
  geometry.setAttribute('position', positions.setUsage(T.DynamicDrawUsage));
  geometry.setAttribute('uv', uv.setUsage(T.DynamicDrawUsage));
  const indices = [];
  for (let i = 0; i < capacity; i++) {
    const j = i * 4;
    indices.push(j, j + 1, j + 2, j + 2, j + 1, j + 3);
  }
  geometry.setIndex(indices);
  const mesh = new T.Mesh(geometry, new T.MeshBasicMaterial({ map, transparent: true, depthWrite: false }));
  mesh.frustumCulled = false;
  return {
    mesh,
    write(i, slot, face, height, glossy) {
      const x = face.position.x + height * (glossy ? 0.16 : -0.18);
      const y = face.position.y - height * 0.23;
      const w = face.scale.x * Math.max(0.2, Math.cos(face.rotation.y + (glossy ? 0.035 : 0)));
      const h = face.scale.y * Math.max(0.28, Math.cos(face.rotation.x - (glossy ? 0.028 : 0)));
      const c = Math.cos(face.rotation.z),
        s = Math.sin(face.rotation.z);
      for (let j = 0; j < 4; j++) {
        const u = j % 2,
          v = j >> 1;
        const dx = (2 * u - 1) * w,
          dy = (2 * v - 1) * h;
        positions.setXYZ(4 * i + j, x + c * dx - s * dy, y + s * dx + c * dy, height - 0.33);
        uv.setXY(4 * i + j, ((slot % 8) + u) / 8, 1 - (Math.floor(slot / 8) + 1 - v) / 5);
      }
    },
    finish(count) {
      geometry.setDrawRange(0, count * 6);
      positions.needsUpdate = uv.needsUpdate = true;
    },
  };
}

function createPoster(raw, style) {
  const glyphs = glyphsFor(raw[style], style);
  for (const g of Object.values(glyphs)) {
    const path = new Path2D();
    for (const [op, ...args] of g.contour) {
      if (op === 'M') path.moveTo(...args);
      if (op === 'L') path.lineTo(...args);
      if (op === 'Q') path.quadraticCurveTo(...args);
      if (op === 'C') path.bezierCurveTo(...args);
      if (op === 'Z') path.closePath();
    }
    g.path = path;
  }
  return { style, glyphs, title: headline(glyphs, style) };
}

// Canvas-only fallback for browsers without a GPU backend. Cache one mask per glyph.
function silhouette(glyph, style) {
  const c = canvas2d(256);
  const unit = 128;
  c.translate(unit, unit);
  c.scale(unit, unit);
  const draw = (x, y, blur, opacity) => {
    c.save();
    c.translate(x, y);
    c.fillStyle = style === 'gloss' ? '#2b1909' : '#39516b';
    c.filter = 'blur(' + blur + 'px)';
    c.globalAlpha = opacity;
    c.fill(glyph.path);
    c.restore();
  };
  if (style === 'gloss') {
    draw(0.045, 0.127, 5, 0.49);
    draw(0.105, 0.175, 12, 0.33);
    draw(0.17, 0.23, 8, 0.17);
  } else {
    for (let i = 0; i < 7; i++) draw(-0.035 - i * 0.022, 0.043 + i * 0.025, 1.6 + i * 0.4, 0.062);
    draw(-0.174, 0.205, 2, 0.13);
    draw(-0.035, 0.046, 4, 0.28);
  }
  return c.canvas;
}

function flatRenderer(canvas, raw) {
  const c = canvas.getContext('2d');
  let poster, viewport;
  return {
    mode: '2D',
    get glyphs() {
      return poster.glyphs;
    },
    resize(w, h, view) {
      viewport = view;
      canvas.width = w;
      canvas.height = h;
    },
    setPoster(style) {
      poster = createPoster(raw, style);
      return poster.title;
    },
    draw(sprites) {
      const { style, glyphs } = poster;
      const spec = posters[style];
      const ux = canvas.width / viewport.width,
        uy = canvas.height / viewport.height;
      c.setTransform(ux, 0, 0, uy, -viewport.left * ux, -viewport.top * uy);
      c.clearRect(viewport.left, viewport.top, viewport.width, viewport.height);
      for (const s of sprites) {
        const glyph = glyphs[s.letter];
        c.save();
        c.translate(s.x + 0.5, s.y + 0.5);
        c.rotate(s.rz);
        c.scale(
          s.scale * (s.sx || 1) * Math.max(0.04, Math.cos(s.ry)),
          s.scale * (s.sy || 1) * Math.cos(s.rx),
        );
        if (style !== 'punch') {
          glyph.shadow ??= silhouette(glyph, style);
          c.drawImage(glyph.shadow, -1, -1, 2, 2);
        }
        c.fillStyle = spec.side;
        for (let i = 12; i > 0; i--) {
          c.save();
          c.translate((spec.shift[0] * i) / 12, (spec.shift[1] * i) / 12);
          c.fill(glyph.path);
          c.restore();
        }
        c.fillStyle = s.kind === 2 ? spec.active : spec.face;
        if (style === 'gloss') {
          const shine = c.createLinearGradient(-0.2, -0.5, 0.08, 0.38);
          shine.addColorStop(0, '#77787a');
          shine.addColorStop(0.14, c.fillStyle);
          shine.addColorStop(0.73, s.kind === 2 ? '#ff6b42' : '#2a292e');
          shine.addColorStop(1, c.fillStyle);
          c.strokeStyle = c.fillStyle;
          c.lineWidth = 0.064;
          c.stroke(glyph.path);
          c.fillStyle = shine;
        }
        c.fill(glyph.path);
        c.restore();
      }
    },
  };
}

async function gpuRenderer(canvas, raw) {
  const T = await import('./vendor/three.webgpu.min.js');
  const renderer = new T.WebGPURenderer({ canvas, antialias: window.devicePixelRatio < 1.5, alpha: true });
  await renderer.init();
  renderer.setClearColor(0, 0);
  const scene = new T.Scene();
  const camera = new T.OrthographicCamera(-3, 3, 4, -4, 0.1, 130);
  camera.position.z = 85;
  const loader = new T.TextureLoader();
  const [normals, glossMask, reliefMask] = await Promise.all(
    ['normals', 'shadows', 'relief-shadows'].map((name) => loader.loadAsync('./assets/' + name + '.png')),
  );
  // Tint the alpha masks once, preserving the cool cast of the white paper.
  function shadows(mask, color) {
    const ctx = canvas2d(mask.image.width);
    ctx.canvas.height = mask.image.height;
    ctx.drawImage(mask.image, 0, 0);
    ctx.globalCompositeOperation = 'source-in';
    ctx.fillStyle = color;
    ctx.fillRect(0, 0, ctx.canvas.width, ctx.canvas.height);
    const map = new T.CanvasTexture(ctx.canvas);
    map.colorSpace = T.SRGBColorSpace;
    const batch = shadowBatch(T, map);
    batch.mesh.visible = false;
    scene.add(batch.mesh);
    return batch;
  }
  const batches = { gloss: shadows(glossMask, '#2b1909'), relief: shadows(reliefMask, '#39516b') };
  const styles = new Map(),
    pool = [];
  let current;
  let warmup;
  let pixelWidth = 0;
  let pixelHeight = 0;
  function createStyle(style) {
    const poster = createPoster(raw, style);
    const spec = posters[style];
    const materials = [false, true].map((active) => {
      if (style === 'gloss') {
        const matcap = new T.CanvasTexture(lacquer(canvas2d(384), active));
        matcap.colorSpace = T.SRGBColorSpace;
        return new T.MeshMatcapMaterial({ matcap, normalMap: normals });
      }
      return new T.MeshBasicMaterial({ color: active ? spec.active : spec.face, vertexColors: true });
    });
    const slots = Object.keys(poster.glyphs);
    const letters = new Map();
    function get(letter) {
      if (!letters.has(letter)) {
        const glyph = poster.glyphs[letter];
        const geometry = makeLetter(T, glyph.contour, style);
        const slot = slots.indexOf(letter);
        if (style === 'gloss') {
          const uv = geometry.attributes.uv;
          for (let i = 0; i < uv.count; i++) {
            uv.setXY(i, ((slot % 8) + uv.getX(i)) / 8, 1 - (Math.floor(slot / 8) + 1 - uv.getY(i)) / 5);
          }
        }
        letters.set(letter, { geometry, slot, inks: materials });
      }
      return letters.get(letter);
    }
    const warmLetters = [...'ETAOINSHRDLU0123456789,CMFPGWYBVKXJQZ'];
    return { ...poster, materials, get, warmLetters };
  }
  return {
    get glyphs() {
      return current.glyphs;
    },
    mode: renderer.backend.isWebGPUBackend ? 'WebGPU' : 'WebGL 2',
    resize(w, h, view) {
      camera.left = view.left - 3;
      camera.right = camera.left + view.width;
      camera.top = 4 - view.top;
      camera.bottom = camera.top - view.height;
      camera.updateProjectionMatrix();
      if (w !== pixelWidth || h !== pixelHeight) {
        pixelWidth = w;
        pixelHeight = h;
        renderer.setSize(w, h, false);
      }
    },
    setPoster(style) {
      if (!styles.has(style)) styles.set(style, createStyle(style));
      current = styles.get(style);
      for (const [name, batch] of Object.entries(batches)) batch.mesh.visible = name === style;
      if (warmup !== undefined) window.cancelIdleCallback?.(warmup);
      const prepare = (budget) => {
        warmup = undefined;
        if (!current.warmLetters.length) return;
        if (budget.timeRemaining() > 9) current.get(current.warmLetters.shift());
        warmup = window.requestIdleCallback(prepare);
      };
      warmup = window.requestIdleCallback?.(prepare);
      return current.title;
    },
    draw(objects) {
      const { style } = current;
      const batch = batches[style];
      for (let i = objects.length; i < pool.length; i++) pool[i].visible = false;
      for (let i = 0; i < objects.length; i++) {
        const s = objects[i];
        const letter = current.get(s.letter);
        if (!pool[i]) {
          const face = new T.Mesh(letter.geometry, letter.inks[0]);
          scene.add(face);
          pool.push(face);
        }
        const face = pool[i];
        face.visible = true;
        face.geometry = letter.geometry;
        face.material = letter.inks[s.kind === 2 ? 1 : 0];
        const height = s.z + (s.heading ? 0.04 : 0);
        const glossy = style === 'gloss';
        face.position.set(s.x - 2.5, 3.5 - s.y, height);
        face.rotation.set(s.rx + (glossy ? 0.028 : 0), s.ry + (glossy ? -0.035 : 0), -s.rz);
        face.scale.set(s.scale * (s.sx || 1), s.scale * (s.sy || 1), s.scale);
        batch?.write(i, letter.slot, face, height, glossy);
      }
      batch?.finish(objects.length);
      renderer.render(scene, camera);
    },
  };
}

export async function createRenderer(canvas) {
  const raw = await (await fetch('./assets/posters.json?v=7')).json();
  try {
    return await gpuRenderer(canvas, raw);
  } catch (error) {
    console.warn('Using canvas letterforms.', error);
    const replacement = canvas.cloneNode();
    canvas.replaceWith(replacement);
    return flatRenderer(replacement, raw);
  }
}
