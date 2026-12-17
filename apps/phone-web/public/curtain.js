// The control panel's Lock and Curtain: lock the Mac, and cover its display while the phone still sees it.

import { ask } from './sheet.js';

export function createCurtain({ mac, toast }) {
  const curtain = document.querySelector('#curtain');
  const lock = document.querySelector('#lock-mac');

  lock.addEventListener('click', async () => {
    const yes = await ask({
      title: 'Lock your Mac?', detail: 'You may have to be at your Mac to unlock it. Apps keep running.', confirm: 'Lock Mac'
    });
    if (!yes) return;
    mac.ask('lock').then(() => toast('Your Mac is locked'), error => toast(error.message, 'error'));
  });

  const showCurtain = ({ on }) => curtain.setAttribute('aria-checked', String(!!on));
  curtain.addEventListener('click', async () => {
    const on = curtain.getAttribute('aria-checked') !== 'true';
    if (on && localStorage.getItem('curtain') !== 'explained') {
      const yes = await ask({
        title: 'Cover your Mac’s display?',
        detail: 'People near your Mac see a black screen; you still see everything here. When you disconnect, your Mac locks, and you may have to be there to unlock it.',
        confirm: 'Cover Display'
      });
      if (!yes) return;
      localStorage.setItem('curtain', 'explained');
    }
    curtain.setAttribute('aria-busy', 'true');
    try {
      showCurtain(await mac.ask('curtain', { on }));
      toast(on ? 'Your Mac’s display is covered' : 'Your Mac’s display is visible again');
    } catch (error) {
      toast(error.message, 'error');
    }
    curtain.removeAttribute('aria-busy');
  });

  mac.onChange(() => {
    lock.hidden = !mac.can('actions');
    curtain.hidden = !mac.can('curtain');
    if (!curtain.hidden) mac.ask('curtain', { quiet: true }).then(showCurtain, () => {});
  });
}
