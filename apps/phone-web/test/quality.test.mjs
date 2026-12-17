import assert from 'node:assert/strict';
import test from 'node:test';
import { createAutoQuality } from '../public/quality.js';

const GOOD = { lost: 0, rttMs: 20, frozenMs: 0 };
const BAD = { lost: 0.1, rttMs: 20, frozenMs: 0 };
/** Judges the same second until the quality changes; returns how many it took. */
function until(quality, second, limit = 500) {
  for (let count = 1; count <= limit; count++) if (quality.judge(second)) return count;
  return null;
}

test('a good network stays sharp, whatever its distance', () => {
  const quality = createAutoQuality();
  assert.equal(until(quality, { lost: 0.005, rttMs: 220, frozenMs: 0 }), null);
  assert.equal(quality.sharp, true);
});

test('one bad second is not enough; three are', () => {
  const quality = createAutoQuality();
  assert.equal(quality.judge(BAD), false);
  for (let i = 0; i < 5; i++) assert.equal(quality.judge(GOOD), false);
  assert.equal(until(quality, BAD), 3);
  assert.equal(quality.sharp, false);
});

test('a growing delay counts as a struggling network', () => {
  const quality = createAutoQuality();
  quality.judge(GOOD);
  assert.equal(until(quality, { ...GOOD, rttMs: 180 }), 3);
});

test('it returns slowly, and slower after a relapse', () => {
  const quality = createAutoQuality();
  until(quality, BAD);
  assert.equal(until(quality, GOOD), 20);
  until(quality, BAD);
  assert.equal(until(quality, GOOD), 40);
});
