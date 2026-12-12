import assert from 'node:assert/strict';
import { createHash, randomBytes } from 'node:crypto';
import { test } from 'node:test';
import { Sha256 } from '../public/sha256.js';

test('matches SHA-256 for any split of the input', () => {
  for (const size of [0, 1, 55, 56, 63, 64, 65, 1000, 200_003]) {
    const data = randomBytes(size);
    const expected = createHash('sha256').update(data).digest('hex');
    const hash = new Sha256();
    for (let at = 0; at < size;) {
      const step = 1 + Math.floor(Math.random() * 7000);
      hash.update(data.subarray(at, at + step));
      at += step;
    }
    assert.equal(hash.hex(), expected, `size ${size}`);
  }
});
