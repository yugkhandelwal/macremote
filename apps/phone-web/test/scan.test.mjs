import assert from 'node:assert/strict';
import { test } from 'node:test';
import { pairingLinkFrom } from '../public/scan.js';

const origin = 'https://macremote.example.workers.dev';
const hash = `#pair=${'a'.repeat(22)}.${'b'.repeat(22)}`;

test('accepts only pairing codes for this site', () => {
  assert.equal(pairingLinkFrom(`${origin}/${hash}`, origin), hash);
  assert.equal(pairingLinkFrom(`https://evil.example/${hash}`, origin), null);
  assert.equal(pairingLinkFrom(`${origin}/#pair=short.x`, origin), null);
  assert.equal(pairingLinkFrom('not a link', origin), null);
  assert.equal(pairingLinkFrom(`http://macremote.example.workers.dev/${hash}`, origin), null);
});
