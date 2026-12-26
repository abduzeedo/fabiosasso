import { test } from 'node:test';
import assert from 'node:assert/strict';
import { Wobble } from '../wobble.mjs';

test('rotation and translation independently displace letters and stale samples settle', () => {
  for (const sample of [{ rotationRate: { gamma: 140 } }, { acceleration: { x: -6 } }]) {
    const spring = new Wobble();
    spring.sample(sample, 0);
    for (let t = 16; t <= 112; t += 16) spring.step(0.016, t);
    const pose = { x: 2, y: 3, rx: 0, ry: 0, rz: 0 };
    spring.apply(pose, 0);
    assert.ok(pose.x > 2 && pose.x <= 2.12 && pose.rz > 0);
    for (let t = 128; t < 1800; t += 16) spring.step(0.016, t);
    assert.equal(spring.step(0.016, 1800), false);
  }
});
