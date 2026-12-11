import assert from 'node:assert/strict';
import { once } from 'node:events';
import { test } from 'node:test';
import { createSignalingServer } from './server.mjs';

test('health and local WebSocket hello handshake', async () => {
  const server = createSignalingServer().listen(0, '127.0.0.1');
  await once(server, 'listening');
  try {
    const port = server.address().port;
    const health = await fetch(`http://127.0.0.1:${port}/health`);
    assert.equal(health.status, 200);
    assert.deepEqual(await health.json(), { status: 'ok', phase: 0 });

    const socket = new WebSocket(`ws://127.0.0.1:${port}/ws`);
    await new Promise((resolve, reject) => {
      socket.addEventListener('open', resolve, { once: true });
      socket.addEventListener('error', reject, { once: true });
    });
    const reply = new Promise((resolve, reject) => {
      socket.addEventListener('message', event => resolve(JSON.parse(event.data)), { once: true });
      socket.addEventListener('error', reject, { once: true });
    });
    socket.send(JSON.stringify({ version: 0, type: 'hello', requestId: 'test-1', payload: {} }));
    assert.deepEqual(await reply, { version: 0, type: 'hello-ack', requestId: 'test-1', payload: { phase: 0 } });
    socket.close();
  } finally {
    server.closeAllConnections();
    server.close();
  }
});
