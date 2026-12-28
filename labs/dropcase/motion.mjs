import { Wobble } from './wobble.mjs';
import { Interlude, animateTitle } from './interlude.mjs';
import { posters, splashView } from './posters.mjs';
import { column, row, WIDTH, HEIGHT, index } from './rules.mjs';
import { clamp, ease, flight, fallingY, rebound, contacts, collapseFlights, popOrder } from './physics.mjs';

const pi = Math.PI;
const reduced = matchMedia('(prefers-reduced-motion: reduce)');
const handed = (id) => (Math.sin(id * 73.39) < 0 ? -1 : 1);

export class Motion {
  constructor(renderer, well, sound, readouts) {
    this.wobble = new Wobble();
    this.hopSeed = Math.random() * 100;
    this.readouts = readouts;
    this.renderer = renderer;
    this.well = well;
    this.interlude = new Interlude(renderer, well.querySelector('#board'));
    this.sound = sound;
    this.dust = well.querySelector('#dust');
    this.ctx = this.dust.getContext('2d');
    this.guide = well.querySelector('#guide');
    this.states = new Map();
    this.well.dataset.renderer = renderer.mode;
    this.resize = () => {
      if (this.interlude.view) return;
      const { clientWidth: w, clientHeight: h } = well;
      if (!w || !h) return;
      const view = this.splash ? splashView : readouts.measure(well);
      if (!this.splash) {
        well.style.setProperty('--camera-x', (view.left * 100) / WIDTH + '%');
        well.style.setProperty('--camera-y', (view.top * 100) / HEIGHT + '%');
        well.style.setProperty('--camera-width', (view.width * 100) / WIDTH + '%');
        well.style.setProperty('--camera-height', (view.height * 100) / HEIGHT + '%');
      }
      const dpr = Math.min(1.85, window.devicePixelRatio || 1);
      const dw = Math.round(w * dpr);
      const dh = Math.round(h * dpr);
      if (this.dust.width !== dw) this.dust.width = dw;
      if (this.dust.height !== dh) this.dust.height = dh;
      const unit = Math.min((w * dpr) / WIDTH, Math.sqrt(1_650_000 / (view.width * view.height)));
      renderer.resize(Math.round(unit * view.width), Math.round(unit * view.height), view);
      this.dirty = true;
    };
    const observer = new ResizeObserver(this.resize);
    observer.observe(well);
    readouts.observe(observer);
    window.addEventListener('resize', this.resize);
  }

  showType(host, text, demo) {
    this.interlude.mount(host, this.style, text, demo);
  }

  restoreBoard() {
    if (!this.interlude.view) return;
    this.interlude.unmount();
    this.dust.before(this.interlude.canvas);
    this.resize();
  }

  setPoster(style, t, animate) {
    this.style = style;
    this.tap = null;
    this.title = this.renderer.setPoster(style);
    // Capture once per style so a distant header never expands the game camera.
    const logo = document.querySelector('.brand');
    this.renderer.resize(logo.width, logo.height, splashView);
    this.renderer.draw(this.title);
    const context = logo.getContext('2d');
    context.clearRect(0, 0, logo.width, logo.height);
    context.drawImage(this.well.querySelector('#board'), 0, 0);
    if (animate) this.resize();
    this.change = animate ? t : -Infinity;
    this.dirty = true;
  }

  reset(t, splash) {
    this.splash = splash;
    this.tap = null;
    this.readouts.reset();
    this.resize();
    this.states.clear();
    this.flipDirection = 1;
    this.start = this.lastTime = t;
    this.flights = new Map();
    this.impulses = [];
    this.pop = null;
    this.guideColumn = this.guideRow = null;
    this.dirty = true;
  }

  // A hard drop commits its grid cell immediately, but the next piece and
  // the sound of contact wait for the visible letter to reach that cell.
  drop(piece, target, board, t) {
    const pose = this.states.get(piece.id)?.pose;
    const drop = flight(pose?.y ?? piece.y, target.y, t, piece.speed, true);
    drop.pose = pose;
    if (reduced.matches) drop.end = t;
    this.flights.set(piece.id, drop);
    this.impact(board, target, drop.end, drop.speed);
    return drop.end;
  }

  impact(board, piece, t, speed, secondary = false) {
    this.impulses.push(...contacts(board, piece, t, speed).map((hit) => ({ ...hit, secondary })));
    this.dirty = true;
  }

  clear(ready, t) {
    const order = popOrder(ready);
    const last = Math.max(...order.values());
    const gap = reduced.matches ? 0 : 45;
    const span = reduced.matches ? 110 : 400;
    this.pop = { order, t, gap, span, cues: new Set() };
    this.dirty = true;
    return span + last * gap;
  }

