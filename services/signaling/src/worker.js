// Relay between one Mac and its paired phones. It forwards connection details only;
// both devices sign what matters, so the relay cannot impersonate either one.
import { DurableObject } from 'cloudflare:workers';
import {
  MAX_MESSAGE_CHARS, MAX_PHONES_PER_ROOM, base64url, parseRoute, verifyMacAuth, withinRate
} from './protocol.js';

export default {
  async fetch(request, env) {
    const url = new URL(request.url);
    // The deployed version, so an open phone page can tell when to reload itself.
    if (url.pathname === '/version') {
      return Response.json({ version: env.VERSION?.id || 'dev' }, { headers: { 'Cache-Control': 'no-store' } });
    }
    const route = parseRoute(url.pathname);
    if (!route) return new Response('Not found', { status: 404 });
    if (request.headers.get('Upgrade')?.toLowerCase() !== 'websocket') {
      return new Response('Expected a WebSocket', { status: 426 });
    }
    // Only this site's page may open phone connections.
    if (route.role === 'phone' && request.headers.get('Origin') !== url.origin) {
      return new Response('Forbidden', { status: 403 });
    }
    return env.ROOMS.get(env.ROOMS.idFromName(route.macId)).fetch(request);
  }
};

export class Room extends DurableObject {
  constructor(ctx, env) {
    super(ctx, env);
    // Keep-alive pings are answered without waking the object.
    ctx.setWebSocketAutoResponse(new WebSocketRequestResponsePair('{"t":"ping"}', '{"t":"pong"}'));
  }

  async fetch(request) {
    const { role, macId } = parseRoute(new URL(request.url).pathname);
    if (role === 'phone' && this.ctx.getWebSockets('phone').length >= MAX_PHONES_PER_ROOM) {
      return new Response('Too many connections', { status: 429 });
    }
    const [client, server] = Object.values(new WebSocketPair());
    this.ctx.acceptWebSocket(server, [role]);
    const meta = { role, macId, cid: crypto.randomUUID(), authed: role === 'phone', count: 0, windowStart: 0 };
    if (role === 'mac') {
      meta.nonce = base64url(crypto.getRandomValues(new Uint8Array(24)));
      server.send(JSON.stringify({ t: 'challenge', nonce: meta.nonce }));
    } else {
      server.send(JSON.stringify({ t: this.mac() ? 'mac-online' : 'mac-offline' }));
    }
    server.serializeAttachment(meta);
    return new Response(null, { status: 101, webSocket: client });
  }

  mac() {
    return this.ctx.getWebSockets('mac').find(socket => socket.deserializeAttachment()?.authed);
  }

  phones() {
    return this.ctx.getWebSockets('phone');
  }

  broadcast(message) {
    for (const phone of this.phones()) phone.send(JSON.stringify(message));
  }

  async webSocketMessage(socket, data) {
    const meta = socket.deserializeAttachment();
    if (typeof data !== 'string' || data.length > MAX_MESSAGE_CHARS) return socket.close(1009, 'Message too large');
    const allowed = withinRate(meta);
    socket.serializeAttachment(meta);
    if (!allowed) return socket.close(1008, 'Too many messages');
    let message;
    try { message = JSON.parse(data); } catch { return socket.close(1007, 'Invalid JSON'); }
    if (typeof message !== 'object' || message === null) return socket.close(1007, 'Invalid message');

    if (meta.role === 'phone') {
      const mac = this.mac();
      if (!mac) return socket.send(JSON.stringify({ t: 'mac-offline' }));
      return mac.send(JSON.stringify({ t: 'from', cid: meta.cid, m: message }));
    }

    if (!meta.authed) {
      if (message.t !== 'auth' || !await verifyMacAuth(meta.macId, meta.nonce, message)) {
        return socket.close(1008, 'Authentication failed');
      }
      for (const other of this.ctx.getWebSockets('mac')) if (other !== socket) other.close(1000, 'Replaced');
      meta.authed = true;
      socket.serializeAttachment(meta);
      socket.send(JSON.stringify({ t: 'ready' }));
      return this.broadcast({ t: 'mac-online' });
    }

    const target = this.phones().find(phone => phone.deserializeAttachment()?.cid === message.cid);
    if (message.t === 'to' && target) target.send(JSON.stringify(message.m));
    if (message.t === 'drop' && target) target.close(1000, 'Closed by Mac');
  }

  async webSocketClose(socket) {
    this.gone(socket);
  }

  async webSocketError(socket) {
    this.gone(socket);
  }

  gone(socket) {
    const meta = socket.deserializeAttachment();
    if (meta?.role === 'phone') this.mac()?.send(JSON.stringify({ t: 'gone', cid: meta.cid }));
    else if (meta?.authed && !this.mac()) this.broadcast({ t: 'mac-offline' });
  }
}
