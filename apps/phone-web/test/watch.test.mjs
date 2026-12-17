import assert from 'node:assert/strict';
import test from 'node:test';
import { dragged, snapped, visible } from '../public/watch.js';

const near = { x: 0.03, y: 0.03 };
const round = part => Object.fromEntries(Object.entries(part).map(([key, value]) => [key, +value.toFixed(3)]));
const window = { x: 0.2, y: 0.1, w: 0.5, h: 0.6 };

test('a dragged corner goes to a window edge that is near', () => {
  assert.deepEqual(round(snapped({ x: 0.2, y: 0.1, w: 0.48, h: 0.4 }, 'se', [window], near)), { x: 0.2, y: 0.1, w: 0.5, h: 0.4 });
  assert.deepEqual(round(snapped({ x: 0.22, y: 0.3, w: 0.3, h: 0.3 }, 'nw', [window], near)), { x: 0.2, y: 0.3, w: 0.32, h: 0.3 });
});

test('moving keeps the size and goes by the nearer edge', () => {
  assert.deepEqual(round(snapped({ x: 0.31, y: 0.4, w: 0.4, h: 0.1 }, 'move', [window], near)), { x: 0.3, y: 0.4, w: 0.4, h: 0.1 });
});

test('nothing near, or no windows: it stays where the finger put it', () => {
  const part = { x: 0.4, y: 0.4, w: 0.1, h: 0.1 };
  assert.deepEqual(round(snapped(part, 'se', [window], near)), part);
  assert.deepEqual(round(snapped(part, 'move', [], near)), part);
});

test('an edge never snaps to less than the smallest part', () => {
  const part = { x: 0.68, y: 0.4, w: 0.05, h: 0.1 };
  assert.deepEqual(round(snapped(part, 'se', [window], near, { w: 0.05, h: 0.05 })), part);
});

test('a window that hangs over the edge counts as what is seen of it', () => {
  assert.deepEqual(round(visible([-0.1, 0.5, 0.5, 0.8])), { x: 0, y: 0.5, w: 0.4, h: 0.5 });
});

test('a part never leaves the picture', () => {
  assert.deepEqual(round(dragged({ x: 0.5, y: 0.5, w: 0.4, h: 0.4 }, 'move', 1, -1)), { x: 0.6, y: 0, w: 0.4, h: 0.4 });
});
