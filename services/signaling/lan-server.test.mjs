import assert from 'node:assert/strict';
import { once } from 'node:events';
import { request as httpRequest } from 'node:http';
import { test } from 'node:test';
import { createLanServer, isLocalMac, wifiUrls } from './lan-server.mjs';

const token = 'a'.repeat(32);
const viewerId = 'b'.repeat(32);
const sdp = 'v=0\r\nm=video 9 UDP/TLS/RTP/SAVPF 96\r\n';

// node:http, because fetch adds browser headers that the Mac endpoints refuse.
function call(server, method, path, { body, headers = {} } = {}) {
  return new Promise((resolve, reject) => {
    const request = httpRequest({ host: '127.0.0.1', port: server.address().port, method, path, headers }, response => {
      let text = '';
      response.on('data', chunk => { text += chunk; });
      response.on('end', () => resolve({ status: response.statusCode, body: text && response.headers['content-type'].includes('json') ? JSON.parse(text) : text }));
    });
    request.on('error', reject);
    request.end(body && JSON.stringify(body));
  });
}

async function withServer(options, run) {
  const server = createLanServer({ token, ...options }).listen(0, '127.0.0.1');
  await once(server, 'listening');
  const phone = (method, path, body) => call(server, method, path, { body, headers: { 'x-macremote-token': token } });
  const mac = (method, path, body) => call(server, method, path, { body });
  try { await run({ server, phone, mac }); } finally { server.closeAllConnections(); server.close(); }
}

test('connects one approved phone and turns a second away', () => withServer({}, async ({ phone, mac }) => {
  assert.equal((await phone('GET', '/api/offer')).status, 204);
  const { body: { id } } = await mac('PUT', '/mac/offer', { sdp });
  assert.deepEqual((await phone('GET', '/api/offer')).body, { id, sdp });
  assert.equal((await mac('GET', '/mac/answer')).status, 204);
  assert.equal((await phone('POST', '/api/answer', { id, sdp, viewerId })).status, 200);
  assert.equal((await phone('GET', '/api/offer')).status, 409);
  assert.equal((await phone('POST', '/api/answer', { id, sdp, viewerId })).status, 409);
  assert.deepEqual((await mac('GET', '/mac/answer')).body, { sdp, viewerId, address: '127.0.0.1' });
  assert.equal((await phone('GET', `/api/decision?id=${id}`)).body.state, 'pending');
  assert.equal((await mac('POST', '/mac/decision', { id, state: 'accepted' })).status, 200);
  assert.equal((await phone('GET', `/api/decision?id=${id}`)).body.state, 'accepted');
  assert.equal((await mac('POST', '/mac/decision', { id, state: 'denied' })).status, 409);
  await mac('DELETE', '/mac/offer');
  assert.equal((await phone('GET', `/api/decision?id=${id}`)).body.state, 'gone');
}));

test('a denied phone still learns it was denied after the next offer', () => withServer({}, async ({ phone, mac }) => {
  const { body: { id } } = await mac('PUT', '/mac/offer', { sdp });
  await phone('POST', '/api/answer', { id, sdp, viewerId });
  await mac('POST', '/mac/decision', { id, state: 'denied' });
  await mac('PUT', '/mac/offer', { sdp });
  assert.equal((await phone('GET', `/api/decision?id=${id}`)).body.state, 'denied');
}));

test('a phone can end only its own session', () => withServer({}, async ({ phone, mac }) => {
  const { body: { id } } = await mac('PUT', '/mac/offer', { sdp });
  await phone('POST', '/api/answer', { id, sdp, viewerId });
  await phone('POST', '/api/leave', { id, viewerId: 'c'.repeat(32) });
  assert.equal((await mac('GET', '/mac/answer')).status, 200);
  await phone('POST', '/api/leave', { id, viewerId });
  assert.equal((await mac('GET', '/mac/answer')).status, 410);
}));

test('refuses phones without the link token', () => withServer({}, async ({ server }) => {
  for (const headers of [{}, { 'x-macremote-token': 'wrong' }]) {
    assert.equal((await call(server, 'GET', '/api/offer', { headers })).status, 403);
  }
}));

test('keeps browsers and other devices out of the Mac endpoints', () => withServer({}, async ({ server }) => {
  for (const headers of [{ origin: 'http://evil.test' }, { host: 'evil.test' }, { 'sec-fetch-site': 'cross-site' }]) {
    const reply = await call(server, 'GET', '/mac/info', { headers });
    assert.equal(reply.status, 403);
    assert.ok(!JSON.stringify(reply.body).includes(token));
  }
  assert.equal(isLocalMac({ socket: { remoteAddress: '192.0.2.4' }, headers: { host: '127.0.0.1:8790' } }), false);
}));

test('stops offering once the Mac goes quiet', async () => {
  let time = 1_000_000;
  await withServer({ now: () => time }, async ({ phone, mac }) => {
    const { body: { id } } = await mac('PUT', '/mac/offer', { sdp });
    assert.equal((await phone('GET', '/api/offer')).status, 200);
    time += 7000;
    assert.equal((await phone('GET', '/api/offer')).status, 204);
    assert.equal((await phone('POST', '/api/answer', { id, sdp, viewerId })).status, 409);
  });
});

test('rejects malformed and oversized bodies', () => withServer({}, async ({ phone, mac }) => {
  const { body: { id } } = await mac('PUT', '/mac/offer', { sdp });
  assert.equal((await phone('POST', '/api/answer', { id, sdp: 'nope', viewerId })).status, 400);
  assert.equal((await phone('POST', '/api/answer', { id, sdp, viewerId: '<script>' })).status, 400);
  assert.equal((await phone('POST', '/api/answer', { id, sdp: 'x'.repeat(70000), viewerId })).status, 400);
}));

test('serves the viewer page without the token and lists Wi-Fi addresses', async () => {
  await withServer({}, async ({ server }) => {
    const page = await call(server, 'GET', '/');
    assert.equal(page.status, 200);
    assert.ok(!page.body.includes(token));
    assert.equal((await call(server, 'GET', '/../server.mjs')).status, 404);
  });
  const address = (ip, internal = false) => [{ family: 'IPv4', address: ip, internal }];
  assert.deepEqual(wifiUrls(1, { lo0: address('127.0.0.1', true), utun3: address('10.0.0.1'), en0: address('192.0.2.10') }), ['http://192.0.2.10:1']);
});
