// The control panel's Lock Mac and Hide Screen (the Privacy Curtain): lock the Mac, and cover its display while the phone still sees it.

import { ask } from './sheet.js';

export function createCurtain({ mac, toast }) {
  const curtain = document.querySelector('#curtain');
  const lock = document.querySelector('#lock-mac');

  const lockNow = () => mac.ask('lock').then(() => toast('Your Mac is locked'), error => toast(error.message, 'error', lockNow));
  lock.addEventListener('click', async () => {
    const yes = await ask({
      title: 'Lock your Mac?', detail: 'You may have to be at your Mac to unlock it. Apps keep running.', confirm: 'Lock Mac'
    });
    if (yes) lockNow();
  });

  const showCurtain = ({ on }) => curtain.setAttribute('aria-checked', String(!!on));
  async function change() {
    const on = curtain.getAttribute('aria-checked') !== 'true';
    if (on && localStorage.getItem('curtain') !== 'explained') {
      const yes = await ask({
        title: 'Hide your Mac’s screen?',
        detail: 'People near your Mac see a black screen; you still see everything here. When you disconnect, your Mac locks, and you may have to be there to unlock it.',
        confirm: 'Hide Screen'
      });
      if (!yes) return;
      localStorage.setItem('curtain', 'explained');
    }
    curtain.setAttribute('aria-busy', 'true');
    try {
      showCurtain(await mac.ask('curtain', { on }));
      toast(on ? 'Your Mac’s screen is hidden' : 'Your Mac’s screen is visible again');
    } catch (error) {
      toast(error.message, 'error', change);
    }
    curtain.removeAttribute('aria-busy');
  }
  curtain.addEventListener('click', change);

  mac.onChange(() => {
    lock.hidden = !mac.can('actions');
    curtain.hidden = !mac.can('curtain');
    if (!curtain.hidden) mac.ask('curtain', { quiet: true }).then(showCurtain, () => {});
  });
}
