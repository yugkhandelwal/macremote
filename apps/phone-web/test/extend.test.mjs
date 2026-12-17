import assert from 'node:assert/strict';
import test from 'node:test';
import { createMac } from '../public/mac.js';

const listeners = {};
const attributes = new Map();
const button = {
  hidden: true, addEventListener: (type, run) => { listeners[type] = run; },
  setAttribute: (name, value) => attributes.set(name, value), getAttribute: name => attributes.get(name) ?? null,
  removeAttribute: name => attributes.delete(name)
};
let turned = null;
globalThis.document = { querySelector: () => button, addEventListener() {}, visibilityState: 'visible' };
globalThis.matchMedia = () => ({ addEventListener: (_, run) => { turned = run; } });
const { createExtend, isTurned } = await import('../public/extend.js');
const settle = (ms = 0) => new Promise(resolve => setTimeout(resolve, ms));

test('a display is turned when it stands the other way from the phone', () => {
  assert.equal(isTurned({ w: 1400, h: 640 }, { w: 800, h: 390 }), false);
  assert.equal(isTurned({ w: 1400, h: 640 }, { w: 390, h: 700 }), true);
});

test('the switch adds the display, follows the phone when it turns, and takes it away', async () => {
  const sent = [];
  const said = [];
  const mac = createMac();
  let area = { w: 800, h: 390 };
  let shown = 0;
  createExtend({ mac, toast: text => said.push(text), pictureArea: () => area, onShown: () => shown++ });
  mac.attach({ readyState: 'open', send: text => sent.push(JSON.parse(text)) });
  const answer = async fields => { mac.handle({ t: 'answer', id: sent.at(-1).id, ...fields }); await settle(); };
  assert.equal(button.hidden, true);
  mac.offer(['extend']);
  assert.equal(button.hidden, false);
  await answer({ on: false });

  listeners.click();
  listeners.click(); // a second tap while macOS is still at it
  assert.equal(sent.length, 2);
  assert.deepEqual(sent[1], { t: 'ask', id: 2, q: 'extend', on: true, w: 800, h: 390 });
  await answer({ on: true, w: 1312, h: 640 });
  assert.equal(button.getAttribute('aria-checked'), 'true');
  assert.equal(shown, 1);

  area = { w: 390, h: 700 };
  turned();
  await settle(450);
  assert.deepEqual(sent[2], { t: 'ask', id: 3, q: 'extend', w: 390, h: 700, quiet: true });
  await answer({ on: true, w: 640, h: 1148 });

  listeners.click();
  assert.equal(sent[3].on, false);
  assert.equal('w' in sent[3], false);
  await answer({ on: false });
  assert.equal(button.getAttribute('aria-checked'), 'false');
  assert.equal(said.length, 2);
});