  release(before, after, t) {
    this.pop = null;
    this.dirty = true;
    if (reduced.matches) return 95;
    this.flights = collapseFlights(before, after, t);
    let end = t;
    for (const drop of this.flights.values()) {
      this.impact(after, drop, drop.end, drop.speed, true);
      end = Math.max(end, drop.end);
    }
    return end - t + (this.flights.size ? 180 : 150);
  }

  tapTitle(x, t) {
    const scene = this.interlude.paused && this.interlude.view ? this.interlude : this;
    const age = scene === this ? t - Math.max(this.start, this.change) : performance.now() - scene.start;
    scene.tap = { x: clamp(x), age };
    scene.dirty = true;
  }

  drawSplash(t) {
    const age = t - Math.max(this.start, this.change);
    if (!reduced.matches) this.dirty = true;
    const wordmark = this.title.map((s, i) => {
      const f = reduced.matches ? 1 : clamp((age - 28 * i) / 420);
      const lift = Math.sin(f * pi) * (1 - f);
      const pose = {
        ...s,
        y: s.y - 0.34 * (1 - ease(f)) + 0.052 * Math.sin(f * 2 * pi) * (1 - f),
        rx: lift * 0.55,
        ry: -lift * 0.28,
        scale: 0.78 + 0.22 * ease(f),
        z: lift * 0.23,
      };
      if (!reduced.matches) animateTitle(pose, i, this.title.length, age, this.style, this);
      return pose;
    });
    wordmark.forEach((s, i) => this.wobble.apply(s, i));
    this.renderer.draw(wordmark);
  }

  collisions(t) {
    const gloss = this.style === 'gloss';
    const bumps = new Map();
    this.impulses = this.impulses.filter((hit) => t - hit.at < (gloss ? 510 : 395));
    for (const hit of this.impulses) {
      const age = t - hit.at;
      this.dirty = true;
      if (age < 0) continue;
      if (hit.primary && !hit.played) {
        hit.played = true;
        if (!hit.secondary || t - (this.lastClack ?? -Infinity) > 40) {
          this.sound.play('land', 1, hit.secondary ? 0.57 : 1);
          this.lastClack = t;
        }
      }
      if (reduced.matches) continue;
      const bump = bumps.get(hit.id) || { x: 0, y: 0, z: 0, roll: 0, pitch: 0, sx: 1, sy: 1 };
      const tail = gloss ? clamp((490 - age) / 130) : 1;
      const power = tail * hit.strength * Math.min(1, 0.42 + hit.speed * 0.038);
      const ring = (gloss ? 1.32 : 1) * power * Math.exp(-age / (gloss ? 130 : 102)) * Math.sin(age / 27);
      if (hit.primary) {
        const hop = rebound(age, hit.speed, gloss);
        const jelly = gloss
          ? power * 0.46 * Math.exp(-age / 168) * Math.sin((age * pi) / 85)
          : power * 0.34 * Math.exp(-age / 135) * Math.sin((age * pi) / 71);
        bump.sx *= 1 + jelly * 0.75;
        bump.sy *= 1 - jelly;
        bump.y += jelly * (gloss ? 0.37 : 0.23) - hop;
        bump.z += hop * 0.48;
        bump.roll += handed(hit.id) * ring * 0.17;
        bump.pitch += ring * 0.18;
      } else {
        bump.sx *= 1 + ring * 0.1;
        bump.sy *= 1 - ring * 0.13;
        bump.x += hit.side * ring * 0.092;
        bump.y += ring * 0.071;
        bump.roll += (hit.side || handed(hit.id)) * ring * 0.11;
        bump.pitch -= ring * 0.106;
      }
      bumps.set(hit.id, bump);
    }
    return bumps;
  }

