import { posters } from './posters.mjs';
import { clamp, rebound } from './physics.mjs';

// Set a line of movable type at its natural width. The optical margins allow
// for the different directions of the shadows, including the comma's tail.
export function typeset(glyphs, style, text) {
  const gap = { gloss: 0.079, relief: 0.055, punch: 0.027 }[style];
  const tilt = posters[style].pitch;
  let cursor = 0;
  const letters = [...text].map((letter, i) => {
    const small = letter === ',';
    const scale = small ? 0.41 : 1;
    const w = glyphs[letter].width * scale;
    const x = cursor + w / 2 - 0.5;
    cursor += w + gap;
    return {
      letter,
      x,
      y: small ? 0.345 : 0,
      rz: tilt * Math.sin(i * 2.4 - 0.8) * 0.68,
      rx: 0,
      ry: 0,
      z: 0,
      scale,
      kind: small ? 2 : 0,
      heading: true,
    };
  });
  const width = cursor - gap;
  const view = { left: -0.35, top: -0.27, width: width + 0.7, height: 1.61 };
  return { letters, view, width };
}

// A short free fall, then the same two bounces as a piece on the board.
function settle(letter, age, i) {
  const t = clamp(age / 215);
  const lift = 1 - t * t;
  const hop = rebound(age - 215, 10);
  const rock = Math.sin((age - 215) / 28) * Math.exp(-Math.max(0, age - 215) / 85);
  return {
    ...letter,
    y: letter.y - 0.34 * lift - hop * 0.63,
    z: 0.24 * lift + hop * 0.34,
    rz: letter.rz + (i % 2 ? 1 : -1) * (0.13 * lift + 0.042 * rock),
    rx: -0.62 * lift + 0.11 * rock,
    ry: (i % 2 ? 1 : -1) * 0.32 * lift,
    scale: letter.scale * (0.88 + 0.12 * t),
  };
}

// A short hop and echo, plus an independent tap wave spreading from the touched glyph.
export function animateTitle(pose, i, count, age, style, scene) {
  const beat = Math.max(0, age - 380) / 700;
  const cycle = Math.floor(beat);
  const lead = Math.floor(Math.abs(Math.sin(cycle * 17.13 + scene.hopSeed)) * 997) % count;
  const tilt = lead % 2 ? -1 : 1;
  const phase = age * 0.0041 - i * 0.9;
  const distance = (i - lead + count) % count;
  const t = clamp((beat - cycle - distance * 0.12) / 0.56);
  const jump = Math.sin(Math.PI * t) * (distance === 0 ? 1 : distance === 1 ? 0.55 : 0);
  const stretch = 0.12 * jump * Math.cos(4 * Math.PI * (t - 0.5));
  pose.y += 0.041 * Math.sin(phase) - 0.205 * jump;
  pose.rz += 0.02 * Math.cos(phase) + tilt * 0.13 * jump;
  pose.ry += 0.14 * jump * tilt;
  pose.sx *= 1 - stretch;
  pose.sy *= 1 + stretch;
  if (!scene.tap) return;
  const delay = Math.abs(i - Math.floor(scene.tap.x * count)) * 38;
  const f = clamp((age - scene.tap.age - delay) / 590);
  const ring = Math.sin(f * Math.PI * 6) * (1 - f) ** 2;
  if (style === 'gloss') {
    pose.sx *= 1 + ring * 0.32;
    pose.sy *= 1 - ring * 0.29;
    pose.rz += ring * 0.32;
  } else if (style === 'relief') {
    const lift = Math.sin(f * Math.PI);
    pose.y -= lift * 0.28;
    pose.ry += lift * 0.65;
    pose.z += lift * 0.32;
  } else {
    pose.x += ring * 0.17;
    pose.rz += ring * 0.23;
    pose.sy *= 1 + Math.abs(ring) * 0.26;
  }
}

export function pauseLetter(letter, i, age, count = 6) {
  const offset = i - (count - 1) / 2;
  const time = age - i * 45;
  const drop = clamp(time / 220);
  const t = clamp((time - 220) / 320);
  const hop = Math.sin(t * Math.PI) * (1 - t) * 0.32;
  const squeeze = Math.sin(4 * Math.PI * t) * (1 - t) * 0.18;
  return {
    ...letter,
    kind: i === 2 ? 2 : 0,
    rz: letter.rz + offset * 0.075,
    y: offset * offset * 0.045 - 0.14 - hop - 0.52 * (1 - drop * drop),
    rx: -(1 - drop) * 0.7,
    sx: 1 + squeeze,
    sy: 1 - squeeze,
  };
}

