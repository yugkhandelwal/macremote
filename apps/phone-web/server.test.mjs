import assert from 'node:assert/strict';
import { test } from 'node:test';
import { once } from 'node:events';
import { createWebServer } from './server.mjs';

test('serves the phone scaffold and blocks unknown paths', async () => {
  const server = createWebServer().listen(0, '127.0.0.1');
  await once(server, 'listening');
  try {
    const base = `http://127.0.0.1:${server.address().port}`;
    const page = await fetch(base);
    assert.equal(page.status, 200);
    assert.match(await page.text(), /MacRemote/);
    const missing = await fetch(`${base}/secret`);
    assert.equal(missing.status, 404);
  } finally {
    server.close();
  }
});
