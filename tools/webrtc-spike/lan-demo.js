const token = new URL(location.href).searchParams.get('token');
const video = document.querySelector('#video');
const status = document.querySelector('#status');
const button = document.querySelector('#connect');
const endpoint = (path) => `${path}?token=${encodeURIComponent(token)}`;
const log = (message) => { status.textContent += `\n${message}`; };

button.addEventListener('click', async () => {
  button.disabled = true;
  status.textContent = `RTCPeerConnection: ${typeof RTCPeerConnection}; secure context: ${isSecureContext}`;
  if (typeof RTCPeerConnection !== 'function') return log('This browser does not expose RTCPeerConnection on this page.');
  const peer = new RTCPeerConnection({ iceServers: [] });
  peer.onconnectionstatechange = () => log(`Connection: ${peer.connectionState}`);
  peer.ontrack = async (event) => {
    video.srcObject = event.streams[0] ?? new MediaStream([event.track]);
    log(`Received ${event.track.kind} track`);
    try { await video.play(); } catch (error) { log(`Play: ${error.message}`); }
  };
  try {
    let offer;
    for (let i = 0; i < 100; i++) {
      const response = await fetch(endpoint('/offer'), { cache: 'no-store' });
      if (response.status === 200) { offer = (await response.json()).sdp; break; }
      await new Promise(resolve => setTimeout(resolve, 250));
    }
    if (!offer) throw new Error('No Mac offer within 25 seconds');
    await peer.setRemoteDescription({ type: 'offer', sdp: offer });
    await peer.setLocalDescription(await peer.createAnswer());
    if (peer.iceGatheringState !== 'complete') {
      await new Promise((resolve, reject) => {
        const timeout = setTimeout(() => reject(new Error('ICE gathering timed out')), 15000);
        peer.onicegatheringstatechange = () => {
          if (peer.iceGatheringState === 'complete') { clearTimeout(timeout); resolve(); }
        };
      });
    }
    const response = await fetch(endpoint('/answer'), {
      method: 'POST', headers: { 'content-type': 'application/json' },
      body: JSON.stringify({ sdp: peer.localDescription.sdp })
    });
    if (!response.ok) throw new Error(`Answer rejected: ${response.status}`);
    log('Answer sent; waiting for video');
    const statsTimer = setInterval(async () => {
      if (peer.connectionState === 'closed' || peer.connectionState === 'failed') {
        clearInterval(statsTimer);
        return;
      }
      const reports = await peer.getStats();
      for (const report of reports.values()) {
        if (report.type === 'inbound-rtp' && report.kind === 'video') {
          const summary = `Video packets: ${report.packetsReceived ?? 0}; decoded frames: ${report.framesDecoded ?? 0}`;
          const line = status.textContent.split('\n').filter(value => !value.startsWith('Video packets:'));
          status.textContent = [...line, summary].join('\n');
        }
      }
    }, 2000);
  } catch (error) {
    log(`Error: ${error.message}`);
    peer.close();
    button.disabled = false;
  }
});