export function demoLetter(letter, i, age, lesson = 3) {
  const t = age / 1000;
  const p = lesson === 0 ? 0 : clamp(t / 0.24);
  const ease = p * p * (3 - 2 * p);
  const bounce = clamp((t - 0.24) / 0.36);
  const hop = Math.sin(bounce * Math.PI) * (1 - bounce);
  const active = i === 2;
  const pop = lesson === 3 ? clamp((t - 0.62 - i * 0.06) / 0.36) : 0;
  const slide = active && lesson <= 1;
  const flip = active && lesson === 2;
  const drop = active && lesson === 3;
  const pulse = Math.sin(pop * Math.PI);
  const squash = drop ? 0.17 * Math.sin(bounce * 4 * Math.PI) * (1 - bounce) : 0;
  return {
    ...letter,
    letter: slide || (flip && p < 0.5) ? 'X' : letter.letter,
    x: (slide ? ease : i - 1) - 0.5,
    y: (active ? -0.72 : 0.72) + (drop ? 1.44 * p * p - 0.34 * hop : 0) - 0.32 * pulse - 0.5,
    scale: 1 + 0.24 * pulse - 0.46 * pulse ** 4,
    sx: 1 + squash,
    sy: 1 - squash,
    rx: -pulse * 0.4,
    ry: flip ? (ease - (p < 0.5 ? 0 : 1)) * Math.PI : 0,
    rz: active ? -0.16 * Math.sin(Math.PI * p) : 0,
    kind: active || (lesson === 3 && t >= 0.24) ? 2 : 0,
  };
}

// While the game clock is stopped, the same camera, canvas, meshes and
// materials can draw the score, pause title, or the example in How to play.
export class Interlude {
  constructor(renderer, canvas) {
    this.renderer = renderer;
    this.hopSeed = Math.random() * 100;
    this.canvas = canvas;
    this.observer = new ResizeObserver(() => this.resize());
  }
  mount(host, style, text, demo = false) {
    const { letters, view } = typeset(this.renderer.glyphs, style, text);
    this.tap = null;
    this.style = style;
    this.paused = text === 'PAUSED' || text === 'SETTINGS';
    if (this.paused) {
      view.top = -0.85;
      view.height = 2.7;
    }
    if (demo) {
      Object.assign(view, { left: -2.3, top: -1.75, width: 4.6, height: 3.5 });
      this.lesson = 0;
    }
    this.view = view;
    this.letters = letters;
    this.demo = demo;
    this.start = performance.now();
    host.style.setProperty('--aspect', view.width / view.height);
    host.append(this.canvas);
    this.observer.observe(host);
    this.resize();
  }
  replay(lesson) {
    this.lesson = lesson;
    this.start = performance.now();
    this.dirty = true;
  }
  resize() {
    if (!this.view) return;
    const scale = Math.min(2.5, Math.max(1.6, devicePixelRatio));
    const { clientWidth: w, clientHeight: h } = this.canvas;
    if (!w || !h) return;
    this.renderer.resize(Math.round(w * scale), Math.round(h * scale), this.view);
    this.dirty = true;
  }
  draw(t, reduced) {
    if (!this.view || !this.dirty) return;
    const age = Math.max(0, t - this.start);
    this.dirty = !reduced && (this.paused || (this.demo ? age < 1200 : age < 600 + this.letters.length * 44));
    const sprites = this.letters.map((s, i) => {
      if (this.paused) {
        const pose = pauseLetter(s, i, reduced ? 1000 : age, this.letters.length);
        if (!reduced) animateTitle(pose, i, this.letters.length, age, this.style, this);
        return pose;
      }
      if (this.demo) return demoLetter(s, i, reduced ? 1500 : age, this.lesson);
      if (reduced) return s;
      return this.dirty ? settle(s, age - 44 * i, i) : s;
    });
    this.renderer.draw(sprites.filter(Boolean));
  }
  unmount() {
    this.observer.disconnect();
    this.view = null;
  }
}
