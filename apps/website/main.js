/* MacRemote website: split-flap board, phone demo, route drawing, navigation. No dependencies. */
(() => {
  'use strict';

  const reduced = matchMedia('(prefers-reduced-motion: reduce)').matches;
  const $ = (s, r = document) => r.querySelector(s);
  const $$ = (s, r = document) => Array.from(r.querySelectorAll(s));
  const wait = (ms) => new Promise((r) => setTimeout(r, ms));
  const pad = (n) => String(n).padStart(2, '0');

  // MARK: Split-flap engine

  const CHARSET = ' ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789:·-.';

  function makeCell() {
    const c = document.createElement('span');
    c.className = 'c';
    c.innerHTML = '<span class="t"><i> </i></span><span class="b"><i> </i></span><span class="ft"><i></i></span><span class="fb"><i></i></span>';
    c._ch = ' ';
    c._gen = 0;
    return c;
  }

  function paint(cell, ch) {
    const [t, b] = cell.children;
    t.firstChild.textContent = ch;
    b.firstChild.textContent = ch;
    cell._ch = ch;
  }

  // Stop any fold in progress and show one clean character on both halves.
  function settle(cell) {
    const [, , ft, fb] = cell.children;
    ft.getAnimations().forEach((a) => a.cancel());
    fb.getAnimations().forEach((a) => a.cancel());
    fb.style.transform = '';
    cell.classList.remove('is-flip');
    paint(cell, cell._ch);
  }

  async function flipOnce(cell, from, to, gen) {
    const [t, b, ft, fb] = cell.children;
    t.firstChild.textContent = to;
    ft.firstChild.textContent = from;
    fb.firstChild.textContent = to;
    b.firstChild.textContent = from;
    cell.classList.add('is-flip');
    const d = 62;
    try {
      await ft.animate([{ transform: 'rotateX(0deg)' }, { transform: 'rotateX(-90deg)' }], { duration: d, easing: 'ease-in', fill: 'forwards' }).finished;
    } catch { return; }
    if (gen !== cell._gen) return;
    fb.style.transform = 'rotateX(90deg)';
    try {
      await fb.animate([{ transform: 'rotateX(90deg)' }, { transform: 'rotateX(0deg)' }], { duration: d, easing: 'ease-out', fill: 'forwards' }).finished;
    } catch { return; }
    if (gen !== cell._gen) return;
    b.firstChild.textContent = to;
    cell._ch = to;
    cell.classList.remove('is-flip');
    ft.getAnimations().forEach((a) => a.cancel());
    fb.getAnimations().forEach((a) => a.cancel());
    fb.style.transform = '';
  }

  async function setChar(cell, target, delay) {
    target = CHARSET.includes(target) ? target : ' ';
    if (cell._ch === target && !cell.classList.contains('is-flip')) return;
    const gen = ++cell._gen;
    settle(cell);
    if (reduced) { paint(cell, target); return; }
    const from = CHARSET.indexOf(cell._ch);
    const to = CHARSET.indexOf(target);
    const span = (to - from + CHARSET.length) % CHARSET.length;
    if (span === 0) return;
    const steps = Math.min(span, 2 + Math.floor(Math.random() * 4));
    const seq = [];
    for (let i = steps - 1; i >= 0; i--) seq.push(CHARSET[(to - i + CHARSET.length) % CHARSET.length]);
    if (delay) await wait(delay);
    for (const ch of seq) {
      if (gen !== cell._gen) return;
      await flipOnce(cell, cell._ch, ch, gen);
    }
    if (gen === cell._gen) settle(cell);
  }

  function fit(text, n) {
    return text.toUpperCase().slice(0, n).padEnd(n, ' ');
  }

  // A board renders rows of columns; each column is a fixed run of flap cells.
  class Board {
    constructor(el, layouts, opts = {}) {
      this.el = el;
      this.layouts = layouts;
      this.head = opts.head !== false;
      this.rows = [];
      this.data = [];
      this.layout = null;
      this.ro = new ResizeObserver(() => this.measure());
      this.ro.observe(el);
    }

    pickLayout(w) {
      return this.layouts.find((l) => w >= l.min) || this.layouts[this.layouts.length - 1];
    }

    measure() {
      const cs = getComputedStyle(this.el);
      const w = this.el.clientWidth - parseFloat(cs.paddingLeft) - parseFloat(cs.paddingRight);
      if (w <= 0) return;
      const layout = this.pickLayout(this.el.clientWidth);
      const cells = layout.cols.reduce((s, c) => s + c.n, 0);
      const gapCol = layout.gapCol;
      const gapC = layout.gapC;
      const lamp = layout.lamp ? layout.lamp + gapCol : 0;
      const avail = w - lamp - gapCol * (layout.cols.length - 1) - gapC * (cells - layout.cols.length);
      const cw = Math.max(9, Math.min(layout.maxCw, Math.floor((avail / cells) * 10) / 10));
      const root = this.el.closest('.board');
      root.style.setProperty('--cw', cw + 'px');
      root.style.setProperty('--ch', Math.round(cw * 1.6) + 'px');
      root.style.setProperty('--fs', (cw * 1.02).toFixed(1) + 'px');
      root.style.setProperty('--gap-col', gapCol + 'px');
      root.style.setProperty('--gap-c', gapC + 'px');
      if (layout !== this.layout) { this.layout = layout; this.build(); }
    }

    build() {
      const L = this.layout;
      this.el.textContent = '';
      this.rows = [];
      if (this.head) {
        const h = document.createElement('div');
        h.className = 'b-row b-row--head';
        h.setAttribute('role', 'row');
        if (L.lamp) h.appendChild(Object.assign(document.createElement('span'), { className: 'b-lamp' }));
        for (const col of L.cols) {
          const s = document.createElement('span');
          s.className = 'b-col' + (col.key === 'status' ? ' b-col--status' : '');
          s.style.setProperty('--n', col.n);
          s.setAttribute('role', 'columnheader');
          s.textContent = col.label;
          h.appendChild(s);
        }
        this.el.appendChild(h);
      }
      for (let r = 0; r < L.rows; r++) {
        const row = document.createElement('div');
        row.className = 'b-row';
        row.setAttribute('role', 'row');
        const sr = document.createElement('span');
        sr.className = 'visually-hidden';
        sr.setAttribute('role', 'cell');
        row.appendChild(sr);
        if (L.lamp) row.appendChild(Object.assign(document.createElement('span'), { className: 'b-lamp' }));
        const cols = {};
        for (const col of L.cols) {
          const s = document.createElement('span');
          s.className = 'b-col' + (col.key === 'status' ? ' b-col--status' : '');
          s.setAttribute('aria-hidden', 'true');
          const cells = [];
          for (let i = 0; i < col.n; i++) { const c = makeCell(); s.appendChild(c); cells.push(c); }
          cols[col.key] = cells;
          row.appendChild(s);
        }
        this.el.appendChild(row);
        this.rows.push({ el: row, sr, cols });
      }
      if (this.data.length) this.show(this.data, true);
    }

    show(data, instant = false) {
      this.data = data;
      if (!this.layout) return;
      const L = this.layout;
      let k = 0;
      this.rows.forEach((row, r) => {
        const d = data[r] || {};
        row.el.dataset.live = d.live ? '1' : '0';
        const st = String(d.status || d.what || '').toLowerCase();
        row.el.dataset.state = /connected|boarding/.test(st) ? 'on' : /view/.test(st) ? 'view' : /introducing/.test(st) ? 'intro' : st ? 'off' : '';
        row.sr.textContent = d.label || '';
        for (const col of L.cols) {
          let v = d[col.key] || '';
          if (col.key === 'status' && d.statusShort && v.length > col.n) v = d.statusShort;
          const text = fit(v, col.n);
          row.cols[col.key].forEach((cell, i) => {
            if (instant) { cell._gen++; paint(cell, text[i]); }
            else setChar(cell, text[i], (k++ % 60) * 9 + r * 40);
          });
        }
      });
    }
  }

  // MARK: Departures board

  const boardEl = $('[data-board]');
  if (boardEl) {
    const layouts = [
      { min: 980, rows: 4, lamp: 10, gapCol: 14, gapC: 2, maxCw: 21, cols: [
        { key: 'time', label: 'TIME', n: 5 }, { key: 'from', label: 'FROM', n: 11 }, { key: 'to', label: 'TO', n: 12 },
        { key: 'route', label: 'ROUTE', n: 10 }, { key: 'status', label: 'STATUS', n: 11 } ] },
      { min: 600, rows: 4, lamp: 10, gapCol: 12, gapC: 2, maxCw: 21, cols: [
        { key: 'time', label: 'TIME', n: 5 }, { key: 'from', label: 'FROM', n: 11 }, { key: 'to', label: 'TO', n: 12 },
        { key: 'status', label: 'STATUS', n: 11 } ] },
      { min: 0, rows: 4, lamp: 10, gapCol: 12, gapC: 2, maxCw: 19, cols: [
        { key: 'from', label: 'FROM', n: 9 }, { key: 'status', label: 'STATUS', n: 9 } ] },
    ];
    const board = new Board(boardEl, layouts);

    const now = new Date();
    let minutes = now.getHours() * 60 + now.getMinutes() - 26;
    const stamp = (m) => `${pad(Math.floor(((m % 1440) + 1440) % 1440 / 60))}:${pad(((m % 60) + 60) % 60)}`;

    const pool = [
      { from: 'Lisbon', to: 'Home MacBook', route: 'Direct·5G', status: 'Connected', live: 1 },
      { from: 'Tokyo', to: 'Studio iMac', route: 'Direct·LTE', status: 'View only', live: 1 },
      { from: 'Berlin', to: 'Office Mini', route: 'Direct·LAN', status: 'Ended', live: 0 },
      { from: 'Bangalore', to: 'Mac Studio', route: 'Direct·5G', status: 'Connected', live: 1 },
      { from: 'Sao Paulo', to: 'Home MacBook', route: 'Direct·LTE', status: 'Ended', live: 0 },
      { from: 'Reykjavik', to: 'Studio iMac', route: 'Direct·5G', status: 'Connected', live: 1 },
      { from: 'Nairobi', to: 'Office Mini', route: 'Direct·LTE', status: 'View only', live: 1 },
      { from: 'Toronto', to: 'Mac Studio', route: 'Direct·LAN', status: 'Ended', live: 0 },
      { from: 'Melbourne', to: 'Home MacBook', route: 'Direct·5G', status: 'Connected', live: 1 },
      { from: 'Seoul', to: 'Studio iMac', route: 'Direct·LTE', status: 'Ended', live: 0 },
    ];
    const label = (d) => `${d.time}, from ${d.from} to ${d.to}, ${d.route.replace('·', ' over ')}, ${d.status}`;
    const withMeta = (d) => ({ ...d, label: label(d) });

    let next = 4;
    let rows = pool.slice(0, 4).map((d, i) => withMeta({ ...d, time: stamp(minutes + 18 - i * 7) }));
    board.show(rows.map((d) => ({ ...d, time: '', from: '', to: '', route: '', status: '' })), true);

    let started = false;
    const start = async () => {
      if (started) return;
      started = true;
      await wait(reduced ? 0 : 350);
      board.show(rows);
    };

    let pauseUntil = 0;
    const cycle = () => {
      if (document.hidden || Date.now() < pauseUntil || !inView) return;
      minutes += 3 + Math.floor(Math.random() * 6);
      const d = withMeta({ ...pool[next % pool.length], time: stamp(minutes + 18) });
      next++;
      rows = [d, ...rows.slice(0, 3)];
      board.show(rows);
    };

    let inView = false;
    new IntersectionObserver(([e]) => { inView = e.isIntersecting; if (inView) start(); }, { threshold: 0.2 }).observe(boardEl);
    if (!reduced) setInterval(cycle, 6200);

    const form = $('[data-depart]');
    form.addEventListener('submit', async (e) => {
      e.preventDefault();
      const input = form.elements.city;
      const city = input.value.normalize('NFD').replace(/[̀-ͯ]/g, '').replace(/[^A-Za-z0-9 .\-]/g, '').trim();
      if (!city) { input.focus(); return; }
      pauseUntil = Date.now() + 14000;
      const t = new Date();
      const d = withMeta({ from: city, to: 'Your Mac', route: 'Relay', status: 'Introducing', statusShort: 'Hello', live: 0, time: `${pad(t.getHours())}:${pad(t.getMinutes())}` });
      rows = [d, ...rows.slice(0, 3)];
      board.show(rows);
      input.value = '';
      await wait(reduced ? 600 : 2600);
      rows[0] = withMeta({ ...d, route: 'Direct', status: 'Connected', statusShort: '', live: 1 });
      board.show(rows);
    });
  }

  // Clock in the board header
  const clock = $('[data-clock]');
  if (clock) {
    const cells = Array.from({ length: 5 }, () => clock.appendChild(makeCell()));
    let first = true;
    const tick = () => {
      const d = new Date();
      const t = `${pad(d.getHours())}:${pad(d.getMinutes())}`;
      cells.forEach((c, i) => first ? paint(c, t[i]) : setChar(c, t[i], i * 30));
      first = false;
    };
    tick();
    setInterval(tick, 5000);
  }

  // MARK: Final board

  const finalEl = $('[data-final]');
  if (finalEl) {
    const fb = new Board(finalEl, [
      { min: 900, rows: 1, lamp: 12, gapCol: 22, gapC: 3, maxCw: 32, cols: [
        { key: 'what', n: 15 }, { key: 'to', n: 8 }, { key: 'status', n: 12 } ] },
      { min: 0, rows: 2, lamp: 0, gapCol: 10, gapC: 2, maxCw: 24, cols: [
        { key: 'what', n: 14 } ] },
    ], { head: false });
    const data = () => fb.layout && fb.layout.rows === 2
      ? [{ what: 'MacRemote 0.8' }, { what: 'Now boarding', live: 1 }]
      : [{ what: 'MacRemote 0.8.0', to: 'Your Mac', status: 'Now boarding', live: 1 }];
    let shown = false;
    fb.show([{}, {}], true);
    const fbBuild = fb.build.bind(fb);
    fb.build = () => { fbBuild(); if (shown) fb.show(data(), true); };
    new IntersectionObserver(([e]) => {
      if (e.isIntersecting && !shown) { shown = true; fb.show(data()); }
    }, { threshold: 0.4 }).observe(finalEl);
    // Lamp styling for single-row board: live row lights its whole text.
    finalEl.closest('.board').classList.add('board--final');
  }

  // MARK: Phone demo

  const view = $('[data-scene-view]');
  if (view) {
    const tabs = $$('[role="tab"][data-scene]');
    const cap = $('[data-caption]');
    const cursor = $('.fx__cursor', view);
    const tap = $('.fx__tap', view);
    const toast = $('.fx__toast', view);
    const key = (k) => $(`.fx__key[data-k="${k}"]`, view);
    const captions = {
      screen: 'The Mac’s desktop, live on the phone, with the keys in a rail at the side. Everything else is in the ••• menu.',
      pointer: 'Drag to move the pointer, tap to click. Trackpad moves it like a trackpad; Touch taps where you point.',
      keys: 'Modifier keys stay pressed for the next key or click: ⌘ then tab switches apps on the Mac.',
      window: 'Pick a display or a single app window. Sharp shows every pixel on Wi-Fi; Fast trims delay on mobile data.',
      files: 'Browse folders you share, save to Files or Photos, and upload from the phone.',
    };
    let run = 0;
    let auto = true;
    let visible = false;

    const showToast = (text) => { toast.textContent = text; toast.classList.add('is-on'); };
    const hideToast = () => toast.classList.remove('is-on');
    const clearFx = () => {
      view.classList.remove('is-faded');
      cursor.style.opacity = '0';
      hideToast();
      $$('.fx__key', view).forEach((k) => k.classList.remove('is-on'));
    };
    const doTap = (x, y) => {
      tap.style.left = x + '%';
      tap.style.top = y + '%';
      tap.classList.remove('is-on');
      void tap.offsetWidth;
      tap.classList.add('is-on');
    };
    const moveCursor = (x, y) => { cursor.style.left = x + '%'; cursor.style.top = y + '%'; };

    const scripts = {
      async screen(id) {
        await wait(1600);
        if (id !== run) return;
        view.classList.add('is-faded');
      },
      async pointer(id) {
        view.classList.add('is-faded');
        key('trackpad').classList.add('is-on');
        moveCursor(52, 46);
        cursor.style.opacity = '1';
        const pts = [[33, 36, 1], [36, 22, 0], [67, 22, 1], [70, 40, 1], [46, 58, 0], [31, 30, 1]];
        while (id === run) {
          for (const [x, y, t] of pts) {
            if (id !== run) return;
            moveCursor(x, y);
            await wait(950);
            if (id !== run) return;
            if (t) { doTap(x + 1, y + 1.5); await wait(450); }
          }
        }
      },
      async keys(id) {
        view.classList.add('is-faded');
        while (id === run) {
          key('cmd').classList.add('is-on');
          showToast('⌘ held');
          await wait(900); if (id !== run) return;
          key('tab').classList.add('is-on');
          showToast('⌘ Tab · switch apps');
          await wait(1300); if (id !== run) return;
          key('cmd').classList.remove('is-on'); key('tab').classList.remove('is-on'); hideToast();
          await wait(600); if (id !== run) return;
          key('type').classList.add('is-on');
          showToast('Keyboard open · Delete and Return work');
          await wait(1600); if (id !== run) return;
          key('type').classList.remove('is-on');
          key('esc').classList.add('is-on');
          showToast('esc');
          await wait(800); if (id !== run) return;
          key('esc').classList.remove('is-on'); hideToast();
          await wait(900);
        }
      },
      async window() {},
      async files() {},
    };

    const select = (tab, user) => {
      if (user) auto = false;
      tabs.forEach((t) => {
        const on = t === tab;
        t.setAttribute('aria-selected', String(on));
        t.tabIndex = on ? 0 : -1;
      });
      const scene = tab.dataset.scene;
      view.dataset.sceneView = scene;
      view.setAttribute('aria-labelledby', tab.id);
      cap.textContent = captions[scene];
      clearFx();
      const id = ++run;
      if (!reduced) scripts[scene](id);
    };

    tabs.forEach((t, i) => {
      t.addEventListener('click', () => select(t, true));
      t.addEventListener('keydown', (e) => {
        const map = { ArrowDown: 1, ArrowRight: 1, ArrowUp: -1, ArrowLeft: -1 };
        let j = null;
        if (e.key in map) j = (i + map[e.key] + tabs.length) % tabs.length;
        if (e.key === 'Home') j = 0;
        if (e.key === 'End') j = tabs.length - 1;
        if (j === null) return;
        e.preventDefault();
        tabs[j].focus();
        select(tabs[j], true);
      });
    });

    // Auto-advance while the demo is on screen, until the visitor picks a tab.
    new IntersectionObserver(([e]) => {
      visible = e.isIntersecting;
      if (visible && run === 0) select(tabs[0]);
    }, { threshold: 0.35 }).observe(view);
    if (!reduced) {
      setInterval(() => {
        if (!auto || !visible || document.hidden) return;
        const i = tabs.findIndex((t) => t.getAttribute('aria-selected') === 'true');
        select(tabs[(i + 1) % tabs.length]);
      }, 7000);
    }
  }

  // MARK: Route map

  const map = $('[data-map]');
  if (map && !reduced) {
    map.classList.add('is-armed');
    new IntersectionObserver(([e], o) => {
      if (e.isIntersecting) { map.classList.add('is-drawn'); o.disconnect(); }
    }, { threshold: 0.45 }).observe(map);
  }

  // MARK: Control log lamps

  const lis = $$('.log li');
  if (lis.length && !reduced) {
    const io = new IntersectionObserver((es) => es.forEach((e) => {
      if (e.isIntersecting) { e.target.classList.add('is-lit'); io.unobserve(e.target); }
    }), { rootMargin: '0px 0px -35% 0px' });
    lis.forEach((li) => io.observe(li));
  }

  // MARK: Reveal

  if (!reduced) {
    const targets = $$('.sec-head p, .stops li, .tt__row:not(.tt__row--head), .control__shot, .itin__stop, .setup__strip, .term, .dev__copy, .faq__list, .boarding__grid, .demo__stage');
    const io = new IntersectionObserver((es) => es.forEach((e) => {
      if (e.isIntersecting) { e.target.classList.add('is-in'); io.unobserve(e.target); }
    }), { rootMargin: '0px 0px -8% 0px' });
    targets.forEach((el) => {
      if (el.getBoundingClientRect().top < innerHeight) return;
      el.classList.add('rv');
      io.observe(el);
    });
    // Stagger rows that arrive together.
    $$('.tt__row:not(.tt__row--head), .stops li, .itin__stop').forEach((el, i) => { el.style.transitionDelay = `${(i % 3) * 70}ms`; });
  }

  // MARK: Navigation: line map, current stop, progress

  const nav = $('.nav');
  const menuBtn = $('.nav__menu');
  const sheet = $('#sheet');
  const setMenu = (open) => {
    menuBtn.setAttribute('aria-expanded', String(open));
    menuBtn.setAttribute('aria-label', open ? 'Close menu' : 'Open menu');
    menuBtn.querySelector('use').setAttribute('href', open ? '#i-close' : '#i-menu');
    sheet.hidden = !open;
  };
  menuBtn.addEventListener('click', () => setMenu(menuBtn.getAttribute('aria-expanded') !== 'true'));
  sheet.addEventListener('click', (e) => { if (e.target.closest('a')) setMenu(false); });
  addEventListener('keydown', (e) => { if (e.key === 'Escape' && !sheet.hidden) { setMenu(false); menuBtn.focus(); } });
  matchMedia('(min-width: 1241px)').addEventListener('change', (e) => { if (e.matches) setMenu(false); });

  const stopIds = $$('.line a[data-stop]').map((a) => a.dataset.stop);
  const stopSecs = stopIds.map((id) => document.getElementById(id));
  const lineLinks = $$('.line a[data-stop]');
  const allStopLinks = $$('a[data-stop]');
  const lineOl = $('.line ol');
  const track = $('.line__track');
  const names = { top: 'Departures', demo: 'Phone', route: 'How it works', timetable: 'Features', control: 'Control', setup: 'Setup', developers: 'Self-host', download: 'Boarding' };

  const nowEl = $('[data-now]');
  const nowCells = Array.from({ length: 12 }, () => nowEl.appendChild(makeCell()));
  let nowName = '';
  const setNow = (name) => {
    if (name === nowName) return;
    nowName = name;
    const t = fit(name, 12);
    nowCells.forEach((c, i) => setChar(c, t[i], i * 25));
  };

  let dotX = [];
  const measureLine = () => {
    if (!lineOl || !lineOl.offsetParent) { dotX = []; return; }
    const base = track.parentElement.getBoundingClientRect().left;
    dotX = lineLinks.map((a) => { const d = a.querySelector('.line__dot').getBoundingClientRect(); return d.left + d.width / 2 - base; });
    track.style.setProperty('--l0', dotX[0] + 'px');
    track.style.setProperty('--lw', (dotX[dotX.length - 1] - dotX[0]) + 'px');
  };

  // MARK: Scroll-linked motion

  const unfolds = reduced ? [] : $$('[data-unfold]');
  const device = $('.demo__device');
  const clamp01 = (v) => Math.max(0, Math.min(1, v));

  let ticking = false;
  const frame = () => {
    ticking = false;
    const y = scrollY, vh = innerHeight;
    nav.classList.toggle('is-scrolled', y > 8);

    // Current stop: the last section whose top has passed 40% of the viewport.
    let cur = -1;
    stopSecs.forEach((sec, i) => { if (sec && sec.getBoundingClientRect().top < vh * 0.4) cur = i; });
    allStopLinks.forEach((a) => {
      const i = stopIds.indexOf(a.dataset.stop);
      a.classList.toggle('is-here', i === cur);
      a.classList.toggle('is-past', i < cur);
      if (i === cur) a.setAttribute('aria-current', 'location'); else a.removeAttribute('aria-current');
    });
    setNow(names[cur >= 0 ? stopIds[cur] : 'top']);
    if (dotX.length) {
      let fill = 0;
      if (cur >= 0) {
        const sec = stopSecs[cur], nextSec = stopSecs[cur + 1];
        const r = sec.getBoundingClientRect();
        const span = nextSec ? nextSec.getBoundingClientRect().top - r.top : r.height;
        const f = clamp01((vh * 0.4 - r.top) / span);
        const x = cur < dotX.length - 1 ? dotX[cur] + (dotX[cur + 1] - dotX[cur]) * f : dotX[cur];
        fill = x - dotX[0];
      }
      track.style.setProperty('--lf', fill + 'px');
    }

    unfolds.forEach((el) => {
      const r = el.getBoundingClientRect();
      el.style.setProperty('--u', clamp01((vh - r.top) / (vh * 0.55)).toFixed(3));
    });
    if (device && !reduced) {
      const r = device.getBoundingClientRect();
      device.style.setProperty('--t', clamp01((vh - r.top) / (vh * 0.7)).toFixed(3));
    }
  };
  const request = () => { if (!ticking) { ticking = true; requestAnimationFrame(frame); } };
  addEventListener('scroll', request, { passive: true });
  const relayout = () => { measureLine(); request(); };
  addEventListener('resize', relayout);
  new ResizeObserver(relayout).observe(document.body);
  document.fonts && document.fonts.ready.then(relayout);
  relayout();

  // MARK: Headings flip into place word by word

  if (!reduced) {
    const heads = $$('main h2:not(.visually-hidden)');
    heads.forEach((h) => {
      let i = 0;
      const walk = (node) => {
        Array.from(node.childNodes).forEach((n) => {
          if (n.nodeType === 3) {
            const frag = document.createDocumentFragment();
            n.textContent.split(/(\s+)/).forEach((part) => {
              if (!part) return;
              if (/^\s+$/.test(part)) { frag.appendChild(document.createTextNode(part)); return; }
              const w = document.createElement('span');
              w.className = 'w';
              w.style.setProperty('--i', i++);
              w.textContent = part;
              frag.appendChild(w);
            });
            n.replaceWith(frag);
          } else if (n.nodeType === 1 && n.tagName !== 'BR') walk(n);
        });
      };
      h.setAttribute('aria-label', h.textContent.replace(/\s+/g, ' ').trim());
      walk(h);
      h.classList.add('flip');
    });
    const hio = new IntersectionObserver((es) => es.forEach((e) => {
      if (e.isIntersecting) { e.target.classList.add('is-in'); hio.unobserve(e.target); }
    }), { rootMargin: '0px 0px -12% 0px' });
    heads.forEach((h) => hio.observe(h));
  }

  // MARK: Copy commands

  $$('[data-copy]').forEach((btn) => {
    btn.addEventListener('click', async () => {
      const text = $(btn.dataset.copy).textContent;
      const label = btn.querySelector('span');
      try {
        await navigator.clipboard.writeText(text);
        btn.classList.add('is-done');
        label.textContent = 'Copied';
      } catch {
        label.textContent = 'Select and copy';
      }
      setTimeout(() => { btn.classList.remove('is-done'); label.textContent = 'Copy'; }, 1800);
    });
  });
})();
