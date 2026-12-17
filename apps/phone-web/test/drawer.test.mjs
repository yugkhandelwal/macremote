import assert from 'node:assert/strict';
import test from 'node:test';

globalThis.IntersectionObserver ??= class {};
const { firstOf, found, letterOf, sorted } = await import('../public/actions.js');

const app = (n, more = {}) => ({ id: `/${n}`, n, kind: 'app', ...more });
const names = items => items.map(item => item.n);

test('apps are filed under their first letter, accents and case aside', () => {
  assert.deepEqual(['Safari', 'élan', ' notes', '1Password', '日記', ''].map(letterOf), ['S', 'E', 'N', '#', '#', '#']);
});

test('the drawer runs A to Z, then everything else', () => {
  assert.deepEqual(names(sorted([app('Zed'), app('1Password'), app('app'), app('Élan'), app('Dock')])), ['app', 'Dock', 'Élan', 'Zed', '1Password']);
});

test('what was used last comes first, then what is open, each once', () => {
  const items = [app('A', { run: true }), app('B'), app('C', { run: true }), app('D')];
  assert.deepEqual(names(firstOf(items, ['/D', '/gone', '/C'])), ['D', 'C', 'A']);
  assert.deepEqual(names(firstOf(items, ['/D', '/C'], 2)), ['D', 'C']);
});

test('search puts names that start with the words first', () => {
  const items = [app('Disk Utility'), app('Audio MIDI Setup'), app('Migration'), app('Midnight')];
  assert.deepEqual(names(found(items, ' mi')), ['Midnight', 'Migration', 'Audio MIDI Setup']);
  assert.deepEqual(found(items, 'zzz'), []);
});
