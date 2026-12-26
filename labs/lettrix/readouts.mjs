import { typeset } from './interlude.mjs';
import { viewport, posters } from './posters.mjs';
import { WIDTH } from './rules.mjs';
import { clamp, ease } from './physics.mjs';

export const SCORE_FLIGHT_MS = 540;

export function scoreBounce(ms) {
  if (ms < 0) return [0, 0];
  if (ms < 65) return [0, 0.17 * (1 - ease(ms / 65))];
  if (ms < 275) {
    const t = (ms - 65) / 210;
    return [0.92 * t * (1 - t), 0];
  }
  if (ms < 335) return [0, 0.1 * Math.sin(((ms - 275) / 60) * Math.PI)];
  const t = clamp((ms - 335) / 130);
  return [0.26 * t * (1 - t), 0];
}

function flyingPoints(glyphs, style, award, t, target, view) {
  const phase = clamp((t - award.start) / SCORE_FLIGHT_MS);
  const travel = clamp((phase - 0.18) / 0.82);
  const f = travel * travel * (3 - 2 * travel);
  const arc = Math.sin(f * Math.PI);
  const shrink = 1 - 0.96 * f ** 4;
  const scale = 0.62 * (0.65 + 0.35 * ease(clamp(phase / 0.18))) * shrink;
  const { letters, width } = typeset({ ...glyphs, '+': { width: 0.49 } }, style, award.text);
  const center = award.x + (target.x - award.x) * f;
  const x = Math.max(
    view.left + (width * scale) / 2,
    Math.min(view.left + view.width - (width * scale) / 2, center),
  );
  const y = Math.max(0.45, award.y + (target.y - award.y) * f - 0.25 * (1 - f) - 1.1 * arc);
  return letters.flatMap((digit) => {
    digit.x = x + (digit.x + 0.5 - width / 2) * scale - 0.5;
    digit.y = y + digit.y * scale - 0.5;
    digit.scale *= scale;
    digit.kind = 2;
    digit.z = 0.24 + 0.35 * arc;
    digit.ry -= 0.2 * arc;
    if (digit.letter !== '+') return [digit];
    const stroke = { ...digit, letter: 'I', sx: 0.68, sy: 0.57, rz: 0 };
    return [stroke, { ...stroke, rz: Math.PI / 2, z: stroke.z + 0.012 }];
  });
}

// The board owns the only 3D canvas. Fit the camera around its margins and
// the two reserved spaces in the UI, in the board's existing cell units.
export function frameReadouts(board, score, next) {
  const unit = board.width / WIDTH;
  const slots = [score, next].map((box) => ({
    x: (box.left - board.left) / unit,
    y: (box.top - board.top) / unit,
    w: box.width / unit,
    h: box.height / unit,
  }));
  const left = Math.min(viewport.left, ...slots.map((r) => r.x - 0.35));
  const right = Math.max(viewport.left + viewport.width, ...slots.map((r) => r.x + r.w + 0.35));
  const bottom = Math.max(viewport.top + viewport.height, ...slots.map((r) => r.y + r.h + 0.12));
  const view = { left, top: viewport.top, width: right - left, height: bottom - viewport.top };
  return { view, score: slots[0], next: slots[1], stacked: score.top >= board.bottom };
}

export function scoreLine(glyphs, style, text, box, right) {
  if (!text) return [];
  const { letters, width } = typeset(glyphs, style, text);
  const scale = Math.min(box.h / 0.83, box.w / width);
  const x = box.x + (right ? box.w - width * scale : 0);
  for (const s of letters) {
    s.x = x + (s.x + 0.5) * scale - 0.5;
    s.y = box.y + box.h / 2 + s.y * scale - 0.5;
    s.scale *= scale;
  }
  return letters;
}

