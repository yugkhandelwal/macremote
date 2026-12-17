import assert from 'node:assert/strict';
import test from 'node:test';
import { fileIcon, formatSize, idOf, withId } from '../public/files.js';

test('file chunks carry their transfer id', () => {
  const message = withId(0x01020304, new Uint8Array([9, 8, 7]).buffer);
  assert.equal(idOf(message), 0x01020304);
  assert.deepEqual([...new Uint8Array(message).slice(4)], [9, 8, 7]);
  assert.equal(idOf(new ArrayBuffer(2)), -1);
});

test('sizes read naturally', () => {
  assert.equal(formatSize(512), '512 B');
  assert.equal(formatSize(1500), '1.5 KB');
  assert.equal(formatSize(23_400_000), '23 MB');
  assert.equal(formatSize(4_000_000_000), '4.0 GB');
});

test('files get an icon for their kind', () => {
  assert.equal(fileIcon('Holiday.JPG'), 'image');
  assert.equal(fileIcon('backup.tar'), 'archive');
  assert.equal(fileIcon('README'), 'file');
  assert.equal(fileIcon('odd.zzz'), 'file');
});
