// Home Wi-Fi signaling for Phase 1. Introduces one phone to the Mac; video goes directly between them.
import { randomBytes, timingSafeEqual } from 'node:crypto';
import { readFile } from 'node:fs/promises';
import { createServer } from 'node:http';
import { networkInterfaces } from 'node:os';
import { fileURLToPath } from 'node:url';

const MAX_BODY = 65536;
const MAC_TIMEOUT_MS = 6000;
const webRoot = new URL('../../apps/phone-web/', import.meta.url);
const pages = new Map([
  ['/', ['viewer.html', 'text/html; charset=utf-8']],
  ['/viewer.js', ['viewer.js', 'text/javascript; charset=utf-8']],
  ['/input.js', ['input.js', 'text/javascript; charset=utf-8']],
  ['/viewer.css', ['viewer.css', 'text/css; charset=utf-8']]
]);
const headers = {
  'cache-control': 'no-store',
  'referrer-policy': 'no-referrer',
  'x-content-type-options': 'nosniff',
  'content-security-policy': "default-src 'self'; object-src 'none'; base-uri 'none'; frame-ancestors 'none'"
};

export function isLoopback(address) {
  return /^(::1|(::ffff:)?127\.\d+\.\d+\.\d+)$/.test(address ?? '');
}

/** Only native programs on this Mac may act as the Mac: browsers add Origin or a foreign Host. */
export function isLocalMac(request) {
  return isLoopback(request.socket.remoteAddress) &&
    /^(127\.0\.0\.1|localhost|\[::1\])(:\d+)?$/.test(request.headers.host ?? '') &&
    request.headers.origin === undefined && request.headers['sec-fetch-site'] === undefined;
}

export function wifiUrls(port, interfaces = networkInterfaces()) {
  return Object.entries(interfaces)
    .filter(([name]) => /^en\d+$/.test(name))
    .sort(([a], [b]) => a.localeCompare(b, undefined, { numeric: true }))
    .flatMap(([, entries]) => entries ?? [])
    .filter(entry => entry.family === 'IPv4' && !entry.internal)
    .map(entry => `http://${entry.address}:${port}`);
}

async function readJson(request) {
  const chunks = [];
  let size = 0;
  for await (const chunk of request) {
    size += chunk.length;
    if (size > MAX_BODY) throw new Error('Request too large');
    chunks.push(chunk);
  }
  return JSON.parse(Buffer.concat(chunks).toString('utf8'));
}

