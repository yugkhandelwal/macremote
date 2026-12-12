import { createControls } from '/input.js';
import {
  deviceId, forgetPairing, fromBase64url, hmac, loadPairing, parsePairingLink, phoneKey, randomNonce, savePairing, signed, verify
} from '/identity.js';
import { openRoom } from '/relay.js';
import { scanPairingCode } from '/scan.js';
import { createFiles } from '/files.js';

const ICE_SERVERS = [{ urls: 'stun:stun.cloudflare.com:3478' }];
const video = document.querySelector('#video');
const panel = document.querySelector('#panel');
const status = document.querySelector('#status');
const button = document.querySelector('#connect');
const scanButton = document.querySelector('#scan');
const installTip = document.querySelector('#install-tip');
const statsLine = document.querySelector('#stats');
const qualityButton = document.querySelector('#quality');
const topbar = document.querySelector('#topbar');
const copyButton = document.querySelector('#copy');
const pasteButton = document.querySelector('#paste');
const zoomReset = document.querySelector('#zoom-reset');
const toastLine = document.querySelector('#toast');
const files = createFiles({ toast: message => toast(message) });
const wait = ms => new Promise(resolve => setTimeout(resolve, ms));

let peer = null;
let room = null;
/** Set by the Disconnect button: stop reconnecting until the person taps Connect. */
let stopped = false;
/** Set when the network changes or the app comes back to the screen: reconnect now if the video is down. */
let nudged = false;
let connectedAt = 0;
/** Set when the app returns to the screen, so time spent in the background isn't taken for a frozen picture. */
let stallReset = false;
/** The Mac's owner clicked Disconnect: don't reconnect by ourselves. */
let endedByMac = false;
let endReason = null;
let viewOnly = false;
let viewOnlyReason = 'View only · ';
let inputChannel = null;
// Sharp sends the Mac's full Retina pixels; Fast sends a quarter as many, for less delay on slow networks.
let quality = localStorage.getItem('quality') === 'fast' ? 'fast' : 'sharp';

function showQuality() {
  const label = quality === 'sharp' ? 'Sharp' : 'Fast';
  qualityButton.textContent = label;
  qualityButton.setAttribute('aria-label', `Picture: ${label}. Tap for ${quality === 'sharp' ? 'Fast' : 'Sharp'}`);
}

function sendQuality() {
  if (inputChannel?.readyState === 'open') inputChannel.send(JSON.stringify({ t: 'quality', v: quality }));
}

qualityButton.addEventListener('click', () => {
  quality = quality === 'sharp' ? 'fast' : 'sharp';
  localStorage.setItem('quality', quality);
  showQuality();
  sendQuality();
});
showQuality();
const controls = createControls({
  video,
  toolbar: document.querySelector('#toolbar'),
  keyboardInput: document.querySelector('#keyboard-input'),
  modeButton: document.querySelector('#mode'),
  onZoom: scale => { zoomReset.hidden = scale === 1; },
  onMode: (control, why) => {
    viewOnly = !control;
    copyButton.hidden = pasteButton.hidden = !control;
    viewOnlyReason = why === 'accessibility' ? 'View only until you allow MacRemote in Accessibility on your Mac · ' : 'View only · ';
  }
});

zoomReset.addEventListener('click', () => controls.resetZoom());

let toastTimer = null;
function toast(message) {
  toastLine.textContent = message;
  toastLine.hidden = false;
  clearTimeout(toastTimer);
  toastTimer = setTimeout(() => { toastLine.hidden = true; }, 2500);
}

// The top bar fades while unused so it covers less of the Mac's screen.
let idleTimer = null;
function wakeTopbar() {
  topbar.classList.remove('idle');
  clearTimeout(idleTimer);
  idleTimer = setTimeout(() => topbar.classList.add('idle'), 3000);
}
topbar.addEventListener('pointerdown', wakeTopbar);

// Clipboard: explicit taps only, because browsers allow clipboard access just after a tap.
let clipboardRequests = new Map();
let nextClipboardId = 1;

function onChannelMessage({ data }) {
  let message;
  try { message = JSON.parse(data); } catch { return; }
  if (message.t === 'clip' && clipboardRequests.has(message.id)) {
    clipboardRequests.get(message.id)(message);
    clipboardRequests.delete(message.id);
  }
}

/** An error message from the Mac, safe to show as is. */
class MacSays extends Error {}