  popLetter(sprite, cell, elapsed, ctx) {
    const { order, gap, span, cues } = this.pop;
    const rank = order.get(cell);
    const f = clamp((elapsed - rank * gap) / span);
    const cue = reduced.matches ? 0 : rank;
    if (elapsed >= (reduced.matches ? 0 : rank * gap + 135) && !cues.has(cue)) {
      cues.add(cue);
      this.sound.play('pop', 1, 0.9);
    }
    if (f >= 1) return false;
    sprite.kind = 2;
    if (reduced.matches || f <= 0) return true;
    const ripple = Math.sin(f * 2 * pi) * (1 - f);
    sprite.sx = 1 + 0.17 * ripple;
    sprite.sy = 1 - 0.12 * ripple;
    const turn = handed(cell + 1),
      lift = clamp((f - 0.16) / 0.84);
    const jump = 4 * lift * (1 - lift);
    const depth = clamp((f - 0.52) / 0.48);
    const rise = Math.min(0.72, sprite.y + 0.21);
    sprite.y -= rise * jump;
    sprite.x += turn * (0.08 * lift + 0.16 * lift * lift);
    sprite.z += lift * 1.45;
    sprite.rx -= lift * 1.78;
    sprite.ry += turn * lift * 0.48;
    sprite.rz += turn * lift * lift * 0.75;
    sprite.scale *= (1 + 0.17 * Math.sin(pi * clamp(f / 0.64))) * (1 - depth * depth);
    // A few short radial glints punctuate the point the letter detaches.
    if (lift > 0 && lift < 0.74) {
      const k = lift / 0.74;
      ctx.save();
      ctx.translate(column(cell) + 0.5, row(cell) + 0.5);
      ctx.globalAlpha = 0.78 * (1 - k);
      ctx.strokeStyle = posters[this.style].mark;
      ctx.lineWidth = 0.047 * (1 - k);
      ctx.lineCap = 'round';
      for (let i = 0; i < 6; i++) {
        const angle = (i * pi) / 3 + rank * 0.39;
        const r = 0.31 + k * 0.36;
        ctx.beginPath();
        ctx.moveTo(Math.cos(angle) * r, Math.sin(angle) * r);
        ctx.lineTo(Math.cos(angle) * (r + 0.115), Math.sin(angle) * (r + 0.115));
        ctx.stroke();
      }
      ctx.restore();
    }
    return true;
  }