export function createLanServer({ token = randomBytes(16).toString('hex'), now = Date.now, log = () => {} } = {}) {
  // offer: { id, sdp, state: 'open' | 'pending' | 'accepted' | 'denied', answer }
  let offer = null;
  let lastDenied = null;
  let macSeen = 0;
  const macAlive = () => now() - macSeen < MAC_TIMEOUT_MS;

  function tokenMatches(value) {
    const given = Buffer.from(String(value ?? ''));
    const wanted = Buffer.from(token);
    return given.length === wanted.length && timingSafeEqual(given, wanted);
  }

  function send(response, status, body) {
    response.writeHead(status, { ...headers, 'content-type': 'application/json; charset=utf-8' });
    response.end(body === undefined ? '' : JSON.stringify(body));
  }

  async function mac(request, response, path, port) {
    if (!isLocalMac(request)) return send(response, 403, { error: 'this Mac only' });
    const route = `${request.method} ${path}`;
    macSeen = now();
    if (route === 'GET /mac/info') return send(response, 200, { token, urls: wifiUrls(port) });
    if (route === 'POST /mac/heartbeat') return send(response, 200, {});
    if (route === 'PUT /mac/offer') {
      const { sdp } = await readJson(request);
      if (typeof sdp !== 'string' || !sdp.includes('m=video')) return send(response, 400, { error: 'invalid offer' });
      offer = { id: randomBytes(8).toString('hex'), sdp, state: 'open', answer: null };
      return send(response, 200, { id: offer.id });
    }
    if (route === 'DELETE /mac/offer') {
      offer = null;
      macSeen = 0;
      return send(response, 200, {});
    }
    if (route === 'GET /mac/answer') {
      if (!offer) return send(response, 410, { error: 'no offer' });
      return offer.answer ? send(response, 200, offer.answer) : send(response, 204);
    }
    if (route === 'POST /mac/decision') {
      const { id, state } = await readJson(request);
      if (offer?.id !== id || offer.state !== 'pending' || !['accepted', 'denied'].includes(state)) {
        return send(response, 409, { error: 'nothing to decide' });
      }
      offer.state = state;
      if (state === 'denied') lastDenied = id;
      log(`viewer ${offer.answer.address} ${state}`);
      return send(response, 200, {});
    }
    return send(response, 404, { error: 'not found' });
  }

  async function phone(request, response, url) {
    if (!tokenMatches(request.headers['x-macremote-token'])) return send(response, 403, { error: 'wrong link' });
    const route = `${request.method} ${url.pathname}`;
    if (route === 'GET /api/offer') {
      if (!offer || !macAlive()) return send(response, 204);
      if (offer.state !== 'open') return send(response, 409, { error: 'busy' });
      return send(response, 200, { id: offer.id, sdp: offer.sdp });
    }
    if (route === 'POST /api/answer') {
      const { id, sdp, viewerId } = await readJson(request);
      if (typeof sdp !== 'string' || !sdp.includes('m=video') || !/^[0-9a-f]{32}$/.test(viewerId ?? '')) {
        return send(response, 400, { error: 'invalid answer' });
      }
      if (offer?.id !== id || offer.state !== 'open' || !macAlive()) return send(response, 409, { error: 'busy' });
      const address = request.socket.remoteAddress.replace(/^::ffff:/, '');
      offer.answer = { sdp, viewerId, address };
      offer.state = 'pending';
      log(`viewer ${address} asked to connect`);
      return send(response, 200, {});
    }
    if (route === 'GET /api/decision') {
      if (lastDenied === url.searchParams.get('id')) return send(response, 200, { state: 'denied' });
      const current = offer?.id === url.searchParams.get('id') && macAlive();
      return send(response, 200, { state: current ? offer.state : 'gone' });
    }
    if (route === 'POST /api/leave') {
      const { id, viewerId } = await readJson(request);
      if (offer?.id === id && offer.answer?.viewerId === viewerId) {
        offer = null;
        log('viewer left');
      }
      return send(response, 200, {});
    }
    if (route === 'POST /api/stats') {
      const value = await readJson(request);
      const line = ['fps', 'width', 'height', 'decoded', 'dropped', 'lost', 'kbps', 'rttMs', 'bufferMs', 'decodeMs']
        .filter(key => Number.isFinite(value[key])).map(key => `${key}=${value[key]}`).join(' ');
      log(`phone ${line}`);
      return send(response, 200, {});
    }
    return send(response, 404, { error: 'not found' });
  }

  const server = createServer(async (request, response) => {
    try {
      const url = new URL(request.url, 'http://localhost');
      if (url.pathname.startsWith('/mac/')) return await mac(request, response, url.pathname, server.address().port);
      if (url.pathname.startsWith('/api/')) return await phone(request, response, url);
      const page = request.method === 'GET' ? pages.get(url.pathname) : undefined;
      if (!page) return send(response, 404, { error: 'not found' });
      const body = await readFile(fileURLToPath(new URL(page[0], webRoot)));
      response.writeHead(200, { ...headers, 'content-type': page[1] });
      response.end(body);
      if (url.pathname === '/') log(`page opened by ${request.socket.remoteAddress.replace(/^::ffff:/, '')}`);
    } catch {
      if (!response.headersSent) send(response, 400, { error: 'bad request' });
    }
  });
  return server;
}

if (process.argv[1] && fileURLToPath(import.meta.url) === process.argv[1]) {
  const port = Number(process.env.MACREMOTE_LAN_PORT ?? '8790');
  const log = message => process.stdout.write(`${new Date().toLocaleTimeString()} ${message}\n`);
  createLanServer({ log }).listen(port, '0.0.0.0', () => {
    process.stdout.write(`MacRemote Wi-Fi server on port ${port}. Click Start Screen Sharing in the Mac app to get the link.\n`);
  });
}
