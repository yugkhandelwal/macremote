// The phone's WebSocket to its Mac's room on the relay.

// The relay answers every ping. A socket that stays silent past PING_MS + SILENT_MS is dead (common after a
// network change or a spell in the background), so it is closed: whatever was waiting on it then fails and
// the page starts over, instead of waiting for a reply that can never come.
const PING_MS = 15000;
const SILENT_MS = 10000;
const OPEN_MS = 10000;

export function openRoom(macId) {
  const socket = new WebSocket(`${location.protocol === 'https:' ? 'wss' : 'ws'}://${location.host}/ws/phone/${macId}`);
  const queue = [];
  const waiting = [];
  let closed = false;
  let macOnline = false;
  let heard = Date.now();

  function deliver(message) {
    if (message.t === 'mac-online') macOnline = true;
    if (message.t === 'mac-offline') macOnline = false;
    const index = waiting.findIndex(waiter => waiter.types.includes(message.t));
    if (index >= 0) waiting.splice(index, 1)[0].resolve(message);
    else queue.push(message);
  }

  socket.onmessage = ({ data }) => {
    heard = Date.now();
    try { deliver(JSON.parse(data)); } catch {}
  };
  const openTimer = setTimeout(() => { if (socket.readyState === WebSocket.CONNECTING) socket.close(); }, OPEN_MS);
  const keepAlive = setInterval(() => {
    if (socket.readyState !== WebSocket.OPEN) return;
    if (Date.now() - heard > PING_MS + SILENT_MS) return socket.close();
    socket.send('{"t":"ping"}');
  }, PING_MS);
  socket.onclose = () => {
    clearTimeout(openTimer);
    clearInterval(keepAlive);
    closed = true;
    for (const waiter of waiting.splice(0)) waiter.reject(new Error('Lost the connection to the relay'));
  };
  const opened = new Promise((resolve, reject) => {
    socket.onopen = resolve;
    socket.onerror = () => reject(new Error('Could not reach the relay'));
    socket.addEventListener('close', () => reject(new Error('Could not reach the relay')));
  });

  return {
    opened,
    get closed() { return closed; },
    get macOnline() { return macOnline; },
    send(message) {
      if (socket.readyState === WebSocket.OPEN) socket.send(JSON.stringify(message));
    },
    /** Waits for the next message of one of these types. */
    next(types, timeoutMs) {
      const index = queue.findIndex(message => types.includes(message.t));
      if (index >= 0) return Promise.resolve(queue.splice(index, 1)[0]);
      if (closed) return Promise.reject(new Error('Lost the connection to the relay'));
      return new Promise((resolve, reject) => {
        const waiter = { types, resolve, reject };
        waiting.push(waiter);
        if (timeoutMs) setTimeout(() => {
          const at = waiting.indexOf(waiter);
          if (at >= 0) waiting.splice(at, 1), reject(new Error('timeout'));
        }, timeoutMs);
      });
    },
    close() { socket.close(); }
  };
}