  draw(run, mode, t) {
    const dt = Math.min(0.09, Math.max(0, (t - this.lastTime) / 1000));
    this.lastTime = t;
    const moving = this.wobble.step(dt, t);
    if (!moving && !this.dirty && !this.impulses.length) return;
    this.dirty = moving;
    if (this.splash) return this.drawSplash(t);
    const still = reduced.matches;
    const c = this.ctx;
    const hasMarks = run.ready.cells.size > 0;
    if (hasMarks || this.hadMarks) {
      c.setTransform(this.dust.width / WIDTH, 0, 0, this.dust.height / HEIGHT, 0, 0);
      c.clearRect(0, 0, WIDTH, HEIGHT);
    }
    this.hadMarks = hasMarks;
    const bumps = this.collisions(t);
    const objects = [],
      present = new Set(),
      stack = Array(WIDTH).fill(HEIGHT);
    if (this.pop || mode === 'extend') this.dirty = true;

    const stepTile = (tile, x, y, active) => {
      const id = tile.id,
        cell = active ? -1 : index(x, y);
      const live = active ? 0 : run.ready.cells.get(cell) || 0;
      present.add(id);
      let s = this.states.get(id);
      if (!s) {
        s = {
          x,
          velocity: 0,
          enter: t,
          letter: tile.letter,
          flip: -Infinity,
        };
        this.states.set(id, s);
      }
      if (tile.letter !== s.letter) {
        s.prev = s.letter;
        s.letter = tile.letter;
        s.flip = t;
        s.direction = this.flipDirection;
      }
      const drop = this.flights.get(id);
      const airborne = drop && t < drop.end;
      const v = {
        x,
        y,
        z: 0,
        rx: 0,
        ry: 0,
        rz: 0,
        scale: 1,
        letter: tile.letter,
        kind: active || (drop?.hard && airborne) ? 2 : 0,
      };
      const handedness = handed(id);
      if (!still) {
        // A critically damped lateral spring retains momentum across repeated
        // key presses. Vertical travel is independent of the steering input.
        const rate = airborne ? 55 : 37;
        const error = s.x - x;
        const b = s.velocity + rate * error;
        const decay = Math.exp(-rate * dt);
        s.x = x + (error + b * dt) * decay;
        s.velocity = (s.velocity - b * rate * dt) * decay;
        if (Math.abs(s.x - x) > 0.001) this.dirty = true;
        v.x = s.x;
        v.rz += Math.max(-0.21, Math.min(0.21, s.velocity * 0.018));
        v.ry += Math.max(-0.16, Math.min(0.16, s.velocity * 0.011));
        if (airborne) {
          const f = clamp((t - drop.at) / drop.duration);
          const arc = Math.sin(pi * f);
          v.sx = 1 - 0.095 * arc;
          v.sy = 1 + 0.22 * arc;
          v.y = fallingY(drop, t);
          v.rz += handedness * arc * Math.min(0.32, 0.085 + (drop.to - drop.from) * 0.035);
          v.rx += arc * 0.22;
          v.ry -= handedness * arc * 0.115;
          v.z += arc * 0.12;
          // A quick drop continues the tilt and lift of the moving letter.
          if (drop.pose) {
            v.rz += (1 - f) * drop.pose.rz;
            v.rx += (1 - f) * drop.pose.rx;
            v.ry += (1 - f) * drop.pose.ry;
            v.z += (1 - f) * drop.pose.z;
          }
          this.dirty = true;
        } else if (active) {
          const age = (t - s.enter) / 1000;
          const distance = run.floor - y;
          const float = clamp(distance / 0.9);
          const swing = Math.sin(age * 2.56 + id * 0.57);
          const enter = clamp(age / 0.26);
          const pose = (s.pose = {
            y: y - 0.68 * (1 - ease(enter)),
            rz: float * (0.12 * swing + 0.035 * Math.sin(age * 5.5)),
            rx: float * 0.105 * Math.cos(age * 2.8) + 0.34 * (1 - enter),
            ry: float * 0.105 * swing,
            z: 0.38 * float,
          });
          v.y = pose.y;
          v.rz += pose.rz;
          v.rx += pose.rx;
          v.ry += pose.ry;
          v.z += pose.z;
          if (float || enter < 1) this.dirty = true;
        }
        if ((active || airborne) && t - s.flip < 184) {
          const f = clamp((t - s.flip) / 184);
          const angle = (pi * (1 - Math.cos(pi * f))) / 2;
          v.ry += s.direction * (angle < pi / 2 ? angle : angle - pi);
          if (angle < pi / 2) v.letter = s.prev;
          v.z += 0.33 * Math.sin(angle);
          this.dirty = true;
        }
        const bump = bumps.get(id);
        if (bump && !airborne) {
          v.x += bump.x;
          v.y += bump.y;
          v.z += bump.z;
          v.rz += bump.roll;
          v.rx += bump.pitch;
          v.sx = (v.sx ?? 1) * bump.sx;
          v.sy = (v.sy ?? 1) * bump.sy;
        }
        if (t - this.change < 545) {
          const phase = clamp((t - this.change - x * 24 - y * 9) / 300);
          const lift = Math.sin(phase * pi) * (1 - phase);
          v.y -= lift * 0.13;
          v.rx += lift * 0.34;
          v.z += lift * 0.22;
          this.dirty = true;
        }
      } else if (active) v.y = Math.floor(y);
      if (drop && !airborne) this.flights.delete(id);
      if (this.style === 'gloss') {
        v.rz += Math.sin(id * 13.7) * 0.065;
        v.rx += Math.sin(id * 7.52) * 0.063;
        v.ry += Math.cos(id * 18.31) * 0.052;
      }
      // Resolve the stack bottom to top so a rebounding letter carries its
      // neighbours above it, even as several rows collapse together.
      if (!active) {
        v.y = Math.min(v.y, stack[x] - 0.944);
        stack[x] = v.y;
      }
      if (live && this.pop) {
        if (!this.popLetter(v, cell, t - this.pop.t, c)) return;
      } else if (live && mode !== 'land' && !airborne && v.scale > 0.94) {
        c.save();
        c.translate(v.x + 0.5, v.y + 0.5);
        c.lineCap = 'round';
        c.lineWidth = 0.043;
        c.strokeStyle = posters[this.style].mark;
        c.beginPath();
        if (live & 1) {
          c.moveTo(-0.4, 0.455);
          c.lineTo(0.4, 0.455);
        }
        if (live & 2) {
          c.moveTo(-0.455, -0.4);
          c.lineTo(-0.455, 0.4);
        }
        c.stroke();
        if (mode === 'extend') {
          c.lineWidth = 0.055;
          c.strokeStyle = this.style === 'relief' ? '#fffdf3' : '#14100b';
          c.setLineDash([0.8 * this.remaining, 1]);
          c.stroke();
        }
        c.restore();
      }
      objects.push(v);
    };
    for (let i = run.board.length - 1; i >= 0; i--) {
      const tile = run.board[i];
      if (tile) stepTile(tile, column(i), row(i), false);
    }
    if (run.active) stepTile(run.active, run.active.x, run.active.y, true);
    for (const id of this.states.keys()) if (!present.has(id)) this.states.delete(id);
    const floor = run.active ? run.floor : null;
    const hideGuide = !run.active || floor - run.active.y < 0.68 || !['play', 'extend'].includes(mode);
    if (this.guide.hidden !== hideGuide) this.guide.hidden = hideGuide;
    if (!hideGuide && (this.guideColumn !== run.active.x || this.guideRow !== floor)) {
      this.guideColumn = run.active.x;
      this.guideRow = floor;
      this.guide.style.setProperty('--x', this.guideColumn);
      this.guide.style.setProperty('--y', this.guideRow);
    }
    objects.forEach((s, i) => this.wobble.apply(s, i));
    if (this.readouts.draw(objects, this.renderer.glyphs, this.style, t, still)) this.dirty = true;
    this.renderer.draw(objects);
  }
}
