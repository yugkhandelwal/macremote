import { createControls } from '/input.js';

const token = location.hash.slice(1);
const video = document.querySelector('#video');
const panel = document.querySelector('#panel');
const status = document.querySelector('#status');
const button = document.querySelector('#connect');
const statsLine = document.querySelector('#stats');
const wait = ms => new Promise(resolve => setTimeout(resolve, ms));
const viewerId = [...crypto.getRandomValues(new Uint8Array(16))].map(byte => byte.toString(16).padStart(2, '0')).join('');

let peer = null;
let viewOnly = false;
const controls = createControls({
  video,
  toolbar: document.querySelector('#toolbar'),
  keyboardInput: document.querySelector('#keyboard-input'),
  modeButton: document.querySelector('#mode'),
  onMode: control => { viewOnly = !control; }
});
let offerId = null;

class Stop extends Error {}

function show(message) {
  panel.hidden = false;
  statsLine.hidden = true;
  status.textContent = message;
}

async function api(method, path, body) {
  const response = await fetch(path, {
    method, cache: 'no-store',
    headers: { 'x-macremote-token': token, ...(body && { 'content-type': 'application/json' }) },
    body: body && JSON.stringify(body)
  });
  if (response.status === 403) throw new Stop('This link has expired. Scan the new code on your Mac.');
  return response;
}

async function getOffer() {
  for (;;) {
    const response = await api('GET', '/api/offer');
    if (response.status === 200) return response.json();
    show(response.status === 409 ? 'Another phone is already viewing. Waiting…' : 'Waiting for your Mac to start sharing…');
    await wait(1000);
  }
}

async function connectOnce() {
  show('Connecting…');
  const offer = await getOffer();
  offerId = offer.id;
  viewOnly = false;
  const current = peer = new RTCPeerConnection({ iceServers: [] });
  current.ondatachannel = ({ channel }) => controls.attach(channel);
  current.ontrack = ({ track, receiver }) => {
    if ('jitterBufferTarget' in receiver) receiver.jitterBufferTarget = 0;
    video.srcObject = new MediaStream([track]);
    video.play().catch(() => show('Tap Connect to start the video.'));
  };
  await current.setRemoteDescription({ type: 'offer', sdp: offer.sdp });
  await current.setLocalDescription(await current.createAnswer());
  for (let i = 0; i < 50 && current.iceGatheringState !== 'complete'; i++) await wait(100);
  const sent = await api('POST', '/api/answer', { id: offer.id, sdp: current.localDescription.sdp, viewerId });
  if (!sent.ok) return;

  show('Tap Allow on your Mac.');
  for (;;) {
    const { state } = await (await api('GET', `/api/decision?id=${offer.id}`)).json();
    if (state === 'accepted') break;
    if (state === 'denied') throw new Stop('The Mac did not allow this phone to view.');
    if (state === 'gone') return;
    await wait(500);
  }
  show('Starting video…');
  await watch(current);
}

async function watch(current) {
  let last = null;
  let notConnected = 0;
  for (let second = 1; ; second++) {
    await wait(1000);
    if (['failed', 'closed'].includes(current.connectionState)) return;
    if (current.connectionState !== 'connected') {
      show('Reconnecting…');
      if (++notConnected > 12) return;
      continue;
    }
    notConnected = 0;
    const reports = [...(await current.getStats()).values()];
    const inbound = reports.find(report => report.type === 'inbound-rtp' && report.kind === 'video');
    const pair = reports.find(report => report.type === 'candidate-pair' && report.nominated);
    if (!inbound?.framesDecoded) continue;
    panel.hidden = true;
    statsLine.hidden = false;
    if (last) {
      const seconds = (inbound.timestamp - last.timestamp) / 1000;
      const perFrame = (total, count) => {
        const frames = (inbound[count] ?? 0) - (last[count] ?? 0);
        return frames > 0 ? Math.round(((inbound[total] ?? 0) - (last[total] ?? 0)) / frames * 1000) : 0;
      };
      const stats = {
        fps: Math.round((inbound.framesDecoded - last.framesDecoded) / seconds),
        width: inbound.frameWidth ?? video.videoWidth, height: inbound.frameHeight ?? video.videoHeight,
        decoded: inbound.framesDecoded, dropped: inbound.framesDropped ?? 0, lost: inbound.packetsLost ?? 0,
        kbps: Math.round((inbound.bytesReceived - last.bytesReceived) * 8 / 1000 / seconds),
        rttMs: Math.round((pair?.currentRoundTripTime ?? 0) * 1000),
        bufferMs: perFrame('jitterBufferDelay', 'jitterBufferEmittedCount'),
        decodeMs: perFrame('totalDecodeTime', 'framesDecoded')
      };
      statsLine.textContent = `${viewOnly ? 'View only · ' : ''}${stats.width} × ${stats.height} · ${stats.fps} fps · ${(stats.kbps / 1000).toFixed(1)} Mbps`;
      if (second % 5 === 0) api('POST', '/api/stats', stats).catch(() => {});
    }
    last = inbound;
  }
}

button.addEventListener('click', async () => {
  button.hidden = true;
  if (!token) {
    show('Scan the code on your Mac to open MacRemote.');
    return;
  }
  for (;;) {
    try {
      await connectOnce();
      show('Reconnecting…');
    } catch (error) {
      if (error instanceof Stop) {
        show(error.message);
        button.hidden = false;
        return;
      }
      show('Can\'t reach your Mac. Trying again…');
    } finally {
      controls.detach();
      peer?.close();
      peer = null;
    }
    await wait(1500);
  }
});

addEventListener('pagehide', () => {
  if (!peer) return;
  peer.close();
  fetch('/api/leave', {
    method: 'POST', keepalive: true,
    headers: { 'x-macremote-token': token, 'content-type': 'application/json' },
    body: JSON.stringify({ id: offerId, viewerId })
  }).catch(() => {});
});
