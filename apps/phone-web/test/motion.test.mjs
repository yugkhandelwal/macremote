import assert from 'node:assert/strict';
import test from 'node:test';

const { createSpeed, resist, settle } = await import('../public/motion.js');

test('a spring starts where the finger left it, at its speed, and comes to rest', () => {
  assert.equal(settle(300, 0, 0), 300);
  const speed = (settle(300, 900, 0.0001) - 300) / 0.0001;
  assert.ok(Math.abs(speed - 900) < 10);
  assert.ok(Math.abs(settle(800, 0, 0.5)) < 1);
});

test('a flick arrives sooner than a slow release', () => {
  assert.ok(Math.abs(settle(-400, 3000, 0.1)) < Math.abs(settle(-400, 0, 0.1)));
});

test('a finger that rested before lifting has no speed', () => {
  const speed = createSpeed();
  speed.add(0, 0);
  speed.add(50, 50);
  assert.equal(speed.at(50), 1000);
  assert.equal(speed.at(200), 0);
});

test('pulling past the end never goes further than its limit', () => {
  assert.ok(resist(10, 60) > 8);
  assert.ok(resist(5000, 60) <= 60);
  assert.ok(resist(-5000, 60) >= -60);
});
