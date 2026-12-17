import assert from 'node:assert/strict';
import test from 'node:test';
import { createMac } from '../public/mac.js';
import { arrange, split } from '../public/view.js';
import { placeOf } from '../public/desktops.js';
import { dragged } from '../public/watch.js';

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

test('Phone View shows the content, the sidebar and the toolbar apart', () => {
  const parts = split([
    { k: 'section', n: 'Toolbar', r: 'toolbar' }, { k: 'button', n: 'Back' }, { k: 'button', n: 'Forward', off: true },
    { k: 'section', n: 'Sidebar', r: 'sidebar' }, { k: 'row', n: 'Downloads' },
    { k: 'section', n: 'Files', r: 'list' }, { k: 'row', n: 'Plan' }, { k: 'section', n: '', r: 'rest' }, { k: 'text', n: '3 items' }
  ]);
  assert.deepEqual(Object.keys(parts), ['content', 'sidebar', 'toolbar']);
  assert.deepEqual(parts.toolbar.map(item => item.n), ['Toolbar', 'Back']);
  assert.deepEqual(parts.content.filter(item => item.k !== 'section').map(item => item.n), ['Plan', '3 items']);
  // A 0.9.0 Mac doesn't say which part a section is.
  assert.deepEqual(Object.keys(split([{ k: 'section', n: 'Sidebar' }, { k: 'row', n: 'Downloads' }])), ['content']);
});

test('Tell Me When: the chosen part moves and resizes, and stays inside the picture', () => {
  const part = { x: 0.25, y: 0.25, w: 0.5, h: 0.5 };
  const least = { w: 0.125, h: 0.125 };
  assert.deepEqual(dragged(part, 'move', 0.125, -0.5, least), { x: 0.375, y: 0, w: 0.5, h: 0.5 });
  assert.deepEqual(dragged(part, 'move', 9, 9, least), { x: 0.5, y: 0.5, w: 0.5, h: 0.5 });
  assert.deepEqual(dragged(part, 'se', 9, -9, least), { x: 0.25, y: 0.25, w: 0.75, h: 0.125 });
  assert.deepEqual(dragged(part, 'nw', -0.125, 9, least), { x: 0.125, y: 0.625, w: 0.625, h: 0.125 });
});

test('windows are drawn inside their desktop, and never too small to see', () => {
  assert.deepEqual(placeOf([0.25, 0.1, 0.5, 0.6]), { left: '25%', top: '10%', width: '50%', height: '60%' });
  assert.deepEqual(placeOf([-0.2, 0.95, 0.01, 0.01]), { left: '0%', top: '84%', width: '12%', height: '16%' });
});
