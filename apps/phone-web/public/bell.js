// What the Mac is watching for Tell Me When: the bell on the main screen, the mark in the control panel, and the news.
// Choosing what to watch is watch.js.

import { ask } from './sheet.js';

export function createBell({ mac, toast }) {
  const state = document.querySelector('#watch-state');
  const bell = document.querySelector('#watching');
  let watching = null;

  function show(answer) {
    watching = answer?.watching ? answer : null;
    state.hidden = bell.hidden = !watching;
  }

  async function offerStop() {
    if (!watching) return;
    const since = new Date(watching.since * 1000).toLocaleTimeString(undefined, { hour: '2-digit', minute: '2-digit' });
    const stop = await ask({
      title: 'Your Mac is watching', detail: `Since ${since}, for something that ${watching.goal === 'still' ? 'stops changing' : 'changes'}.`,
      confirm: 'Stop Watching', cancel: 'Keep Watching'
    });
    if (!stop) return;
    mac.ask('watch-stop').then(answer => {
      show(answer);
      toast('Your Mac stopped watching');
    }, error => toast(error.message, 'error'));
  }

  bell.addEventListener('click', offerStop);
  mac.onChange(() => {
    show(null);
    if (mac.can('watch')) mac.ask('watch-state', { quiet: true }).then(show, () => {});
  });

  return {
    show, offerStop,
    get isWatching() { return !!watching; },
    /** Returns true when the message was the Mac's news. */
    handle(message) {
      if (message.t !== 'watched') return false;
      show(null);
      toast(`${message.title}. ${message.body}`, 'info');
      navigator.vibrate?.(200);
      return true;
    }
  };
}
