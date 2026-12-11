import { createHash } from 'node:crypto';
import { createServer } from 'node:http';
import { fileURLToPath } from 'node:url';

const MAX_FRAME_BYTES = 8192;
const KEY_PATTERN = /^[A-Za-z0-9+/]{22}==$/;

function sendFrame(socket, opcode, payload = Buffer.alloc(0)) {
  const body = Buffer.isBuffer(payload) ? payload : Buffer.from(payload);
  const header = body.length < 126
    ? Buffer.from([0x80 | opcode, body.length])
    : Buffer.from([0x80 | opcode, 126, body.length >> 8, body.length & 0xff]);
  socket.write(Buffer.concat([header, body]));
}

function acceptSocket(socket) {
  let pending = Buffer.alloc(0);
  socket.on('data', (chunk) => {
    pending = Buffer.concat([pending, chunk]);
    if (pending.length > MAX_FRAME_BYTES + 14) return socket.destroy();
    while (pending.length >= 2) {
      const first = pending[0];
      const second = pending[1];
      const masked = (second & 0x80) !== 0;
      const lengthCode = second & 0x7f;
      if (!masked || (first & 0x70) !== 0 || (first & 0x80) === 0 || lengthCode > 126) return socket.destroy();
      const extra = lengthCode === 126 ? 2 : 0;
      if (pending.length < 2 + extra + 4) return;
      const length = extra ? pending.readUInt16BE(2) : lengthCode;
      if (length > MAX_FRAME_BYTES) return socket.destroy();
      const start = 2 + extra + 4;
      if (pending.length < start + length) return;
      const mask = pending.subarray(2 + extra, start);
      const payload = Buffer.from(pending.subarray(start, start + length));
      for (let i = 0; i < payload.length; i++) payload[i] ^= mask[i % 4];
      pending = pending.subarray(start + length);
      const opcode = first & 0x0f;
      if (opcode === 0x8) return socket.end();
      if (opcode === 0x9) {
        sendFrame(socket, 0xa, payload);
        continue;
      }
      if (opcode !== 0x1) return socket.destroy();
      let message;
      try { message = JSON.parse(payload.toString('utf8')); } catch { return socket.destroy(); }
      if (message?.version !== 0 || message?.type !== 'hello' || typeof message?.requestId !== 'string') {
        sendFrame(socket, 0x1, JSON.stringify({ version: 0, type: 'error', requestId: null, payload: { code: 'unsupported' } }));
        continue;
      }
      sendFrame(socket, 0x1, JSON.stringify({ version: 0, type: 'hello-ack', requestId: message.requestId, payload: { phase: 0 } }));
    }
  });
}

export function createSignalingServer() {
  const server = createServer((request, response) => {
    if (request.method === 'GET' && request.url === '/health') {
      response.writeHead(200, { 'content-type': 'application/json; charset=utf-8', 'cache-control': 'no-store' });
      response.end(JSON.stringify({ status: 'ok', phase: 0 }));
      return;
    }
    response.writeHead(404);
    response.end('Not found');
  });
  server.on('upgrade', (request, socket) => {
    const key = request.headers['sec-websocket-key'];
    if (request.url !== '/ws' || request.headers.upgrade?.toLowerCase() !== 'websocket' ||
        request.headers['sec-websocket-version'] !== '13' || typeof key !== 'string' || !KEY_PATTERN.test(key)) {
      socket.end('HTTP/1.1 400 Bad Request\r\nConnection: close\r\n\r\n');
      return;
    }
    const accept = createHash('sha1').update(`${key}258EAFA5-E914-47DA-95CA-C5AB0DC85B11`).digest('base64');
    socket.write('HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Accept: ' + accept + '\r\n\r\n');
    acceptSocket(socket);
  });
  return server;
}

if (process.argv[1] && fileURLToPath(import.meta.url) === process.argv[1]) {
  const host = process.env.SIGNAL_HOST ?? '127.0.0.1';
  const port = Number(process.env.SIGNAL_PORT ?? '8787');
  if (host !== '127.0.0.1' && host !== '::1') {
    throw new Error('Phase 0 signaling is unauthenticated and must bind to loopback only.');
  }
  createSignalingServer().listen(port, host, () => {
    process.stdout.write(`MacRemote local signaling: http://${host}:${port}/health\n`);
  });
}
