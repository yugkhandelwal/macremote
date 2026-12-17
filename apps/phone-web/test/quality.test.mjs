import assert from 'node:assert/strict';
import test from 'node:test';
import { createAutoQuality, createDetail, isLocalRoute, pictureDetail } from '../public/quality.js';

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

const settle = ms => new Promise(resolve => setTimeout(resolve, ms));
test('every pixel comes only once the picture is zoomed in and has settled', async () => {
  let pixels = 1e6;
  let changes = 0;
  const detail = createDetail({ needed: () => pixels, onChange: () => changes++ });
  detail.look();
  pixels = 5e6;
  detail.look();
  pixels = 2e6;
  detail.look(); // a pinch that came straight back
  await settle(300);
  assert.equal(changes, 0);
  pixels = 5e6;
  detail.look();
  detail.look();
  await settle(300);
  assert.deepEqual([detail.full, changes], [true, 1]);
  pixels = 3.5e6; // between the two limits it stays as it is
  detail.look();
  await settle(1600);
  assert.equal(detail.full, true);
  pixels = 1e6;
  detail.look();
  await settle(1600);
  assert.deepEqual([detail.full, changes], [false, 2]);
});

test('a home network is recognised even when the phone hides its address', () => {
  const at = (candidateType, address) => ({ candidateType, address });
  assert.equal(isLocalRoute(at('host', '192.168.1.20'), at('prflx', '')), true);
  assert.equal(isLocalRoute(at('host', 'fd12::5'), at('prflx', '')), true);
  assert.equal(isLocalRoute(at('host', '172.32.0.1'), at('prflx', '')), false);
  assert.equal(isLocalRoute(at('host', '2401:db8::1'), at('prflx', '')), false);
  assert.equal(isLocalRoute(at('srflx', '203.0.113.5'), at('prflx', '')), false);
  assert.equal(isLocalRoute(at('relay', '10.0.0.1'), at('host', '')), false);
  assert.equal(isLocalRoute(undefined, undefined), false);
});

test('Full always asks for every pixel; the others only when zoomed in', () => {
  for (const autoSharp of [true, false]) for (const zoomedIn of [true, false]) {
    const now = { autoSharp, zoomedIn };
    assert.equal(pictureDetail('full', now), 'full');
    assert.equal(pictureDetail('fast', now), 'fast');
    assert.equal(pictureDetail('sharp', now), zoomedIn ? 'full' : 'sharp');
    assert.equal(pictureDetail('auto', now), !autoSharp ? 'fast' : zoomedIn ? 'full' : 'sharp');
  }
});
