import assert from 'node:assert/strict';
import test from 'node:test';

globalThis.matchMedia ??= () => ({ matches: false });
const { keyFor, textPieces } = await import('../public/input.js');

test('shortcuts use the key under a shifted symbol', () => {
  assert.deepEqual(keyFor('?'), { key: '/', mods: ['shift'] });
  assert.deepEqual(keyFor('+'), { key: '=', mods: ['shift'] });
  assert.deepEqual(keyFor('C'), { key: 'c', mods: [] });
  assert.deepEqual(keyFor(','), { key: ',', mods: [] });
});

test('long text is sent whole, in pieces the Mac accepts', () => {
  const text = 'Dictated words. '.repeat(50);
  const pieces = textPieces(text);
  assert.equal(pieces.join(''), text);
  assert.ok(pieces.every(piece => piece.length <= 256));
});

test('text is never cut through an emoji', () => {
  const pieces = textPieces('👨‍👩‍👧'.repeat(3), 1);
  assert.deepEqual(pieces, ['👨‍👩‍👧', '👨‍👩‍👧', '👨‍👩‍👧']);
});