/** Asks the Mac for its clipboard text. With `copyFirst`, the Mac presses ⌘C first, copying what's selected. */
function macClipboard(copyFirst = false) {
  return new Promise((resolve, reject) => {
    if (inputChannel?.readyState !== 'open') return reject(new MacSays('Not connected'));
    const id = nextClipboardId++;
    clipboardRequests.set(id, message => typeof message.s === 'string'
      ? resolve(message) : reject(new MacSays(message.error ?? 'The Mac clipboard has no text')));
    inputChannel.send(JSON.stringify({ t: 'clip-get', id, copy: copyFirst }));
    setTimeout(() => clipboardRequests.delete(id) && reject(new MacSays('Your Mac did not answer')), 5000);
  });
}

copyButton.addEventListener('click', async () => {
  wakeTopbar();
  // One tap: the Mac copies its current selection, then the text comes to this phone.
  const reply = macClipboard(true);
  try {
    // Safari keeps the tap's permission only if the write starts now, with the text arriving later.
    if (window.ClipboardItem && navigator.clipboard?.write) {
      await navigator.clipboard.write([new ClipboardItem({
        'text/plain': reply.then(message => new Blob([message.s], { type: 'text/plain' }))
      })]);
    } else {
      await navigator.clipboard.writeText((await reply).s);
    }
    toast((await reply).truncated ? 'Copied the first 32,000 characters from your Mac' : 'Copied from your Mac');
  } catch (error) {
    const fromMac = await reply.then(() => null, macError => macError);
    toast(fromMac instanceof MacSays ? fromMac.message : 'Could not copy to this phone');
  }
});

pasteButton.addEventListener('click', async () => {
  wakeTopbar();
  let text;
  try {
    text = await navigator.clipboard.readText();
  } catch {
    toast('Tap Paste when your phone asks, to send its clipboard');
    return;
  }
  if (!text) return toast('Your phone\'s clipboard has no text');
  if (inputChannel?.readyState !== 'open') return toast('Not connected');
  inputChannel.send(JSON.stringify({ t: 'clip-set', s: text.slice(0, 32000), paste: true }));
  toast(text.length > 32000 ? 'Pasted the first 32,000 characters on your Mac' : 'Pasted on your Mac');
});

document.querySelector('#disconnect').addEventListener('click', () => {
  stopped = true;
  peer?.close();
  room?.close();
});

// After a network change or a return to the screen, don't wait for timeouts to notice the video is down.
function nudge() {
  if (!stopped && peer?.connectionState !== 'connected') nudged = true;
}
addEventListener('online', nudge);
navigator.connection?.addEventListener?.('change', nudge);
document.addEventListener('visibilitychange', () => {
  if (document.visibilityState !== 'visible') return;
  stallReset = true;
  reloadIfUpdated();
  nudge();
});

// iPhone resumes a Home Screen app or Safari tab without reloading it, so an open page could stay on an old
// version for days. Check on returning to the screen, and every few minutes while not connected.
async function deployedVersion() {
  try {
    return (await (await fetch('/version', { cache: 'no-store' })).json()).version;
  } catch {
    return null;
  }
}
const loadedVersion = deployedVersion();
async function reloadIfUpdated() {
  const [loaded, now] = await Promise.all([loadedVersion, deployedVersion()]);
  if (loaded && now && loaded !== now) location.reload();
}
setInterval(() => { if (!panel.hidden) reloadIfUpdated(); }, 5 * 60 * 1000);

/** An error the user has to act on; the page stops retrying. */
class Stop extends Error {}

/** Shows a message. `offerScan` adds the Scan Pairing Code button, for any time the phone isn't connected. */
function show(message, offerScan = false) {
  panel.hidden = false;
  statsLine.hidden = true;
  topbar.hidden = true;
  status.textContent = message;
  scanButton.hidden = !offerScan;
  // In Safari (not the Home Screen app) on iPhone, suggest installing before pairing.
  installTip.hidden = !(offerScan && navigator.standalone === false);
}

scanButton.addEventListener('click', async () => {
  try {
    const link = await scanPairingCode({
      overlay: document.querySelector('#scanner'), camera: document.querySelector('#camera'),
      hint: document.querySelector('#scan-hint'), cancel: document.querySelector('#scan-cancel')
    });
    if (!link) return;
    // Start over with the scanned link, ending any connection attempt in progress.
    history.replaceState(null, '', location.pathname + link);
    location.reload();
  } catch (error) {
    show(error.name === 'NotAllowedError'
      ? 'Camera access was blocked. Allow the camera for this site in Settings, then try again.'
      : `Can't scan: ${error.message}.`, true);
  }
});

function deviceName() {
  return /iPhone|iPad|Android/.exec(navigator.userAgent)?.[0] ?? 'Phone';
}

async function waitForMac(current) {
  await current.opened;
  const first = await current.next(['mac-online', 'mac-offline'], 10000);
  if (first.t === 'mac-offline') {
    show('Waiting for your Mac. Open MacRemote and turn on remote access.', true);
    await current.next(['mac-online']);
  }
}

