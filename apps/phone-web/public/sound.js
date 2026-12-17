// Mac Sound: hear what the Mac plays on this phone. Off until switched on, since it uses data and browsers only
// allow sound after a tap. It stays on through a reconnect.
//
// The sound comes as a track of its own, like a call's: compressed, and smoothed over by the browser when packets are
// late or lost. A Mac older than 0.9.1 has no such track and sends plain samples over a channel instead.

/** Asks for music rather than speech: stereo, at a good rate, with each packet also carrying a copy of the last. */
export function tuned(sdp) {
  const opus = /a=rtpmap:(\d+) opus\/48000/i.exec(sdp)?.[1];
  if (!opus) return sdp;
  const wanted = 'stereo=1;maxaveragebitrate=96000;useinbandfec=1';
  let result = new RegExp(`a=fmtp:${opus} `).test(sdp)
    ? sdp.replace(new RegExp(`a=fmtp:${opus} (.*)`), (_, old) => `a=fmtp:${opus} ${[...old.trim().split(';')
      .filter(part => part && !/^\s*(stereo|maxaveragebitrate|useinbandfec)=/.test(part)), wanted].join(';')}`)
    : sdp.replace(new RegExp(`(a=rtpmap:${opus} .*)`), `$1\r\na=fmtp:${opus} ${wanted}`);
  const red = /a=rtpmap:(\d+) red\/48000/i.exec(sdp)?.[1];
  if (red) {
    result = result.replace(/(m=audio \d+ \S+ )(.*)/, (_, head, list) =>
      head + [red, ...list.trim().split(' ').filter(type => type !== red)].join(' '));
  }
  return result;
}

export function createSound({ mac, openChannel, toast }) {
  const button = document.querySelector('#sound');
  let on = false;
  let track = null;
  let player = null;
  let context = null;
  let node = null;
  let channel = null;

  /** One player for good: a phone lets it start again later only because a tap started it once. */
  function play() {
    if (!player) {
      player = new Audio();
      player.setAttribute('playsinline', '');
    }
    if (player.srcObject?.getTracks()[0] !== track) player.srcObject = new MediaStream([track]);
    return player.play();
  }

  function off(message) {
    on = false;
    button.setAttribute('aria-checked', 'false');
    stop();
    if (message) toast(message, 'error');
  }

  async function listen() {
    if (!on || !mac.can('sound')) return;
    if (track) {
      const asked = mac.ask('sound', { on: true });
      asked.catch(error => { if (on && track) toast(error.message, 'error'); });
      await play().catch(error => {
        // Taken away by a new connection: that one starts its own.
        if (error.name === 'AbortError') return;
        throw error;
      });
      return;
    }
    if (channel) return;
    if (!node) await openSpeaker();
    const opened = channel = openChannel();
    if (!opened) return;
    opened.binaryType = 'arraybuffer';
    opened.addEventListener('message', ({ data }) => node?.port.postMessage(data, [data]));
    opened.addEventListener('close', () => { if (channel === opened) channel = null; });
  }

  async function openSpeaker() {
    context ??= new AudioContext({ sampleRate: 48000, latencyHint: 'interactive' });
    const resumed = context.resume();
    await context.audioWorklet.addModule('/sound-worklet.js');
    await resumed;
    if (!context) return;
    node = new AudioWorkletNode(context, 'mac-sound', { numberOfInputs: 0, outputChannelCount: [2] });
    node.connect(context.destination);
  }

  function stop() {
    if (track && mac.can('sound')) mac.ask('sound', { on: false }).catch(() => {});
    player?.pause();
    if (player) player.srcObject = null;
    channel?.close();
    context?.close();
    channel = context = node = null;
    if (navigator.audioSession) navigator.audioSession.type = 'auto';
  }

  async function start() {
    try {
      await listen();
    } catch (error) {
      if (on) off(error.name === 'NotAllowedError' ? 'Turn Mac Sound on again to hear your Mac' : 'This phone’s browser can’t play your Mac’s sound');
    }
  }

  button.addEventListener('click', () => {
    if (on) return off();
    on = true;
    button.setAttribute('aria-checked', 'true');
    // Otherwise the iPhone's silent switch would mute it.
    if (navigator.audioSession) navigator.audioSession.type = 'playback';
    start();
  });

  // A phone call or another app can pause the sound; pick it up again on return.
  document.addEventListener('visibilitychange', () => {
    if (document.visibilityState !== 'visible' || !on) return;
    if (track && player?.paused) play().catch(() => {});
    if (context && context.state !== 'running') context.resume().catch(() => {});
  });

  mac.onChange(() => {
    button.hidden = !mac.can('sound');
    if (button.hidden) {
      channel?.close();
      channel = null;
    } else {
      start();
    }
  });

  return {
    /** The connection's sound track, or null when it ended. */
    attach(next) { track = next; }
  };
}
