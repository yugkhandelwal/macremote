import assert from 'node:assert/strict';
import { test } from 'node:test';
import {
  MAC_SILENT_MS, base64url, challengeText, fromBase64url, macIdFor, macIsLive, parseRoute, verifyMacAuth, withinRate
} from '../src/protocol.js';

async function macKey() {
  const pair = await crypto.subtle.generateKey({ name: 'ECDSA', namedCurve: 'P-256' }, false, ['sign', 'verify']);
  const raw = new Uint8Array(await crypto.subtle.exportKey('raw', pair.publicKey));
  return { pair, raw, macId: await macIdFor(raw) };
}

async function sign(pair, text) {
  return base64url(new Uint8Array(await crypto.subtle.sign({ name: 'ECDSA', hash: 'SHA-256' }, pair.privateKey, new TextEncoder().encode(text))));
}

test('routes only well-formed room paths', () => {
  assert.deepEqual(parseRoute('/ws/mac/abcdefghijklmnopqrstuv'), { role: 'mac', macId: 'abcdefghijklmnopqrstuv' });
  assert.deepEqual(parseRoute('/ws/phone/ABCDEFGHIJ_-0123456789'), { role: 'phone', macId: 'ABCDEFGHIJ_-0123456789' });
  for (const path of ['/ws/mac/short', '/ws/admin/abcdefghijklmnopqrstuv', '/ws/phone/abcdefghijklmnopqrstuv/x', '/ws/phone/abcdefghijklmnopqrs%2F']) {
    assert.equal(parseRoute(path), null, path);
  }
});

test('base64url round-trips and rejects other alphabets', () => {
  const bytes = crypto.getRandomValues(new Uint8Array(40));
  assert.deepEqual(fromBase64url(base64url(bytes)), bytes);
  assert.throws(() => fromBase64url('a+b/'));
});

test('a Mac proves its room with a signature from the matching key', async () => {
  const mac = await macKey();
  const nonce = 'nonce-1';
  const message = { t: 'auth', pub: base64url(mac.raw), sig: await sign(mac.pair, challengeText(mac.macId, nonce)) };
  assert.equal(await verifyMacAuth(mac.macId, nonce, message), true);
  assert.equal(await verifyMacAuth(mac.macId, 'other-nonce', message), false, 'replayed challenge');

  const intruder = await macKey();
  const forged = { t: 'auth', pub: base64url(intruder.raw), sig: await sign(intruder.pair, challengeText(mac.macId, nonce)) };
  assert.equal(await verifyMacAuth(mac.macId, nonce, forged), false, 'key does not match room');
  assert.equal(await verifyMacAuth(mac.macId, nonce, { t: 'auth', pub: 'x', sig: 'y' }), false);
  assert.equal(await verifyMacAuth(mac.macId, nonce, null), false);
});

test('rate limit resets each minute', () => {
  const meta = { role: 'phone', count: 0, windowStart: 0 };
  for (let i = 0; i < 120; i++) assert.equal(withinRate(meta, 1000), true);
  assert.equal(withinRate(meta, 1000), false);
  assert.equal(withinRate(meta, 61_001), true);
});

test('keeps only usable TURN servers', async () => {
  const { cleanIceServers } = await import('../src/protocol.js');
  assert.deepEqual(cleanIceServers({
    iceServers: [
      { urls: ['stun:stun.cloudflare.com:3478', 'stun:stun.cloudflare.com:53'] },
      { urls: ['turn:turn.cloudflare.com:3478?transport=udp', 'turn:turn.cloudflare.com:53?transport=udp', 'https://evil'], username: 'u', credential: 'c' },
      { urls: 'javascript:alert(1)' }
    ]
  }), [
    { urls: ['stun:stun.cloudflare.com:3478'] },
    { urls: ['turn:turn.cloudflare.com:3478?transport=udp'], username: 'u', credential: 'c' }
  ]);
  assert.deepEqual(cleanIceServers({ iceServers: { urls: 'turns:turn.cloudflare.com:443', username: 'u', credential: 'c' } }),
    [{ urls: ['turns:turn.cloudflare.com:443'], username: 'u', credential: 'c' }]);
  assert.deepEqual(cleanIceServers(null), []);
});

test('a Mac that stops pinging counts as gone', () => {
  const now = 1_000_000;
  const meta = { since: now - 5 * MAC_SILENT_MS };
  assert.equal(macIsLive({ since: now - 1000 }, null, now), true, 'just connected, no ping yet');
  assert.equal(macIsLive(meta, new Date(now - 25_000), now), true, 'pinged recently');
  assert.equal(macIsLive(meta, new Date(now - MAC_SILENT_MS), now), false, 'silent too long');
  assert.equal(macIsLive(meta, null, now), false, 'never pinged since connecting long ago');
});
