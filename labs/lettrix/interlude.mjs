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

export function pauseLetter(letter, i, age) {
  const offset = i - 2.5;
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
  const t = (age % 3000) / 1000;
  const p = clamp((t - 0.53) / 0.46);
  const ease = p * p * (3 - 2 * p);
  const bounce = clamp((t - 0.99) / 0.42);
  const hop = Math.sin(bounce * Math.PI) * (1 - bounce);
  const active = i === 2;
  const pop = lesson === 3 ? clamp((t - 1.84 - i * 0.075) / 0.36) : 0;
  if (pop >= 1) return null;
  const slide = active && lesson === 0;
  const flip = active && lesson === 1;
  const drop = active && lesson >= 2;
  const pulse = Math.sin(pop * Math.PI);
  const squash = drop ? 0.17 * Math.sin(bounce * 4 * Math.PI) * (1 - bounce) : 0;
  return {
    ...letter,
    letter: slide || (flip && p < 0.5) ? 'X' : letter.letter,
    x: (slide ? ease : i - 1) - 0.5,
    y: (active ? -0.72 : 0.72) + (drop ? 1.44 * p * p - 0.34 * hop : 0) - 0.32 * pulse - 0.5,
    scale: Math.min(1, t * 4, (3 - t) * 4) * (1 + 0.21 * pulse - pop * pop),
    sx: 1 + squash,
    sy: 1 - squash,
    rx: -pop * 1.6,
    ry: flip ? (ease - (p < 0.5 ? 0 : 1)) * Math.PI : 0,
    rz: active ? -0.16 * Math.sin(Math.PI * p) : 0,
    kind: active || (lesson === 3 && t >= 1) ? 2 : 0,
  };
}

// While the game clock is stopped, the same camera, canvas, meshes and
// materials can draw the score, pause title, or the example in How to play.
export class Interlude {
  constructor(renderer, canvas) {
    this.renderer = renderer;
    this.canvas = canvas;
    this.observer = new ResizeObserver(() => this.resize());
  }
  mount(host, style, text, demo = false) {
    const { letters, view } = typeset(this.renderer.glyphs, style, text);
    this.paused = text === 'PAUSED';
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
    this.dirty = !reduced && (this.demo || age < 600 + this.letters.length * 44);
    const sprites = this.letters.map((s, i) => {
      if (this.paused) return pauseLetter(s, i, reduced ? 1000 : age);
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
