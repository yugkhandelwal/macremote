// Plays the Mac's sound on the audio thread. Packets arrive over a channel that may lose or reorder them, so each
// goes to its own place in a one-second ring by its number; what's missing when its time comes is silence.
// The packet format is described in packages/protocol/README.md.

export const RATE = 48000;
export const FRAMES = 240;               // frames in a packet: 5 ms
const SIZE = RATE;                       // one second of room
const START = 2400;               // how far behind the newest packet playing starts
const MOST = 9600;
const LATE = 10;                         // a gap of up to this many packets is a late network, not a quiet Mac

export class SoundBuffer {
  left = new Float32Array(SIZE);
  right = new Float32Array(SIZE);
  behind = START;
  play = null;                           // the next frame to play, or null while nothing is
  end = 0;                               // one past the newest frame received

  add(buffer) {
    const view = new DataView(buffer);
    const samples = (buffer.byteLength - 4) / 2;
    // 480 samples are stereo; 240 are mono, which Fast uses.
    if (samples !== FRAMES && samples !== FRAMES * 2) return;
    const channels = samples / FRAMES;
    const start = view.getUint32(0) * FRAMES;
    if (this.play === null) {
      const gap = start - this.end;
      if (this.end && gap >= 0 && gap <= LATE * FRAMES) this.behind = Math.min(MOST, this.behind + 960);
      this.left.fill(0);
      this.right.fill(0);
      this.play = start - this.behind;
      this.end = start;
    }
    if (start < this.play) return;       // its time has passed
    for (let frame = 0; frame < FRAMES; frame++) {
      const at = (start + frame) % SIZE;
      this.left[at] = view.getInt16(4 + frame * channels * 2, true) / 32768;
      this.right[at] = view.getInt16(4 + (frame * channels + channels - 1) * 2, true) / 32768;
    }
    this.end = Math.max(this.end, start + FRAMES);
    // Too far behind, after a stall or because two clocks never quite agree: skip to where it should be.
    if (this.end - this.play > this.behind + 4800) {
      const next = this.end - this.behind;
      for (let at = Math.max(this.play, next - SIZE); at < next; at++) if (at >= 0) this.left[at % SIZE] = this.right[at % SIZE] = 0;
      this.play = next;
    }
  }

  read(left, right) {
    for (let index = 0; index < left.length; index++) {
      if (this.play === null || this.play >= this.end) {
        this.play = null;
        left[index] = right[index] = 0;
        continue;
      }
      if (this.play < 0) {
        left[index] = right[index] = 0;
      } else {
        const at = this.play % SIZE;
        left[index] = this.left[at];
        right[index] = this.right[at];
        this.left[at] = this.right[at] = 0;
      }
      this.play++;
    }
  }
}

if (globalThis.registerProcessor) {
  registerProcessor('mac-sound', class extends AudioWorkletProcessor {
    constructor() {
      super();
      this.buffer = new SoundBuffer();
      this.port.onmessage = ({ data }) => this.buffer.add(data);
    }
    process(_, [[left, right]]) {
      this.buffer.read(left, right ?? left);
      return true;
    }
  });
}