// Each slot has a fixed center, even for a narrow I next to a wide W.
// The second upcoming piece is smaller so the order stays clear.
export function previewLine(text, box, style, right) {
  if (!text) return [];
  const pitch = Math.min(box.h * 1.18, box.w / text.length);
  const start = right ? box.x + box.w - 1.86 * pitch : box.x;
  return [...text].map((letter, i) => {
    const scale = i === 0 ? pitch : pitch * 0.79;
    const offset = i === 0 ? 0.43 : 1.48;
    return {
      letter,
      x: start + pitch * offset - 0.5,
      y: box.y + box.h / 2 - 0.5,
      z: 0,
      rx: 0,
      ry: 0,
      rz: posters[style].pitch * (i % 2 ? 0.86 : -0.77),
      scale,
      kind: 0,
    };
  });
}

export class Readouts {
  constructor(score, next) {
    this.score = score;
    this.next = next;
    this.reset();
  }
  reset() {
    this.settled = null;
    this.award = null;
    this.value = '';
    this.upcoming = '';
    this.scoredAt = this.nextAt = -Infinity;
  }
  observe(observer) {
    // The camera follows the dimensions of the two readout slots.
    for (const el of [this.score.closest('#proof'), this.score.parentElement, this.next.parentElement])
      observer.observe(el);
  }
  measure(well) {
    this.settled = null;
    this.layout = frameReadouts(
      well.getBoundingClientRect(),
      this.score.parentElement.getBoundingClientRect(),
      this.next.parentElement.getBoundingClientRect(),
    );
    return this.layout.view;
  }
  updateScore(text, t) {
    this.settled = null;
    if (this.value) this.scoredAt = t;
    this.value = text;
    this.score.textContent = text;
  }
  preview(run, t) {
    const upcoming = run.queue[0][0] + run.queue[1][0];
    if (upcoming !== this.upcoming) {
      this.settled = null;
      this.advancing = Boolean(this.upcoming);
      this.nextAt = t;
      this.upcoming = upcoming;
      this.next.textContent = upcoming.split('').join(' ');
    }
  }
  draw(objects, glyphs, style, t, still) {
    // The board keeps moving between drops. Reuse the stationary type.
    if (this.settled?.style === style && !this.award) {
      objects.push(...this.settled.letters);
      return false;
    }
    const { score, next, stacked } = this.layout;
    const pulse = still ? 1 : clamp((t - this.scoredAt) / 519);
    const advance = still ? 1 : clamp((t - this.nextAt) / 250);
    const digits = scoreLine(glyphs, style, this.value, score, !stacked);
    const queue = previewLine(this.upcoming, next, style, stacked);
    if (this.award && !still && digits.length) {
      const target = { x: (digits[0].x + digits.at(-1).x) / 2 + 0.5, y: score.y + score.h / 2 };
      objects.push(...flyingPoints(glyphs, style, this.award, t, target, this.layout.view));
    }
    if (pulse < 1)
      digits.forEach((s, i) => {
        const [lift, squash] = scoreBounce(t - this.scoredAt - Math.min(i, 6) * 9);
        s.y += (squash * 0.28 - lift) * s.scale;
        s.rx += lift * 0.8;
        s.z += lift * 0.85;
        s.sx = 1 + squash * 0.35;
        s.sy = 1 + lift * 0.16 - squash;
      });
    if (advance < 1) {
      const f = (1 - advance) ** 3;
      // The second letter takes the first one's place as the new one rolls in.
      for (const s of queue) {
        if (this.advancing && s === queue[0]) {
          s.x += (queue[1].x - s.x) * f;
          s.scale += (queue[1].scale - s.scale) * f;
        } else {
          if (this.advancing) s.scale *= Math.max(0, 1 - 2 * f);
          s.ry -= f * 1.2;
        }
        s.y -= Math.sin(advance * Math.PI) * 0.065 * s.scale;
      }
    }
    objects.push(...digits, ...queue);
    if (this.award || pulse < 1 || advance < 1) return true;
    this.settled = { style, letters: [...digits, ...queue] };
    return false;
  }
}
