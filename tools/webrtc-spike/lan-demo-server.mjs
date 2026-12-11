import { randomBytes } from 'node:crypto';
import { readFile } from 'node:fs/promises';
import { createServer } from 'node:http';
import { networkInterfaces } from 'node:os';
import { fileURLToPath } from 'node:url';

const token = process.env.MACREMOTE_DEMO_TOKEN ?? randomBytes(16).toString('hex');
const port = Number(process.env.MACREMOTE_DEMO_PORT ?? '8788');
const expiresAt = Date.now() + 10 * 60_000;
let offer = null;
let answer = null;
const root = new URL('./', import.meta.url);

function authorized(request) {
  const url = new URL(request.url ?? '/', `http://${request.headers.host ?? 'localhost'}`);
  return Date.now() < expiresAt && url.searchParams.get('token') === token;
}

function send(response, status, body, type = 'application/json; charset=utf-8') {
  response.writeHead(status, {
    'content-type': type,
    'cache-control': 'no-store',
    'content-security-policy': "default-src 'self'; connect-src 'self'; script-src 'self'; style-src 'self' 'unsafe-inline'; object-src 'none'; base-uri 'none'"
  });
  response.end(body);
}

async function readBody(request) {
  let data = '';
  for await (const chunk of request) {
    data += chunk;
    if (data.length > 65536) throw new Error('Request too large');
  }
  return JSON.parse(data);
}

const server = createServer(async (request, response) => {
  const path = new URL(request.url, `http://${request.headers.host}`).pathname;
  const remote = request.socket.remoteAddress ?? '';
  if (!/^(::1|(::ffff:)?127\.)/.test(remote)) {
    response.on('finish', () => {
      process.stdout.write(`${new Date().toLocaleTimeString()} ${remote} ${request.method} ${path} ${response.statusCode}\n`);
    });
  }
  if (path === '/local-token' && request.method === 'GET') {
    const address = request.socket.remoteAddress;
    if (address === '127.0.0.1' || address === '::1' || address === '::ffff:127.0.0.1') {
      return send(response, 200, JSON.stringify({ token }));
    }
    return send(response, 403, JSON.stringify({ error: 'loopback only' }));
  }
  if (path !== '/demo.js' && !authorized(request)) return send(response, 403, JSON.stringify({ error: 'invalid or expired token' }));
  try {
    if (request.method === 'GET' && path === '/') {
      const page = await readFile(fileURLToPath(new URL('lan-demo.html', root)));
      return send(response, 200, page, 'text/html; charset=utf-8');
    }
    if (request.method === 'GET' && path === '/demo.js') {
      const script = await readFile(fileURLToPath(new URL('lan-demo.js', root)));
      return send(response, 200, script, 'text/javascript; charset=utf-8');
    }
    if (request.method === 'POST' && path === '/offer') {
      const value = await readBody(request);
      if (typeof value.sdp !== 'string' || !value.sdp.includes('m=video')) throw new Error('Invalid video offer');
      offer = value.sdp;
      answer = null;
      return send(response, 200, JSON.stringify({ ok: true }));
    }
    if (request.method === 'GET' && path === '/offer') {
      return send(response, offer ? 200 : 204, offer ? JSON.stringify({ sdp: offer }) : '');
    }
    if (request.method === 'POST' && path === '/answer') {
      const value = await readBody(request);
      if (typeof value.sdp !== 'string' || !value.sdp.includes('m=video')) throw new Error('Invalid video answer');
      answer = value.sdp;
      return send(response, 200, JSON.stringify({ ok: true }));
    }
    if (request.method === 'GET' && path === '/answer') {
      return send(response, answer ? 200 : 204, answer ? JSON.stringify({ sdp: answer }) : '');
    }
    return send(response, 404, JSON.stringify({ error: 'not found' }));
  } catch (error) {
    return send(response, 400, JSON.stringify({ error: error.message }));
  }
});
server.listen(port, '0.0.0.0', () => {
  process.stdout.write(`Synthetic video test only. Expires in 10 minutes.\n`);
  process.stdout.write(`MACREMOTE_DEMO_TOKEN=${token}\n`);
  for (const entries of Object.values(networkInterfaces())) {
    for (const entry of entries ?? []) {
      if (entry.family === 'IPv4' && !entry.internal) {
        process.stdout.write(`Open on iPhone: http://${entry.address}:${port}/?token=${token}\n`);
      }
    }
  }
  process.stdout.write(`Local service: http://127.0.0.1:${port}/?token=${token}\n`);
});