async function pair(link) {
  if (!crypto.subtle) throw new Stop('Open the pairing link over HTTPS.');
  show('Pairing with your Mac…');
  const key = await phoneKey();
  const current = room = openRoom(link.macId);
  try {
    await waitForMac(current);
    current.send({
      t: 'pair-request', pub: key.publicKey, name: deviceName(),
      proof: await hmac(link.secret, signed.pairProof(link.macId, key.publicKey))
    });
    show('Confirm the pairing on your Mac.');
    const reply = await current.next(['pair-ok', 'pair-denied'], 180000);
    if (reply.t === 'pair-denied') {
      throw new Stop(reply.reason === 'refused'
        ? 'Your Mac did not pair with this phone.'
        : 'This pairing code has expired or was already used. Click Pair a Phone on your Mac for a new one.');
    }
    const macKey = reply.macPub;
    if (await deviceId(fromBase64url(macKey)) !== link.macId ||
        !await verify(macKey, signed.paired(link.macId, key.publicKey), reply.sig)) {
      throw new Stop('That reply did not come from your Mac. Try pairing again.');
    }
    await savePairing({ macId: link.macId, macKey, pairedAt: Date.now() });
  } finally {
    current.close();
  }
}

async function session(pairing) {
  const key = await phoneKey();
  const current = room = openRoom(pairing.macId);
  let connection = null;
  try {
    await waitForMac(current);
    show('Connecting…');
    const phoneNonce = randomNonce();
    current.send({ t: 'hello', pub: key.publicKey, nonce: phoneNonce });
    const offer = await current.next(['offer', 'denied', 'busy'], 30000);
    if (offer.t === 'denied') {
      await forgetPairing();
      throw new Stop('This phone is no longer paired with your Mac. Pair it again from MacRemote on the Mac.');
    }
    if (offer.t === 'busy') {
      show('Another phone is using your Mac. Waiting…');
      await wait(5000);
      return;
    }
    if (!await verify(pairing.macKey, signed.offer(pairing.macId, phoneNonce, offer.nonce, offer.sdp), offer.sig)) {
      throw new Stop('The connection details were not signed by your Mac, so this phone refused them.');
    }

    viewOnly = false;
    connection = peer = new RTCPeerConnection({ iceServers: ICE_SERVERS });
    connection.ondatachannel = ({ channel }) => {
      if (channel.label === 'files') return files.attach(channel);
      controls.attach(channel);
      inputChannel = channel;
      channel.addEventListener('message', onChannelMessage);
      if (channel.readyState === 'open') sendQuality();
      else channel.addEventListener('open', sendQuality);
    };
    connection.ontrack = ({ track, receiver }) => {
      if ('jitterBufferTarget' in receiver) receiver.jitterBufferTarget = 0;
      video.srcObject = new MediaStream([track]);
      video.play().catch(() => {
        show('Tap to start the video.');
        button.textContent = 'Start Video';
        button.hidden = false;
      });
    };
    await connection.setRemoteDescription({ type: 'offer', sdp: offer.sdp });
    await connection.setLocalDescription(await connection.createAnswer());
    for (let i = 0; i < 50 && connection.iceGatheringState !== 'complete'; i++) await wait(100);
    const sdp = connection.localDescription.sdp;
    current.send({ t: 'answer', sdp, sig: await key.sign(signed.answer(pairing.macId, offer.nonce, phoneNonce, sdp)) });
    show('Starting video…');
    let ended = false;
    current.next(['ended']).then(message => { ended = true; endReason = message.reason; }, () => {});
    await watch(connection, current, () => ended);
    if (ended) endedByMac = true;
  } finally {
    controls.detach();
    files.detach();
    inputChannel = null;
    clipboardRequests = new Map();
    connection?.close();
    if (peer === connection) peer = null;
    current.send({ t: 'bye' });
    current.close();
  }
}

