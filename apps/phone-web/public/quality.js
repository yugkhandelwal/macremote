// Automatic picture quality: full Retina pixels while the network keeps up, a quarter as many when it doesn't.
// Judged once a second from what actually arrived. It drops quickly, returns slowly, and waits longer each time
// coming back didn't last, so the picture doesn't keep flipping on a borderline network.

const BAD_SECONDS = 3;       // this many bad seconds out of the last WINDOW means Fast
const WINDOW = 5;
const GOOD_SECONDS = 20;     // this many good ones in a row means Sharp again
const MAX_GOOD_SECONDS = 160;
const LOSS = 0.03;
const SLOWER_MS = 80;        // a round trip this much above the best one seen means a queue is building up
const RELAPSE_SECONDS = 30;  // dropping again this soon after coming back doubles the wait

export function createAutoQuality() {
  let sharp = true;
  let recent = [];
  let good = 0;
  let needed = GOOD_SECONDS;
  let sinceSharp = Infinity;
  let best = Infinity;

  return {
    get sharp() { return sharp; },
    /** Takes one second's numbers: `lost` (0–1), `rttMs`, and `frozenMs`. Returns true when the quality changed. */
    judge({ lost, rttMs, frozenMs }) {
      if (rttMs > 0) best = Math.min(best, rttMs);
      const bad = lost > LOSS || frozenMs > 200 || rttMs > best + SLOWER_MS;
      recent = [...recent, bad].slice(-WINDOW);
      good = bad ? 0 : good + 1;
      sinceSharp++;
      if (sharp && recent.filter(Boolean).length >= BAD_SECONDS) {
        needed = sinceSharp <= RELAPSE_SECONDS ? Math.min(MAX_GOOD_SECONDS, needed * 2) : GOOD_SECONDS;
        sharp = false;
      } else if (!sharp && good >= needed) {
        sharp = true;
        sinceSharp = 0;
      } else return false;
      recent = [];
      good = 0;
      return true;
    }
  };
}

// Sharp sends about 3.3 million pixels: more than a phone has, and few enough for the Mac to encode without falling
// behind. Zoomed in, or on a large screen, that would look soft, so then every pixel comes.
const FULL_ABOVE = 3.7e6;
const FULL_BELOW = 3.3e6;
const ZOOMED_IN_MS = 250;
const ZOOMED_OUT_MS = 1500;  // zooming out and in again doesn't change the stream twice

/** `needed()` is how many pixels the whole picture would cover at its size on this screen. `onChange` runs when
    `full` changes, once the size has settled. */
export function createDetail({ needed, onChange }) {
  let full = false;
  let timer = null;
  const wanted = () => needed() > (full ? FULL_BELOW : FULL_ABOVE);
  return {
    get full() { return full; },
    /** The picture's size on this screen may have changed. */
    look() {
      if (wanted() === full) {
        clearTimeout(timer);
        timer = null;
      } else {
        timer ??= setTimeout(() => {
          timer = null;
          if (wanted() === full) return;
          full = !full;
          onChange();
        }, full ? ZOOMED_OUT_MS : ZOOMED_IN_MS);
      }
    }
  };
}

/** What to ask the Mac for: `fast`, `sharp`, or `full` for every pixel. `choice` is what the person picked. */
export function pictureDetail(choice, { autoSharp, zoomedIn }) {
  if (choice === 'full') return 'full';
  const sharp = choice === 'auto' ? autoSharp : choice === 'sharp';
  return !sharp ? 'fast' : zoomedIn ? 'full' : 'sharp';
}

const parsed = address => {
  const plain = String(address ?? '').replace(/^\[|\]$/g, '').toLowerCase();
  return { plain, six: plain.includes(':') };
};
/** True for a Mac's address on a home or office network, or one that shares this phone's IPv6 network. */
export function isLocalRoute(mac, phone) {
  const direct = ['host', 'prflx'];
  if (!direct.includes(mac?.candidateType) || !direct.includes(phone?.candidateType)) return false;
  const { plain, six } = parsed(mac.address);
  if (/^(10|127)\.|^192\.168\.|^169\.254\.|^172\.(1[6-9]|2\d|3[01])\./.test(plain) || (six && /^(f[cd]|fe[89ab])/.test(plain))) return true;
  return mac.candidateType === 'host' && phone.candidateType === 'host';
}
