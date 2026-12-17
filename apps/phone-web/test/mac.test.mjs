import assert from 'node:assert/strict';
import test from 'node:test';
import { createMac } from '../public/mac.js';
import { arrange } from '../public/view.js';
import { partOf } from '../public/watch.js';

function connected() {
  const sent = [];
  const mac = createMac();
  mac.attach({ readyState: 'open', send: text => sent.push(JSON.parse(text)) });
  return { mac, sent };
}

test('answers go to the question they belong to', async () => {
  const { mac, sent } = connected();
  const first = mac.ask('view', { g: 3 });
  const second = mac.ask('apps');
  assert.deepEqual(sent[0], { t: 'ask', id: 1, q: 'view', g: 3 });
  assert.equal(mac.handle({ t: 'answer', id: 2, apps: [] }), true);
  mac.handle({ t: 'answer', id: 1, error: 'No window' });
  assert.deepEqual((await second).apps, []);
  await assert.rejects(first, /No window/);
  assert.equal(mac.handle({ t: 'clip' }), false);
});

test('losing the connection or the time limit ends every question', async () => {
  const { mac } = connected();
  await assert.rejects(mac.ask('view', {}, { timeout: 10 }), /didn’t answer/);
  const open = mac.ask('view');
  mac.detach();
  await assert.rejects(open, /Connection lost/);
  await assert.rejects(mac.ask('view'), /Not connected/);
});

test('a Mac that lists nothing offers nothing', () => {
  const { mac } = connected();
  let told = 0;
  mac.onChange(() => told++);
  mac.offer(undefined);
  assert.equal(mac.can('view'), false);
  mac.offer(['view']);
  assert.equal(mac.can('view'), true);
  mac.detach();
  assert.equal(mac.can('view'), false);
  assert.equal(told, 4);
});

test('Phone View puts buttons side by side and rows in a card', () => {
  const kinds = arrange([{ k: 'section' }, { k: 'button' }, { k: 'menu' }, { k: 'row' }, { k: 'toggle' }, { k: 'text' }, { k: 'button' }])
    .map(block => `${block.kind}:${block.items.length}`);
  assert.deepEqual(kinds, ['section:1', 'keys:2', 'card:2', 'text:1', 'keys:1']);
});

test('Tell Me When sends the part of the picture under the selection', () => {
  const picture = { left: 0, top: 100, width: 400, height: 200 };
  assert.deepEqual(partOf(picture, { left: 100, top: 150, right: 300, bottom: 250 }), { x: 0.25, y: 0.25, w: 0.5, h: 0.5 });
  assert.deepEqual(partOf(picture, { left: -50, top: 0, right: 900, bottom: 900 }), { x: 0, y: 0, w: 1, h: 1 });
  assert.equal(partOf(picture, { left: 0, top: 0, right: 50, bottom: 60 }), null);
});
