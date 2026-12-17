import assert from 'node:assert/strict';
import test from 'node:test';
import { tuned } from '../public/sound.js';
import { FRAMES, SoundBuffer } from '../public/sound-worklet.js';

/** A packet whose every sample is `value`. */
function packet(number, value = 16384, channels = 2) {
  const buffer = new ArrayBuffer(4 + FRAMES * channels * 2);
  const view = new DataView(buffer);
  view.setUint32(0, number);
  for (let at = 4; at < buffer.byteLength; at += 2) view.setInt16(at, value, true);
  return buffer;
}

function read(buffer, frames) {
  const left = new Float32Array(frames);
  const right = new Float32Array(frames);
  buffer.read(left, right);
  return { left, right, heard: left.filter(Boolean).length };
}

test('sound plays in order, 50 ms behind, even when packets arrive out of order', () => {
  const sound = new SoundBuffer();
  for (const number of [100, 102, 101, 103]) sound.add(packet(number, number));
  assert.equal(read(sound, 2400).heard, 0);
  const { left } = read(sound, FRAMES * 4);
  assert.deepEqual([0, 1, 2, 3].map(index => Math.round(left[index * FRAMES + 5] * 32768)), [100, 101, 102, 103]);
});

test('a lost packet is 5 ms of silence, not a repeat of old sound', () => {
  const sound = new SoundBuffer();
  for (let number = 0; number < 600; number++) if (number !== 590) sound.add(packet(number));
  const { left } = read(sound, sound.end - sound.play);
  assert.equal(left.length - left.filter(Boolean).length, FRAMES);
});

test('after a stall it skips ahead instead of staying late', () => {
  const sound = new SoundBuffer();
  for (let number = 1000; number < 1100; number++) sound.add(packet(number));
  assert.ok(sound.end - sound.play <= 0.15 * 48000);
});

test('late packets make it wait a little longer; a quiet Mac does not', () => {
  const late = new SoundBuffer();
  late.add(packet(50)); read(late, 4800); late.add(packet(53));
  assert.equal(late.behind, 3360);
  const quiet = new SoundBuffer();
  quiet.add(packet(50)); read(quiet, 4800); quiet.add(packet(900));
  assert.equal(quiet.behind, 2400);
});

test('mono plays on both sides, and anything else is ignored', () => {
  const sound = new SoundBuffer();
  sound.add(new ArrayBuffer(7));
  assert.equal(sound.play, null);
  sound.add(packet(20, 8192, 1));
  const { left, right } = read(sound, 2400 + FRAMES);
  assert.equal(left.at(-1), 0.25);
  assert.equal(right.at(-1), 0.25);
});

test('the answer asks for stereo music with a copy in every next packet, and leaves the picture alone', () => {
  const sdp = ['m=video 9 UDP/TLS/RTP/SAVPF 96', 'a=fmtp:96 profile-level-id=42e01f', 'm=audio 9 UDP/TLS/RTP/SAVPF 111 63',
    'a=rtpmap:111 opus/48000/2', 'a=fmtp:111 minptime=10;useinbandfec=1', 'a=rtpmap:63 red/48000/2', 'a=fmtp:63 111/111', ''].join('\r\n');
  const lines = tuned(sdp).split('\r\n');
  assert.equal(lines[1], 'a=fmtp:96 profile-level-id=42e01f');
  assert.equal(lines[2], 'm=audio 9 UDP/TLS/RTP/SAVPF 63 111');
  assert.equal(lines[4], 'a=fmtp:111 minptime=10;stereo=1;maxaveragebitrate=96000;useinbandfec=1');
  assert.equal(tuned('m=video 9 X 96\r\n'), 'm=video 9 X 96\r\n');
});
