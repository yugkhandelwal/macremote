// Relay between one Mac and its paired phones. It forwards connection details only;
// both devices sign what matters, so the relay cannot impersonate either one.
import { DurableObject } from 'cloudflare:workers';
import {
  MAC_AUTH_MS, MAX_MESSAGE_CHARS, MAX_PHONES_PER_ADDRESS, MAX_PHONES_PER_ROOM, base64url, cleanIceServers, macIsLive,
  parseRoute, verifyMacAuth, withinRate
} from './protocol.js';

const TURN_TTL_SECONDS = 48 * 60 * 60;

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
    const address = request.headers.get('CF-Connecting-IP') ?? 'local';
    if (role === 'phone') {
      // Anyone who knows a Mac's ID could fill its phone slots. Each address keeps at most a few connections,
      // and a full room makes space by closing its oldest. A new connection always gets in: refusing it would
      // lock out a phone whose earlier connections died without closing, as they do after a network change.
      const oldestFirst = list => [...list].sort((a, b) => (a.deserializeAttachment()?.since ?? 0) - (b.deserializeAttachment()?.since ?? 0));
      const live = () => this.phones().filter(phone => phone.readyState === WebSocket.OPEN);
      const fromHere = oldestFirst(live().filter(phone => phone.deserializeAttachment()?.address === address));
      for (const phone of fromHere.slice(0, Math.max(0, fromHere.length - MAX_PHONES_PER_ADDRESS + 1))) phone.close(1013, 'Replaced');
      const open = oldestFirst(live());
      for (const phone of open.slice(0, Math.max(0, open.length - MAX_PHONES_PER_ROOM + 1))) phone.close(1013, 'Room full');
    }
    const [client, server] = Object.values(new WebSocketPair());
    this.ctx.acceptWebSocket(server, [role]);
    const meta = {
      role, macId, address, since: Date.now(), cid: crypto.randomUUID(), authed: role === 'phone', count: 0, windowStart: 0
    };
    if (role === 'mac') {
      meta.nonce = base64url(crypto.getRandomValues(new Uint8Array(24)));
      server.send(JSON.stringify({ t: 'challenge', nonce: meta.nonce }));
      // A Mac connection that doesn't prove itself in time is closed.
      await this.ctx.storage.setAlarm(Date.now() + MAC_AUTH_MS);
    } else {
      server.send(JSON.stringify({ t: this.mac() ? 'mac-online' : 'mac-offline' }));
    }
    server.serializeAttachment(meta);
    return new Response(null, { status: 101, webSocket: client });
  }

  async alarm() {
    for (const socket of this.ctx.getWebSockets('mac')) {
      const meta = socket.deserializeAttachment();
      if (!meta?.authed && Date.now() - (meta?.since ?? 0) >= MAC_AUTH_MS) socket.close(1008, 'Authentication timed out');
    }
  }

  /** Short-lived TURN credentials, if the relay's owner set up Cloudflare TURN. Empty otherwise. */
  async iceServers() {
    const { TURN_KEY_ID: id, TURN_KEY_API_TOKEN: token } = this.env;
    if (!id || !token) return [];
    try {
      const response = await fetch(`https://rtc.live.cloudflare.com/v1/turn/keys/${id}/credentials/generate-ice-servers`, {
        method: 'POST',
        headers: { Authorization: `Bearer ${token}`, 'Content-Type': 'application/json' },
        body: JSON.stringify({ ttl: TURN_TTL_SECONDS })
      });
      return response.ok ? cleanIceServers(await response.json()) : [];
    } catch {
      return [];
    }
  }

  /** The Mac's connection, if it has proved itself and still pings. A silent one is closed. */
  mac() {
    for (const socket of this.ctx.getWebSockets('mac')) {
      const meta = socket.deserializeAttachment();
      if (!meta?.authed) continue;
      if (macIsLive(meta, this.ctx.getWebSocketAutoResponseTimestamp(socket))) return socket;
      try { socket.close(1001, 'Silent'); } catch {}
    }
    return undefined;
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
      socket.send(JSON.stringify({ t: 'ready', ice: await this.iceServers() }));
      return this.broadcast({ t: 'mac-online' });
    }

    // The Mac asks for fresh TURN credentials from time to time.
    if (message.t === 'ice') return socket.send(JSON.stringify({ t: 'ice', ice: await this.iceServers() }));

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
