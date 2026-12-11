const rtcStatus = document.querySelector('#webrtc-status');
const signalStatus = document.querySelector('#signaling-status');
const detail = document.querySelector('#detail');
const checkButton = document.querySelector('#check-signal');

rtcStatus.textContent = typeof RTCPeerConnection === 'function' ? 'Available' : 'Unavailable';

checkButton.addEventListener('click', () => {
  signalStatus.textContent = 'Checking…';
  detail.textContent = 'Connecting to the local-only Phase 0 service.';
  const socket = new WebSocket('ws://127.0.0.1:8787/ws');
  const timeout = setTimeout(() => socket.close(), 3000);
  socket.addEventListener('open', () => socket.send(JSON.stringify({ version: 0, type: 'hello', requestId: crypto.randomUUID(), payload: {} })));
  socket.addEventListener('message', (event) => {
    clearTimeout(timeout);
    try {
      const message = JSON.parse(event.data);
      signalStatus.textContent = message.type === 'hello-ack' ? 'Connected' : 'Unexpected reply';
      detail.textContent = 'The local signaling handshake works. Pairing and streaming are not implemented.';
    } catch {
      signalStatus.textContent = 'Invalid reply';
    }
    socket.close();
  });
  socket.addEventListener('error', () => {
    clearTimeout(timeout);
    signalStatus.textContent = 'Unavailable';
    detail.textContent = 'Start the local signaling service from the repository README.';
  });
});
