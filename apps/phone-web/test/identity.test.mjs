import assert from 'node:assert/strict';
import { test } from 'node:test';
import { base64url, deviceId, hmac, parsePairingLink, signed, verify } from '../public/identity.js';

test('parses only well-formed pairing links', () => {
  const secret = base64url(new Uint8Array(16).fill(7));
  const link = parsePairingLink(`#pair=${'a'.repeat(22)}.${secret}`);
  assert.equal(link.macId, 'a'.repeat(22));
  assert.deepEqual(link.secret, new Uint8Array(16).fill(7));
  for (const hash of ['', '#pair=short.x', `#pair=${'a'.repeat(22)}.${secret}&x`, `#other=${'a'.repeat(22)}.${secret}`]) {
    assert.equal(parsePairingLink(hash), null, hash);
  }
});

test('verifies the Mac\'s signatures and rejects tampering', async () => {
  const pair = await crypto.subtle.generateKey({ name: 'ECDSA', namedCurve: 'P-256' }, false, ['sign', 'verify']);
  const macKey = base64url(new Uint8Array(await crypto.subtle.exportKey('raw', pair.publicKey)));
  const text = signed.offer(await deviceId(Buffer.from(macKey)), 'p', 'm', 'v=0');
  const sig = base64url(new Uint8Array(await crypto.subtle.sign({ name: 'ECDSA', hash: 'SHA-256' }, pair.privateKey, new TextEncoder().encode(text))));
  assert.equal(await verify(macKey, text, sig), true);
  assert.equal(await verify(macKey, text.replace('v=0', 'v=1'), sig), false);
  assert.equal(await verify('not-a-key', text, sig), false);
});

test('pairing proof depends on the secret', async () => {
  const text = signed.pairProof('m'.repeat(22), 'phone');
  assert.notEqual(await hmac(new Uint8Array(16).fill(1), text), await hmac(new Uint8Array(16).fill(2), text));
});

test('pairing code matches the Mac and depends on the phone key', async () => {
  const { pairCode } = await import('../public/identity.js');
  const secret = new Uint8Array(16).fill(7);
  // Same inputs on the Mac (DeviceKey.pairCode) give 368358.
  assert.equal(await pairCode(secret, 'm'.repeat(22), 'phone-key'), '368358');
  assert.notEqual(await pairCode(secret, 'm'.repeat(22), 'other-key'), '368358');
});

test('hello text binds the Mac, phone, nonce and time', () => {
  assert.equal(signed.hello('mac', 'phone', 'nonce', 42), 'macremote-hello\nmac\nphone\nnonce\n42');
});

test('the TURN list is signed with the offer, as the Mac signs it', async () => {
  // Must equal Signed.offerWithIce on the Mac (tools/test-mac.sh checks the same string).
  assert.equal(signed.offerWithIce('mac', 'p', 'm', '[{"urls":["turn:x"]}]', 'v=0\r\n'),
    'macremote-offer-ice\nmac\np\nm\n[{"urls":["turn:x"]}]\nv=0\r\n');
  const pair = await crypto.subtle.generateKey({ name: 'ECDSA', namedCurve: 'P-256' }, false, ['sign', 'verify']);
  const macKey = base64url(new Uint8Array(await crypto.subtle.exportKey('raw', pair.publicKey)));
  const text = signed.offerWithIce('mac', 'p', 'm', '[{"urls":["turn:good"]}]', 'v=0');
  const sig = base64url(new Uint8Array(await crypto.subtle.sign({ name: 'ECDSA', hash: 'SHA-256' }, pair.privateKey, new TextEncoder().encode(text))));
  assert.equal(await verify(macKey, text, sig), true);
  assert.equal(await verify(macKey, text.replace('turn:good', 'turn:evil'), sig), false);
});
