import { WIDTH, HEIGHT, column, row, index, fallTime } from './rules.mjs';

export const clamp = (n) => Math.min(1, Math.max(0, n));
export const ease = (f) => 1 - (1 - f) ** 3;

// The playable fall uses drag to leave time to steer. In the last half
// row, release the letter into free fall to give contact some weight.
// Distances are in rows, speeds in rows/s.
export function drift(piece, floor, level, ms) {
  let dt = ms / 1000;
  const edge = floor - 0.55;
  if (piece.y < edge) {
    const terminal = 1000 / fallTime(level);
    const drag = 0.48;
    const relative = piece.speed - terminal;
    const decay = Math.exp(-dt / drag);
    const travel = terminal * dt + relative * drag * (1 - decay);
    const gap = edge - piece.y;
    if (travel < gap) {
      piece.y += travel;
      piece.speed = terminal + relative * decay;
      return false;
    }
    // Split the frame at the edge, keeping the velocity from the glide.
    const glide = (dt * gap) / travel;
    piece.y = edge;
    piece.speed = terminal + relative * Math.exp(-glide / drag);
    dt -= glide;
  }
  const g = 43;
  const dy = piece.speed * dt + 0.5 * g * dt * dt;
  if (dy >= floor - piece.y) {
    piece.speed = Math.sqrt(piece.speed ** 2 + 2 * g * (floor - piece.y));
    piece.y = floor;
    return true;
  }
  piece.y += dy;
  piece.speed += g * dt;
  return false;
}

// Gravity takes over on a hard drop or when a word gives way. Solve for
// contact time from distance rather than assigning a fixed transition.
export function flight(from, to, at, initial = 0, hard = false) {
  const distance = Math.max(0, to - from);
  const g = hard ? 151 : 106;
  const v = initial + (hard ? 4.8 : 0);
  const speed = Math.sqrt(v * v + 2 * g * distance);
  const duration = ((speed - v) / g) * 1000;
  return { from, to, at, g, v, speed, duration, end: at + duration, hard };
}
export function fallingY(drop, now) {
  const t = Math.max(0, now - drop.at) / 1000;
  return Math.min(drop.to, drop.from + drop.v * t + 0.5 * drop.g * t * t);
}

// Ballistic hops followed by a small, damped rocking motion. A light
// touch barely lifts the letter. Longer drops carry more energy into the pile.
export function rebound(ms, speed, gloss = false) {
  // Gloss compresses against the stack before releasing into three shortening arcs.
  if (gloss) ms -= 42;
  if (ms < 0) return 0;
  let t = ms / 1000;
  let v = gloss ? Math.min(8.7, 5.3 + 0.15 * speed) : Math.min(7.2, 4.25 + 0.125 * speed);
  for (let i = 0; i < (gloss ? 3 : 2); i++) {
    const duration = (2 * v) / 98;
    if (t < duration) return (v - 49 * t) * t;
    t -= duration;
    v *= gloss ? 0.53 : 0.47;
  }
  return 0;
}

// Use only connected neighbours, with the strongest transfer into the
// supporting column. Delays let an impulse travel through a stack.
export function contacts(board, source, at, speed) {
  const { x, y, id } = source;
  const hits = [{ id, at, speed, strength: 1, side: 0, primary: true }];
  for (let dy = 0; dy <= 3 && y + dy < HEIGHT; dy++) {
    const below = board[index(x, y + dy)];
    if (dy && !below) break;
    if (dy) hits.push({ id: below.id, at: at + dy * 19, speed, strength: 0.76 ** dy, side: 0 });
    if (dy > 1) continue;
    for (const side of [-1, 1]) {
      if (x + side < 0 || x + side >= WIDTH) continue;
      const neighbour = board[index(x + side, y + dy)];
      if (neighbour)
        hits.push({ id: neighbour.id, at: at + 12 + dy * 21, speed, strength: dy ? 0.22 : 0.42, side });
    }
  }
  return hits;
}

export function collapseFlights(before, after, now) {
  const starts = new Map();
  before.forEach((p, i) => {
    if (p) starts.set(p.id, row(i));
  });
  const flights = new Map();
  const counts = Array(WIDTH).fill(0);
  for (let i = after.length - 1; i >= 0; i--) {
    const tile = after[i];
    if (!tile) continue;
    const x = column(i),
      y = row(i),
      from = starts.get(tile.id);
    if (from === y) continue;
    const drop = flight(from, y, now + counts[x]++ * 18);
    flights.set(tile.id, { ...drop, id: tile.id, x, y });
  }
  return flights;
}

// Each connected word reads in its own direction. A shared letter pops once.
export function popOrder(ready) {
  const order = new Map();
  for (const word of ready.words)
    word.cells.forEach((cell, i) => {
      order.set(cell, Math.min(order.get(cell) ?? Infinity, i));
    });
  return order;
}
