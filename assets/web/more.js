// What the page is built with beside the chat itself: sheets, menus, a finger's swipes, and the
// live preview of a page Pilot wrote.

import { h, icon } from './words.js';

const calm = matchMedia('(prefers-reduced-motion: reduce)');
let open = [];

/** A sheet from the bottom of a phone, or a card in the middle of a larger screen. `draw`
 *  gives what is in it, and is asked again by `redraw` when the Mac has news. */
export function sheet(title, draw, { tall = false, done = () => {} } = {}) {
  const body = h('div', { class: 'sheet-body' });
  const el = h('dialog', { class: `sheet${tall ? ' tall' : ''}`, 'aria-label': title },
    h('header', { class: 'sheet-head' }, h('h2', {}, title), h('button', { type: 'button', class: 'round', 'aria-label': 'Close', onclick: () => close() }, icon('x', 20))), body);
  let over = false;
  const gone = () => { if (el.isConnected) el.remove(); open = open.filter((s) => s !== me); done(); };
  const close = () => {
    if (over) return;
    over = true;
    if (calm.matches) { el.close(); return; }
    el.classList.add('going');
    setTimeout(() => el.close(), 200);
  };
  const me = { el, body, close, redraw: () => {
    // What is being typed in stays.
    if (el.contains(document.activeElement) && /^(INPUT|TEXTAREA|SELECT)$/.test(document.activeElement.tagName)) return;
    const at = body.scrollTop;
    body.replaceChildren(...[draw(me)].flat(9).filter(Boolean));
    body.scrollTop = at;
  } };
  body.append(...[draw(me)].flat(9).filter(Boolean));
  el.addEventListener('close', gone);
  el.addEventListener('cancel', (e) => { e.preventDefault(); close(); });
  el.addEventListener('click', (e) => { if (e.target === el) close(); });
  document.body.append(el);
  el.showModal();
  open.push(me);
  // Pulled down by its top, it goes.
  follow($('.sheet-head', el), false, 90, () => true, (d) => { el.style.transform = d > 0 ? `translateY(${d}px)` : ''; }, (d, through) => {
    if (through && d > 0) { el.style.setProperty('--from', `${d}px`); el.style.transform = ''; close(); } else { el.classList.add('back'); el.style.transform = ''; setTimeout(() => el.classList.remove('back'), 300); }
  });
  return me;
}

const $ = (sel, from) => from.querySelector(sel);

export const redrawSheets = () => { for (const s of open) s.redraw(); };
export const closeSheets = () => { for (const s of [...open]) s.close(); };
export const anySheet = () => open.length > 0;

/** One line of a menu: what it does, and a tick when it is what is chosen. */
export function item(me, { label, note, symbol, on, checked, danger, disabled, keep }) {
  return h('button', { type: 'button', class: `item${danger ? ' danger' : ''}`, disabled, 'aria-pressed': checked === undefined ? null : String(!!checked), onclick: () => { if (!keep) me.close(); on(me); } },
    symbol ? icon(symbol, 21) : null, h('span', { class: 'item-text' }, h('b', {}, label), note ? h('small', {}, note) : null), checked ? icon('check', 20) : null);
}

/** A menu: groups of lines, each group an array. */
export const menu = (title, groups) => sheet(title, (me) => groups().filter((g) => g.length).map((g) => h('div', { class: 'group' }, g.filter(Boolean).map((x) => (x instanceof Node ? x : item(me, x))))));

/** Asks before something that can't be taken back, or not easily. */
export function sure(title, text, label, danger = true) {
  return new Promise((yes) => {
    let said = false;
    const s = sheet(title, (me) => [h('p', { class: 'sheet-text' }, text), h('div', { class: 'sheet-end' },
      h('button', { type: 'button', class: 'btn plain', onclick: () => me.close() }, 'Cancel'),
      h('button', { type: 'button', class: `btn ${danger ? 'danger' : 'primary'}`, onclick: () => { said = true; me.close(); } }, label))], { done: () => yes(said) });
    $('.sheet-end .btn', s.el)?.focus();
  });
}

/** A line of a form: its name over its field. */
export const field = (label, control, note) => h('label', { class: 'field' }, h('span', {}, label), control, note ? h('small', {}, note) : null);

export function toggle(label, on, note) {
  const box = h('input', { type: 'checkbox', checked: on, role: 'switch' });
  return { box, el: h('label', { class: 'field toggle' }, h('span', {}, h('b', {}, label), note ? h('small', {}, note) : null), box) };
}

// ---- Gestures. Each does what a button does too, and none sends, stops or answers anything.
// The browser keeps scrolling up and down (`touch-action`), so a finger that goes that way is
// never taken from it; a mouse still selects text.

let held = false;
export const touching = () => held || !!(getSelection() && !getSelection().isCollapsed);

