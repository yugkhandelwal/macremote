// Shared rules for the relay. Kept free of Cloudflare-only APIs so Node can test them.

export const MAX_MESSAGE_CHARS = 64 * 1024;
export const MAX_PHONES_PER_ROOM = 4;
export const MESSAGES_PER_MINUTE = { mac: 600, phone: 120 };
const MAC_ID = /^[A-Za-z0-9_-]{22}$/;

export function base64url(bytes) {
  let binary = '';
  for (const byte of bytes) binary += String.fromCharCode(byte);
  return btoa(binary).replaceAll('+', '-').replaceAll('/', '_').replace(/=+$/, '');
}

export function fromBase64url(text) {
  if (typeof text !== 'string' || !/^[A-Za-z0-9_-]*$/.test(text)) throw new Error('Invalid base64url');
  const binary = atob(text.replaceAll('-', '+').replaceAll('_', '/'));
  return Uint8Array.from(binary, character => character.charCodeAt(0));
}

/** A Mac's ID is the start of the SHA-256 of its public key, so only the key holder can claim it. */
export async function macIdFor(publicKey) {
  return base64url(new Uint8Array(await crypto.subtle.digest('SHA-256', publicKey))).slice(0, 22);
}

export function parseRoute(pathname) {
  const match = /^\/ws\/(mac|phone)\/([^/]+)$/.exec(pathname);
  return match && MAC_ID.test(match[2]) ? { role: match[1], macId: match[2] } : null;
}

export function challengeText(macId, nonce) {
  return `macremote-room\n${macId}\n${nonce}`;
}

/** Checks the Mac's answer to the room challenge: a signature by the key whose hash is the room ID. */
export async function verifyMacAuth(macId, nonce, message) {
  try {
    const publicKey = fromBase64url(message?.pub);
    const signature = fromBase64url(message?.sig);
    if (publicKey.length !== 65 || signature.length !== 64 || await macIdFor(publicKey) !== macId) return false;
    const key = await crypto.subtle.importKey('raw', publicKey, { name: 'ECDSA', namedCurve: 'P-256' }, false, ['verify']);
    return await crypto.subtle.verify(
      { name: 'ECDSA', hash: 'SHA-256' }, key, signature, new TextEncoder().encode(challengeText(macId, nonce))
    );
  } catch {
    return false;
  }
}

/** Counts a message against a fixed one-minute window. Returns false once the limit is passed. */
export function withinRate(meta, now = Date.now()) {
  if (now - (meta.windowStart ?? 0) >= 60_000) {
    meta.windowStart = now;
    meta.count = 0;
  }
  meta.count += 1;
  return meta.count <= MESSAGES_PER_MINUTE[meta.role];
}
