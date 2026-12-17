// Mac Sound: hear what the Mac plays on this phone. Off until switched on, since it uses data and browsers only
// allow sound after a tap. It stays on through a reconnect.

export function createSound({ mac, openChannel, toast }) {
  const button = document.querySelector('#sound');
  let on = false;
  let context = null;
  let node = null;
  let channel = null;

  function listen() {
    if (!on || !node || !mac.can('sound') || channel) return;
    const opened = channel = openChannel();
    if (!opened) return;
    opened.binaryType = 'arraybuffer';
    opened.addEventListener('message', ({ data }) => node?.port.postMessage(data, [data]));
    opened.addEventListener('close', () => { if (channel === opened) channel = null; });
  }

  function hush() {
    channel?.close();
    channel = null;
  }

  async function start() {
    // Otherwise the iPhone's silent switch would mute it.
    if (navigator.audioSession) navigator.audioSession.type = 'playback';
    context = new AudioContext({ sampleRate: 48000, latencyHint: 'interactive' });
    const resumed = context.resume();
    await context.audioWorklet.addModule('/sound-worklet.js');
    await resumed;
    node = new AudioWorkletNode(context, 'mac-sound', { numberOfInputs: 0, outputChannelCount: [2] });
    node.connect(context.destination);
  }

  function stop() {
    hush();
    context?.close();
    context = node = null;
    if (navigator.audioSession) navigator.audioSession.type = 'auto';
  }

  button.addEventListener('click', async () => {
    on = !on;
    button.setAttribute('aria-checked', String(on));
    if (!on) return stop();
    try {
      await start();
      if (on) listen();
      else stop();
    } catch {
      on = false;
      button.setAttribute('aria-checked', 'false');
      stop();
      toast('This phone’s browser can’t play your Mac’s sound', 'error');
    }
  });

  // A phone call or another app can pause the sound; pick it up again on return.
  document.addEventListener('visibilitychange', () => {
    if (document.visibilityState === 'visible' && context && context.state !== 'running') context.resume().catch(() => {});
  });

  mac.onChange(() => {
    button.hidden = !mac.can('sound');
    if (button.hidden) hush();
    else listen();
  });

  return {
    /** For tests: how loud the last moment was is judged from outside; this only says whether it's playing. */
    get playing() { return channel?.readyState === 'open' && context?.state === 'running'; }
  };
}
