import { createControls } from '/input.js';
import {
  deviceId, forgetPairing, fromBase64url, hmac, loadPairing, parsePairingLink, phoneKey, randomNonce, savePairing, signed, verify
} from '/identity.js';
import { openRoom } from '/relay.js';
import { scanPairingCode } from '/scan.js';

const ICE_SERVERS = [{ urls: 'stun:stun.cloudflare.com:3478' }];
const video = document.querySelector('#video');
const panel = document.querySelector('#panel');
const status = document.querySelector('#status');
const button = document.querySelector('#connect');
const scanButton = document.querySelector('#scan');
const statsLine = document.querySelector('#stats');
const qualityButton = document.querySelector('#quality');
const wait = ms => new Promise(resolve => setTimeout(resolve, ms));

let peer = null;
let room = null;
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
  onMode: (control, why) => {
    viewOnly = !control;
    viewOnlyReason = why === 'accessibility' ? 'View only until you allow MacRemote in Accessibility on your Mac · ' : 'View only · ';
  }
});

/** An error the user has to act on; the page stops retrying. */
class Stop extends Error {}

/** Shows a message. `offerScan` adds the Scan Pairing Code button, for any time the phone isn't connected. */
function show(message, offerScan = false) {
  panel.hidden = false;
  statsLine.hidden = true;
  status.textContent = message;
  scanButton.hidden = !offerScan;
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
      controls.attach(channel);
      inputChannel = channel;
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
    current.next(['ended']).then(() => { ended = true; }, () => {});
    await watch(connection, current, () => ended);
  } finally {
    controls.detach();
    inputChannel = null;
    qualityButton.hidden = true;
    connection?.close();
    if (peer === connection) peer = null;
    current.send({ t: 'bye' });
    current.close();
  }
}

async function watch(connection, current, ended) {
  let last = null;
  let notConnected = 0;
  for (let second = 1; ; second++) {
    await wait(1000);
    if (ended() || ['failed', 'closed'].includes(connection.connectionState)) return;
    if (connection.connectionState !== 'connected') {
      if (second > 3) show('Reconnecting…');
      if (++notConnected > 20) return;
      continue;
    }
    notConnected = 0;
    const reports = [...(await connection.getStats()).values()];
    const inbound = reports.find(report => report.type === 'inbound-rtp' && report.kind === 'video');
    const pairReport = reports.find(report => report.type === 'candidate-pair' && report.nominated && report.state === 'succeeded');
    if (!inbound?.framesDecoded) continue;
    panel.hidden = true;
    statsLine.hidden = false;
    qualityButton.hidden = false;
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
      statsLine.textContent = `${viewOnly ? viewOnlyReason : ''}${stats.width} × ${stats.height} · ${stats.fps} fps · ${(stats.kbps / 1000).toFixed(1)} Mbps`;
      if (second % 5 === 0) current.send({ t: 'stats', ...stats });
    }
    last = inbound;
  }
}

async function main() {
  button.hidden = true;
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
    try {
      await session(pairing);
    } catch (error) {
      if (error instanceof Stop) {
        show(error.message, true);
        button.textContent = 'Try Again';
        button.hidden = false;
        return;
      }
      show('Can\'t reach your Mac. Trying again…', true);
    }
    await wait(2000);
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
