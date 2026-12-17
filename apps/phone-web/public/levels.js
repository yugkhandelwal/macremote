// The Mac's volume and brightness as sliders that show where they really are. A level the Mac can't set (sound over
// HDMI, many external displays), or a Mac older than 0.9.2, gets step buttons in the same place.

const LOOK_MS = 2000;
const KEY_STEP = 1 / 16; // as the keys on a Mac

/** Where a slider goes when a finger has moved `pixels` along a track `length` long. It never jumps to the finger. */
export function dragged(from, pixels, length) {
  return Math.min(1, Math.max(0, from + pixels / Math.max(1, length)));
}

/** Sends only the newest value, and the next one once the last was answered, so a slow network never builds a queue. */
export function createSender(send) {
  let next = null;
  let sending = false;
  return async function push(fields) {
    next = { ...next, ...fields };
    if (sending) return;
    sending = true;
    while (next) {
      const now = next;
      next = null;
      await send(now);
    }
    sending = false;
  };
}

export function createLevels({ mac, toast, isOpen }) {
  const mute = document.querySelector('[data-media="mute"]');
  const levels = [...document.querySelectorAll('[data-level]')].map(box => ({
    box, name: box.dataset.level, slider: box.querySelector('.level'), input: box.querySelector('input'), amount: box.querySelector('.amount'), steps: box.querySelector('.steps'),
    value: 0, held: false
  }));
  const volume = levels.find(level => level.name === 'volume');
  let timer = null;
  let sets = 0;

  function showMuted(muted) {
    mute.setAttribute('aria-pressed', String(muted));
    volume.slider.classList.toggle('muted', muted);
    volume.slider.querySelector('use').setAttribute('href', muted ? '#i-muted' : '#i-volume');
  }

  const send = createSender(async fields => {
    sets++;
    try {
      // While more is waiting to go out, the answer is already old news.
      show(await mac.ask('levels', fields), Object.keys(fields));
    } catch (error) {
      toast(error.message, 'error');
    }
  });

  function draw(level, value) {
    level.value = value;
    level.slider.style.setProperty('--value', value);
    const percent = Math.round(value * 100);
    level.input.value = percent;
    level.amount.textContent = `${percent}%`;
    level.input.setAttribute('aria-valuetext', `${percent}%`);
  }

  function show(answer, justSet = []) {
    for (const level of levels) {
      const value = answer[level.name];
      const known = typeof value === 'number';
      level.slider.hidden = !known;
      level.steps.hidden = known;
      if (known && !level.held && !justSet.includes(level.name)) draw(level, value);
    }
    showMuted(answer.muted === true);
  }

  async function look() {
    clearTimeout(timer);
    if (!mac.can('levels') || !isOpen()) return;
    if (document.visibilityState === 'visible' && !levels.some(level => level.held)) {
      const before = sets;
      // An answer from before the finger moved a slider would pull it back.
      await mac.ask('levels', { quiet: true }).then(answer => before === sets && !levels.some(level => level.held) && show(answer), () => {});
    }
    clearTimeout(timer);
    if (isOpen()) timer = setTimeout(look, LOOK_MS);
  }

  for (const level of levels) {
    const { slider, input, name } = level;
    const set = value => {
      draw(level, value);
      send({ [name]: +value.toFixed(3) });
    };
    let start = null;
    slider.addEventListener('pointerdown', event => {
      if (event.button > 0) return;
      slider.setPointerCapture(event.pointerId);
      start = { id: event.pointerId, y: event.clientY, value: level.value };
      level.held = true;
      slider.classList.add('held');
    });
    slider.addEventListener('pointermove', event => {
      if (event.pointerId !== start?.id) return;
      const value = dragged(start.value, start.y - event.clientY, slider.clientHeight);
      if (value === level.value) return;
      set(value);
      // The end of the track: a tick where phones allow it, and a nudge everyone can see.
      if (value === 0 || value === 1) {
        navigator.vibrate?.(8);
        if (!matchMedia('(prefers-reduced-motion: reduce)').matches) {
          slider.animate({ scale: ['1', '0.97 1.035', '1'], transformOrigin: value ? '50% 100%' : '50% 0' }, { duration: 260, easing: 'ease-out' });
        }
      }
    });
    for (const type of ['pointerup', 'pointercancel']) {
      slider.addEventListener(type, event => {
        if (event.pointerId !== start?.id) return;
        start = null;
        level.held = false;
        slider.classList.remove('held');
      });
    }
    // VoiceOver and a keyboard move the real slider under the drawn one.
    input.addEventListener('input', () => set(input.value / 100));
    input.step = KEY_STEP * 100;
  }

  mac.onChange(() => {
    if (mac.can('levels')) look();
    else show({});
  });

  return {
    /** The panel has just opened. */
    look,
    /** Returns true if it took care of the Mute button. */
    toggleMute() {
      if (!mac.can('levels') || volume.slider.hidden) return false;
      const muted = mute.getAttribute('aria-pressed') !== 'true';
      showMuted(muted);
      navigator.vibrate?.(8);
      send({ muted });
      return true;
    }
  };
}
