// Questions for the Mac that have an answer, over the input channel: `ask {id, q, …}` gets one `answer {id, …}`.
// The Mac lists what it can do in its `mode` message, so a newer page never offers what an older Mac doesn't know.

const ANSWER_MS = 10000;

export function createMac() {
  let channel = null;
  let nextId = 1;
  let can = new Set();
  const waiting = new Map();
  const listeners = [];

  const tell = () => { for (const listener of listeners) listener(); };

  return {
    /** True when the Mac is connected, under this phone's control and knows how to do `ability`. */
    can: ability => can.has(ability),
    /** Runs `listener` now and whenever what the Mac can do changes. */
    onChange(listener) { listeners.push(listener); listener(); },

    attach(next) { channel = next; },
    detach() {
      channel = null;
      can = new Set();
      for (const { reject, timer } of waiting.values()) {
        clearTimeout(timer);
        reject(new Error('Connection lost'));
      }
      waiting.clear();
      tell();
    },
    offer(abilities) {
      can = new Set(Array.isArray(abilities) ? abilities : []);
      tell();
    },

    /** Resolves to the Mac's answer. Rejects with a sentence to show. `quiet` asks don't count as using the Mac. */
    ask(q, fields = {}, { timeout = ANSWER_MS } = {}) {
      return new Promise((resolve, reject) => {
        if (channel?.readyState !== 'open') return reject(new Error('Not connected'));
        const id = nextId++;
        const timer = setTimeout(() => {
          waiting.delete(id);
          reject(new Error('Your Mac didn’t answer.'));
        }, timeout);
        waiting.set(id, { resolve, reject, timer });
        channel.send(JSON.stringify({ t: 'ask', id, q, ...fields }));
      });
    },

    /** Returns true when the message was an answer. */
    handle(message) {
      if (message.t !== 'answer') return false;
      const waiter = waiting.get(message.id);
      if (!waiter) return true;
      waiting.delete(message.id);
      clearTimeout(waiter.timer);
      if (message.error) waiter.reject(new Error(message.error));
      else waiter.resolve(message);
      return true;
    }
  };
}
