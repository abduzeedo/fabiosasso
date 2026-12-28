import { test } from 'node:test';
import assert from 'node:assert/strict';
import { swipeAction } from '../gestures.mjs';

test('a horizontal swipe produces exactly one directional action regardless of distance', () => {
  assert.equal(swipeAction(20, 4), 'right');
  assert.equal(swipeAction(280, 18), 'right');
  assert.equal(swipeAction(-280, -18), 'left');
});

test('downward swipes tolerate finger drift while upward and short drags are ignored', () => {
  assert.equal(swipeAction(48, 97), 'drop');
  assert.equal(swipeAction(-52, 49), 'drop');
  assert.equal(swipeAction(4, -100), null);
  assert.equal(swipeAction(8, 10), null);
});