async function watch(connection, current, ended) {
  let last = null;
  let notConnected = 0;
  let wasConnected = false;
  let stalledFor = 0;
  nudged = false;
  stallReset = false;
  for (let tick = 1; ; tick++) {
    await wait(500);
    if (stopped || ended() || ['failed', 'closed'].includes(connection.connectionState)) return;
    if (connection.connectionState !== 'connected') {
      // Once the video has played, a drop of 4 seconds (or a network change) means starting over is faster
      // than waiting: the Mac accepts the same phone again straight away.
      notConnected += 0.5;
      if (wasConnected && notConnected >= 1.5) show('Reconnecting…');
      if (nudged || notConnected >= (wasConnected ? 4 : 15)) return;
      continue;
    }
    notConnected = 0;
    if (!wasConnected) connectedAt = Date.now();
    wasConnected = true;
    if (tick % 2) continue;
    const second = tick / 2;
    const reports = [...(await connection.getStats()).values()];
    const inbound = reports.find(report => report.type === 'inbound-rtp' && report.kind === 'video');
    const pairReport = reports.find(report => report.type === 'candidate-pair' && report.nominated && report.state === 'succeeded');
    if (!inbound?.framesDecoded) continue;
    // The Mac sends at least five frames a second, even when the screen is still. No new frame for
    // 3 seconds means the connection is gone, even if WebRTC hasn't noticed yet.
    if (stallReset) stallReset = false, stalledFor = 0;
    else if (last && inbound.framesDecoded === last.framesDecoded) stalledFor += 1;
    else stalledFor = 0;
    if (stalledFor >= 3) return;
    if (!panel.hidden) wakeTopbar();
    panel.hidden = true;
    statsLine.hidden = false;
    topbar.hidden = false;
    if (last) {
      const seconds = (inbound.timestamp - last.timestamp) / 1000;
      const perFrame = (total, count) => {
        const frames = (inbound[count] ?? 0) - (last[count] ?? 0);
        return frames > 0 ? Math.round(((inbound[total] ?? 0) - (last[total] ?? 0)) / frames * 1000) : 0;
      };
      const candidate = id => reports.find(report => report.id === id)?.candidateType ?? '?';
      const stats = {
        fps: Math.round((inbound.framesDecoded - last.framesDecoded) / seconds),
        width: inbound.frameWidth ?? video.videoWidth, height: inbound.frameHeight ?? video.videoHeight,
        decoded: inbound.framesDecoded, dropped: inbound.framesDropped ?? 0, lost: inbound.packetsLost ?? 0,
        kbps: Math.round((inbound.bytesReceived - last.bytesReceived) * 8 / 1000 / seconds),
        rttMs: Math.round((pairReport?.currentRoundTripTime ?? 0) * 1000),
        bufferMs: perFrame('jitterBufferDelay', 'jitterBufferEmittedCount'),
        decodeMs: perFrame('totalDecodeTime', 'framesDecoded'),
        processMs: perFrame('totalProcessingDelay', 'framesDecoded'),
        route: pairReport ? `${candidate(pairReport.localCandidateId)}-${candidate(pairReport.remoteCandidateId)}` : '?'
      };
      const elapsed = Math.floor((Date.now() - connectedAt) / 1000);
      const clock = `${Math.floor(elapsed / 60)}:${String(elapsed % 60).padStart(2, '0')}`;
      statsLine.textContent = `${viewOnly ? viewOnlyReason : ''}${clock} · ${stats.width} × ${stats.height} · ${stats.fps} fps · ${(stats.kbps / 1000).toFixed(1)} Mbps`;
      if (second % 5 === 0) current.send({ t: 'stats', ...stats, ...controls.inputStats() });
    }
    last = inbound;
  }
}

async function main() {
  button.hidden = true;
  stopped = false;
  endedByMac = false;
  endReason = null;
  const link = parsePairingLink(location.hash);
  if (link) {
    try {
      await pair(link);
      history.replaceState(null, '', location.pathname);
    } catch (error) {
      history.replaceState(null, '', location.pathname);
      show(error instanceof Stop ? error.message : `Pairing failed: ${error.message}. Click Pair a Phone on your Mac to try again.`, true);
      return;
    }
  }
  const pairing = await loadPairing();
  if (!pairing) {
    show('Open MacRemote on your Mac, click Pair a Phone, then scan the code.', true);
    return;
  }
  for (;;) {
    let failed = false;
    try {
      await session(pairing);
    } catch (error) {
      failed = true;
      if (error instanceof Stop) {
        show(error.message, true);
        button.textContent = 'Try Again';
        button.hidden = false;
        return;
      }
      if (!stopped) show('Can\'t reach your Mac. Trying again…', true);
    }
    if (stopped || endedByMac) {
      files.close();
      show(!endedByMac ? 'Disconnected.'
        : endReason === 'idle' ? 'Your Mac ended the session after 30 minutes without use.' : 'Your Mac ended the session.');
      button.textContent = 'Connect';
      button.hidden = false;
      return;
    }
    await wait(failed ? 1500 : 300);
  }
}

button.addEventListener('click', () => {
  if (button.textContent === 'Start Video') {
    video.play().then(() => { button.hidden = true; panel.hidden = true; }, () => {});
    return;
  }
  main();
});

addEventListener('pagehide', () => {
  peer?.close();
  room?.send({ t: 'bye' });
});

main();
