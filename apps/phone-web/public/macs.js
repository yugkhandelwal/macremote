// The Macs this phone is paired with: choose another one, pair one more, or forget one.

import { forgetPairing, loadMacs, savePairing } from './identity.js';
import { ask, createSheet, icon } from './sheet.js';

export const nameOf = pairing => pairing.name || 'Mac';

/** `leave` ends the current session before the page starts over with another Mac; `scan` pairs a new one. */
export function createMacs({ leave, scan, toast }) {
  const button = document.querySelector('#macs');
  const other = document.querySelector('#other-mac');
  const title = document.querySelector('#menu-title');
  const list = document.querySelector('#macs-list');
  const sheet = createSheet(document.querySelector('#macs-sheet'));
  let macs = [];
  let current = null;

  async function choose(pairing) {
    if (pairing.macId === current?.macId) return sheet.close();
    await savePairing(pairing);
    await leave();
    location.reload();
  }

  async function forget(pairing) {
    const yes = await ask({
      title: `Forget “${nameOf(pairing)}”?`, detail: 'This phone won’t connect to it again until you scan a new pairing code. Remove this phone in MacRemote on that Mac too.',
      confirm: 'Forget', danger: true
    });
    if (!yes) return;
    await forgetPairing(pairing.macId);
    await refresh();
    toast(`Forgot ${nameOf(pairing)}`);
  }

  function draw() {
    list.replaceChildren(...macs.map(pairing => {
      const here = pairing.macId === current?.macId;
      const item = document.createElement('li');
      item.className = 'with-action';
      const row = document.createElement('button');
      row.className = 'entry';
      row.setAttribute('aria-pressed', String(here));
      const name = document.createElement('span');
      name.className = 'name';
      name.textContent = nameOf(pairing);
      const detail = document.createElement('span');
      detail.className = 'detail';
      detail.textContent = `Paired ${new Date(pairing.pairedAt).toLocaleDateString(undefined, { day: 'numeric', month: 'short', year: 'numeric' })}`;
      row.append(icon('display'), name, detail);
      row.addEventListener('click', () => choose(pairing));
      item.append(row);
      if (!here) {
        const remove = document.createElement('button');
        remove.className = 'row-action';
        remove.setAttribute('aria-label', `Forget ${nameOf(pairing)}`);
        remove.append(icon('close'));
        remove.addEventListener('click', () => forget(pairing));
        item.append(remove);
      }
      return item;
    }));
    title.textContent = current?.name || 'Your Mac';
    document.querySelector('#mac-now').textContent = current?.name ?? '';
  }

  async function refresh() {
    macs = await loadMacs();
    draw();
  }

  for (const opener of [button, other]) opener.addEventListener('click', () => { refresh(); sheet.open(); });
  document.querySelector('#macs-close').addEventListener('click', sheet.close);
  document.querySelector('#macs-add').addEventListener('click', () => { sheet.close(); scan(); });

  return {
    /** The Mac being connected to, or null when this phone has none. */
    async use(pairing) {
      current = pairing;
      await refresh();
    },
    /** The Mac said what it's called. */
    async named(name) {
      if (!current || typeof name !== 'string' || !name.trim() || name === current.name) return;
      current = { ...current, name: name.trim().slice(0, 60) };
      await savePairing(current);
      await refresh();
    },
    /** True when there's another Mac to offer. */
    get others() { return macs.some(pairing => pairing.macId !== current?.macId); },
    close: sheet.close
  };
}
