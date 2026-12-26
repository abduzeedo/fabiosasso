// Integrate into a temporary render pose, never into the board or hit testing.
export class Wobble {
  constructor() {
    this.reset();
  }
  reset() {
    this.x = this.y = this.vx = this.vy = this.tx = this.ty = 0;
    this.sampleAt = -Infinity;
  }
  sample({ acceleration: a, rotationRate: g }, time) {
    const radians = Math.PI / 180;
    this.tx = limit(-(a?.x || 0) * 0.143 + ((g?.gamma || 0) * 0.17 - (g?.alpha || 0) * 0.18) * radians);
    this.ty = limit((a?.y || 0) * 0.143 + (g?.beta || 0) * 0.17 * radians - (a?.z || 0) * 0.043);
    this.sampleAt = time;
  }
  step(dt, time) {
    if (time - this.sampleAt > 120) this.tx = this.ty = 0;
    const h = Math.min(dt, 0.05) / 4;
    for (let i = 0; i < 4; i++) {
      this.vx += ((this.tx - this.x) * 625 - this.vx * 15) * h;
      this.vy += ((this.ty - this.y) * 625 - this.vy * 15) * h;
      this.x += this.vx * h;
      this.y += this.vy * h;
    }
    return Math.abs(this.x) + Math.abs(this.y) > 0.005 || Math.abs(this.vx) + Math.abs(this.vy) > 0.1;
  }
  apply(p, i) {
    const gain = 0.78 + ((i * 7) % 5) * 0.055;
    const x = limit(this.x) * gain,
      y = limit(this.y) * gain;
    p.x += x * 0.12;
    p.y += y * 0.09 - Math.abs(x) * 0.06;
    p.rz += x * 0.22 + y * (i % 2 ? -0.13 : 0.13);
    p.ry += x * 0.31;
    p.rx -= y * 0.27;
  }
}
function limit(v) {
  return Math.max(-1, Math.min(1, v));
}
