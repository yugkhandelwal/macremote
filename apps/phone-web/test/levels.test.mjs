import assert from 'node:assert/strict';
import test from 'node:test';

const { createSender, dragged } = await import('../public/levels.js');

test('a slider moves by as much as the finger and stops at its ends', () => {
  assert.equal(dragged(0.5, 0, 160), 0.5);
  assert.equal(dragged(0.5, 40, 160), 0.75);
  assert.equal(dragged(0.5, 400, 160), 1);
  assert.equal(dragged(0.5, -400, 160), 0);
});

test('only the newest level is sent while the Mac is still answering', async () => {
  const sent = [];
  const answers = [];
  const push = createSender(fields => {
    sent.push(fields);
    return new Promise(resolve => answers.push(resolve));
  });
  push({ volume: 0.1 });
  push({ volume: 0.2 });
  push({ volume: 0.3 });
  push({ brightness: 0.9 });
  assert.deepEqual(sent, [{ volume: 0.1 }]);
  answers.shift()();
  await new Promise(resolve => setTimeout(resolve));
  assert.deepEqual(sent, [{ volume: 0.1 }, { volume: 0.3, brightness: 0.9 }]);
});
