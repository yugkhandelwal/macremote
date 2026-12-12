// Scans the pairing QR code shown on the Mac with the phone's camera, inside this page.
// On iPhone a Home Screen app keeps its own storage, so pairing must happen here and not in Safari.
import { parsePairingLink } from './identity.js';

const DECODER_SCRIPT = '/vendor/jsQR.js';

/** Returns a pairing link if `text` is one for this site, otherwise null. */
export function pairingLinkFrom(text, origin = location.origin) {
  try {
    const url = new URL(text);
    return url.origin === origin && parsePairingLink(url.hash) ? url.hash : null;
  } catch {
    return null;
  }
}

export async function createDecoder() {
  if ('BarcodeDetector' in window) {
    try {
      if ((await BarcodeDetector.getSupportedFormats()).includes('qr_code')) {
        const detector = new BarcodeDetector({ formats: ['qr_code'] });
        return async canvas => (await detector.detect(canvas))[0]?.rawValue ?? null;
      }
    } catch {}
  }
  if (!window.jsQR) {
    await new Promise((resolve, reject) => {
      const script = document.createElement('script');
      script.src = DECODER_SCRIPT;
      script.onload = resolve;
      script.onerror = () => reject(new Error('Could not load the QR decoder'));
      document.head.append(script);
    });
  }
  return async canvas => {
    const image = canvas.getContext('2d', { willReadFrequently: true }).getImageData(0, 0, canvas.width, canvas.height);
    return window.jsQR(image.data, image.width, image.height, { inversionAttempts: 'dontInvert' })?.data ?? null;
  };
}

/**
 * Opens the camera until a pairing code for this site is found.
 * Resolves with its `#pair=…` hash, or null if the person cancels.
 */
export async function scanPairingCode({ overlay, camera, hint, cancel }) {
  if (!navigator.mediaDevices?.getUserMedia) throw new Error('This browser cannot use the camera here');
  const decode = await createDecoder();
  const stream = await navigator.mediaDevices.getUserMedia({
    audio: false, video: { facingMode: 'environment', width: { ideal: 1280 }, height: { ideal: 720 } }
  });
  overlay.hidden = false;
  hint.textContent = 'Point the camera at the code on your Mac.';
  camera.srcObject = stream;
  await camera.play().catch(() => {});
  const canvas = document.createElement('canvas');
  let stopped = false;
  try {
    return await new Promise(resolve => {
      cancel.onclick = () => resolve(null);
      const look = async () => {
        if (stopped) return;
        if (camera.videoWidth) {
          // Scan a centred square, scaled down: enough for a code that fills part of the view, and fast.
          const side = Math.min(camera.videoWidth, camera.videoHeight);
          canvas.width = canvas.height = Math.min(side, 640);
          canvas.getContext('2d', { willReadFrequently: true }).drawImage(
            camera, (camera.videoWidth - side) / 2, (camera.videoHeight - side) / 2, side, side, 0, 0, canvas.width, canvas.height
          );
          const text = await decode(canvas).catch(() => null);
          if (text) {
            const link = pairingLinkFrom(text);
            if (link) return resolve(link);
            hint.textContent = 'That code isn’t from MacRemote. Click Pair a Phone on your Mac and scan that code.';
          }
        }
        setTimeout(look, 150);
      };
      look();
    });
  } finally {
    stopped = true;
    cancel.onclick = null;
    for (const track of stream.getTracks()) track.stop();
    camera.srcObject = null;
    overlay.hidden = true;
  }
}