/** Follows one finger over `on` once it has gone 10 points `across` (or down). `begin` says
 *  whether to, given which way; `move` is told how far; `end` how far, and whether it goes
 *  through: past `far`, or flicked. A finger from the very edge is the browser's own swipe. */
export function follow(on, across, far, begin, move, end) {
  let id = null, x = 0, y = 0, going = false, d = 0, trail = [], ended = 0;
  const stop = (through) => { if (id === null) return; const was = going; id = null; going = held = false; if (was) end(d, through); };
  on.addEventListener('pointerdown', (e) => {
    if (e.pointerType !== 'touch' || id !== null) { if (e.pointerType === 'touch') stop(false); return; }
    if (across && (e.clientX < 24 || e.clientX > innerWidth - 24)) return;
    id = e.pointerId; x = e.clientX; y = e.clientY; d = 0; trail = [[e.timeStamp, 0]];
  });
  on.addEventListener('pointermove', (e) => {
    if (e.pointerId !== id) return;
    const dx = e.clientX - x, dy = e.clientY - y, along = across ? dx : dy, other = across ? dy : dx;
    if (!going) {
      if (Math.hypot(dx, dy) < 10) return;
      if (Math.abs(along) < Math.abs(other) * 1.5 || !(getSelection()?.isCollapsed ?? true) || !begin(Math.sign(along), e)) { id = null; return; }
      going = held = true;
      on.setPointerCapture(id);
    }
    d = along;
    trail.push([e.timeStamp, d]);
    while (trail.length > 2 && e.timeStamp - trail[0][0] > 100) trail.shift();
    move(d);
  });
  on.addEventListener('pointerup', (e) => {
    if (e.pointerId !== id) return;
    const a = trail[0], b = trail[trail.length - 1], speed = b[0] > a[0] ? (b[1] - a[1]) / (b[0] - a[0]) : 0, way = Math.sign(d) || 1;
    if (going) ended = Date.now();
    stop((d * way >= far && speed * way > -0.2) || (d * way >= 28 && speed * way > 0.5));
  });
  on.addEventListener('pointercancel', (e) => { if (e.pointerId === id) stop(false); });
  // A swipe isn't a tap on what it started on.
  on.addEventListener('click', (e) => { if (Date.now() - ended < 300) { e.stopPropagation(); e.preventDefault(); } }, true);
}

const FAR = 64;
/** Past where it goes through, it gives way less. */
export const give = (d, far = FAR) => (d <= far ? d : far + (d - far) * 0.3);

/** A message pushed to the right is replied to; an arrow behind it fills in once it would be. */
export function swipeToReply(bubble, reply) {
  let mark = null, armed = false;
  const show = (d, back) => {
    const share = Math.min(1, d / FAR);
    bubble.classList.toggle('back', back);
    bubble.style.transform = d ? `translateX(${d}px)` : '';
    if (!mark) return;
    mark.classList.toggle('back', back);
    mark.style.opacity = share;
    mark.style.transform = `scale(${0.5 + share / 2})`;
  };
  follow(bubble, true, FAR, (way, e) => {
    // What scrolls sideways by itself (a table, code) does so first.
    for (let el = e.target; el && el !== bubble; el = el.parentElement) if (el.scrollWidth > el.clientWidth + 1 && el.scrollLeft > 0) return false;
    if (way < 0) return false;
    mark = h('span', { class: 'swipe-mark', 'aria-hidden': 'true' }, icon('reply', 18));
    mark.style.top = `${bubble.offsetTop + bubble.offsetHeight / 2 - 17}px`;
    bubble.before(mark);
    return true;
  }, (d) => {
    const on = d >= FAR;
    if (on !== armed) { armed = on; mark?.classList.toggle('on', on); if (on) navigator.vibrate?.(8); }
    show(Math.max(0, give(d)), false);
  }, (d, through) => {
    armed = false;
    show(0, true);
    const was = mark;
    mark = null;
    setTimeout(() => was?.remove(), 320);
    if (through) reply();
  });
}

// ---- A page or a picture in a reply, live.

/** Shows it on a sheet of its own. */
export function preview(text, kind) {
  const title = /<title>([^<]+)<\/title>/i.exec(text)?.[1].trim() || (kind === 'page' ? 'Page' : 'Picture');
  // Its own origin, with no way to this page or to the network: /preview's headers say so.
  const frame = h('iframe', { class: 'preview', title, sandbox: 'allow-scripts', src: '/preview' });
  const ready = (e) => {
    if (e.source !== frame.contentWindow) return;
    removeEventListener('message', ready);
    frame.contentWindow.postMessage(kind === 'page' ? text : `<!doctype html><meta name="viewport" content="width=device-width"><style>body{margin:0;min-height:100vh;display:grid;place-items:center;background:#fff}svg{max-width:100vw;max-height:100vh}</style>${text}`, '*');
  };
  addEventListener('message', ready);
  const s = sheet(title, () => frame, { tall: true, done: () => removeEventListener('message', ready) });
  s.redraw = () => {};
}
