// This phone's signing key and its pairing with one Mac, kept in the browser's IndexedDB.
// The private key is created non-extractable: scripts can use it but never read it.
// The strings signed here must match apps/mac-agent/MacRemote/MacRemote/Identity.swift.

const encoder = new TextEncoder();
const ECDSA = { name: 'ECDSA', namedCurve: 'P-256' };

export const signed = {
  pairProof: (macId, phoneKey) => `macremote-pair\n${macId}\n${phoneKey}`,
  paired: (macId, phoneKey) => `macremote-paired\n${macId}\n${phoneKey}`,
  pairCode: (macId, phoneKey) => `macremote-code\n${macId}\n${phoneKey}`,
  hello: (macId, phoneKey, nonce, time) => `macremote-hello\n${macId}\n${phoneKey}\n${nonce}\n${time}`,
  offer: (macId, phoneNonce, macNonce, sdp) => `macremote-offer\n${macId}\n${phoneNonce}\n${macNonce}\n${sdp}`,
  offerWithIce: (macId, phoneNonce, macNonce, ice, sdp) => `macremote-offer-ice\n${macId}\n${phoneNonce}\n${macNonce}\n${ice}\n${sdp}`,
  answer: (macId, macNonce, phoneNonce, sdp) => `macremote-answer\n${macId}\n${macNonce}\n${phoneNonce}\n${sdp}`
};

export function base64url(bytes) {
  let binary = '';
  for (const byte of bytes) binary += String.fromCharCode(byte);
  return btoa(binary).replaceAll('+', '-').replaceAll('/', '_').replace(/=+$/, '');
}

export function fromBase64url(text) {
  if (typeof text !== 'string' || !/^[A-Za-z0-9_-]*$/.test(text)) throw new Error('Invalid base64url');
  return Uint8Array.from(atob(text.replaceAll('-', '+').replaceAll('_', '/')), character => character.charCodeAt(0));
}

export function randomNonce() {
  return base64url(crypto.getRandomValues(new Uint8Array(18)));
}

export async function deviceId(publicKey) {
  return base64url(new Uint8Array(await crypto.subtle.digest('SHA-256', publicKey))).slice(0, 22);
}

/** Reads `#pair=<macId>.<secret>` from a pairing link. */
export function parsePairingLink(hash) {
  const match = /^#pair=([A-Za-z0-9_-]{22})\.([A-Za-z0-9_-]{22})$/.exec(hash);
  return match && { macId: match[1], secret: fromBase64url(match[2]) };
}

async function hmacBytes(secret, text) {
  const key = await crypto.subtle.importKey('raw', secret, { name: 'HMAC', hash: 'SHA-256' }, false, ['sign']);
  return new Uint8Array(await crypto.subtle.sign('HMAC', key, encoder.encode(text)));
}

export async function hmac(secret, text) {
  return base64url(await hmacBytes(secret, text));
}

/** The six digits the phone and the Mac both show while pairing. Must match DeviceKey.pairCode on the Mac. */
export async function pairCode(secret, macId, phoneKey) {
  const bytes = await hmacBytes(secret, signed.pairCode(macId, phoneKey));
  const number = new DataView(bytes.buffer).getUint32(0) % 1_000_000;
  return String(number).padStart(6, '0');
}

export async function verify(publicKey, text, signature) {
  try {
    const key = await crypto.subtle.importKey('raw', fromBase64url(publicKey), ECDSA, false, ['verify']);
    return await crypto.subtle.verify({ name: 'ECDSA', hash: 'SHA-256' }, key, fromBase64url(signature), encoder.encode(text));
  } catch {
    return false;
  }
}

function database() {
  return new Promise((resolve, reject) => {
    const request = indexedDB.open('macremote', 1);
    request.onupgradeneeded = () => request.result.createObjectStore('state');
    request.onsuccess = () => resolve(request.result);
    request.onerror = () => reject(request.error);
  });
}

async function stored(mode, run) {
  const db = await database();
  try {
    return await new Promise((resolve, reject) => {
      const request = run(db.transaction('state', mode).objectStore('state'));
      request.onsuccess = () => resolve(request.result);
      request.onerror = () => reject(request.error);
    });
  } finally {
    db.close();
  }
}

const read = key => stored('readonly', store => store.get(key));
const write = (key, value) => stored('readwrite', store => store.put(value, key));
const remove = key => stored('readwrite', store => store.delete(key));

export async function phoneKey() {
  let keys = await read('phone-key');
  if (!keys) {
    keys = await crypto.subtle.generateKey(ECDSA, false, ['sign', 'verify']);
    await write('phone-key', keys);
  }
  const publicKey = base64url(new Uint8Array(await crypto.subtle.exportKey('raw', keys.publicKey)));
  return {
    publicKey,
    async sign(text) {
      return base64url(new Uint8Array(await crypto.subtle.sign({ name: 'ECDSA', hash: 'SHA-256' }, keys.privateKey, encoder.encode(text))));
    }
  };
}

/** The key that lets a Mac notify this phone. One for the phone, since a browser ties its notifications to one key. */
export async function pushKey() {
  let key = await read('push-key');
  if (!key) {
    const pair = await crypto.subtle.generateKey(ECDSA, true, ['sign', 'verify']);
    const { d } = await crypto.subtle.exportKey('jwk', pair.privateKey);
    key = { publicKey: new Uint8Array(await crypto.subtle.exportKey('raw', pair.publicKey)), privateKey: d };
    await write('push-key', key);
  }
  return key;
}

// `pairing` is the Mac in use and `macs` is every paired one. Older versions of this page know only the first.

export const loadPairing = () => read('pairing');

export async function loadMacs() {
  const [macs, current] = [await read('macs') ?? [], await loadPairing()];
  return current && !macs.some(mac => mac.macId === current.macId) ? [...macs, current] : macs;
}

/** Adds this Mac, or updates it, and makes it the one in use. */
export async function savePairing(pairing) {
  const macs = await loadMacs();
  const at = macs.findIndex(mac => mac.macId === pairing.macId);
  if (at < 0) macs.push(pairing);
  else macs[at] = { ...macs[at], ...pairing };
  await write('macs', macs);
  await write('pairing', pairing);
}

export async function forgetPairing(macId) {
  await write('macs', (await loadMacs()).filter(mac => mac.macId !== macId));
  if ((await loadPairing())?.macId === macId) await remove('pairing');
}
