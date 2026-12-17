// Motion that follows a finger. Anything opened by a tap uses the plain curves in viewer.css; this is for the moment a
// finger lets go, when the movement has to carry on at the finger's own speed and can be caught again.

const STIFFNESS = 21; // per second: settles in about a third of a second
const REST_PX = 0.5;
const RECENT_MS = 90;

const calm = globalThis.matchMedia?.('(prefers-reduced-motion: reduce)') ?? { matches: false };

/** How far from its goal something is after `t` seconds, having started `x` away at `v` per second. No bounce. */
export function settle(x, v, t, stiffness = STIFFNESS) {
  return (x + (v + stiffness * x) * t) * Math.exp(-stiffness * t);
}

/** Moves a value to a goal. `stop` leaves it where it is, ready for a finger. */
export function createSpring(get, set) {
  let frame = null;
  const spring = {
    get moving() { return frame !== null; },
    stop() {
      if (frame !== null) cancelAnimationFrame(frame);
      frame = null;
    },
    /** `stiffness` is how hard it pulls; `rest` how near counts as there. */
    to(goal, speed = 0, done = () => {}, { stiffness = STIFFNESS, rest = REST_PX } = {}) {
      spring.stop();
      const from = get() - goal;
      const start = performance.now();
      const step = now => {
        const left = settle(from, speed, Math.max(0, now - start) / 1000, stiffness);
        // Fast enough to pass the goal: stop there instead of swinging back.
        if (calm.matches || (now > start && Math.abs(left) < rest) || left * from < 0) {
          frame = null;
          set(goal);
          return done();
        }
        set(goal + left);
        frame = requestAnimationFrame(step);
      };
      if (calm.matches || !from) step(start);
      else frame = requestAnimationFrame(step);
    }
  };
  return spring;
}

/** A finger's speed in pixels per second, from its last moments. Zero if it rested before lifting. */
export function createSpeed() {
  let samples = [];
  return {
    add(position, time = performance.now()) {
      samples = [...samples.filter(sample => time - sample.time < RECENT_MS), { position, time }];
    },
    at(time = performance.now()) {
      const [first] = samples;
      const last = samples.at(-1);
      if (samples.length < 2 || time - last.time > RECENT_MS / 2) return 0;
      return (last.position - first.position) / Math.max(8, last.time - first.time) * 1000;
    }
  };
}

/** Pulling past an end: follows less and less, never further than `limit`. */
export function resist(distance, limit) {
  return Math.sign(distance) * limit * (1 - Math.exp(-Math.abs(distance) / limit));
}
