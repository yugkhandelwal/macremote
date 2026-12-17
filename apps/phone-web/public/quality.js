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
