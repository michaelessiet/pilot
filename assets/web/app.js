// Pilot on a phone: the chat this page shows is the one in Pilot's window on the Mac. What
// Pilot is doing arrives as parts (`watch`), a chat's messages are asked for, and everything
// done here is done by Pilot there (`act`). link.js seals all of it.

import { Link, LinkError, cantCheck, forget, kept, pairing, returning, unb64 } from './link.js';
import { MOST, Outgoing, chip, given } from './files.js';
import { Screen, canWatch } from './screen.js';
import { h, icon, inkOn, markdown, plainWords } from './words.js';
import { anySheet, closeSheets, follow, give, menu, preview, redrawSheets, swipeToReply, touching } from './more.js';
import { chatMenu, exported, lend, levelName, memory, modeMenu, modelMenu, modelName, newChat, newSub, saved, sub, tasks, thinkingOf, working } from './panels.js';

const app = document.getElementById('app');
const $ = (sel, from = document) => from.querySelector(sel);
const calm = matchMedia('(prefers-reduced-motion: reduce)');
const wide = matchMedia('(min-width: 860px)');

/** What the page knows: the Mac's parts, the chat shown, each chat's messages, what is typed. */
const S = { link: null, sent: null, mac: 'your Mac', parts: {}, boot: '', n: 0, chat: '', msgs: new Map(), drafts: new Map(), files: new Map(), up: false, waiting: null, with: new Map(), expecting: null, hits: null, find: '', plan: false, crew: false, adding: [] };

const live = () => S.parts.live || { phase: 'Ready', steps: [], busy: false };
const chats = () => S.parts.chats || [];
const chatOf = (name) => chats().find((c) => c.name === name);
const title = (name) => (name === 'Main' ? 'Everything' : name);
const setup = () => S.parts.setup || {};
const next = () => S.parts.next || {};
const subs = () => S.parts.subs || [];
/** What the next message of a chat goes with: the message it replies to, or the one it edits. */
const withIt = () => S.with.get(S.chat) || {};

// ---- Small things used everywhere.

let toastTimer = 0;
function toast(text, bad = false, does = null) {
  let t = $('.toast');
  if (!t) t = h('div', { class: 'toast', role: 'status' });
  // Over a sheet, only what is in it can be seen.
  ([...document.querySelectorAll('dialog[open]:not(.going)')].at(-1) || document.body).append(t);
  t.replaceChildren(text, ...(does ? [h('button', { type: 'button', onclick: () => { t.classList.remove('show'); does[1](); } }, does[0])] : []));
  t.className = `toast show${bad ? ' bad' : ''}`;
  clearTimeout(toastTimer);
  toastTimer = setTimeout(() => t.classList.remove('show'), does ? 8000 : bad ? 5000 : 2200);
}

async function copy(text, button) {
  try {
    await navigator.clipboard.writeText(text);
    if (button) {
      const was = [...button.childNodes];
      button.replaceChildren(button.classList.contains('mini') ? 'Copied' : icon('check', 18));
      setTimeout(() => button.replaceChildren(...was), 1200);
    } else toast('Copied');
  } catch { toast("It couldn't be copied.", true); }
}
copy.look = preview;

const pad = (n) => String(n).padStart(2, '0');
const clock = (ms) => new Date(ms).toLocaleTimeString([], { hour: 'numeric', minute: '2-digit' });
function day(ms) {
  const d = new Date(ms), now = new Date(), days = Math.round((new Date(now.toDateString()) - new Date(d.toDateString())) / 864e5);
  if (days === 0) return 'Today';
  if (days === 1) return 'Yesterday';
  return d.toLocaleDateString([], days < 7 ? { weekday: 'long' } : { month: 'short', day: 'numeric', ...(d.getFullYear() !== now.getFullYear() && { year: 'numeric' }) });
}
const ago = (ms) => { const d = new Date(ms); return day(ms) === 'Today' ? clock(ms) : Date.now() - ms < 6 * 864e5 ? d.toLocaleDateString([], { weekday: 'short' }) : `${d.getMonth() + 1}/${pad(d.getDate())}`; };

/** Asks Pilot to do something, as its window would; what it answers, or a word on what went wrong. */
async function act(what) {
  // Its name, so that saying it again when the answer was lost doesn't do it twice.
  const key = crypto.randomUUID();
  for (let k = 0; ; k++) {
    try {
      return (await S.link.say({ do: 'act', key, ...what })).data ?? true;
    } catch (e) {
      if (e.kind === 'gone') return ended(e.message);
      if (e.kind === 'away' && k < 2) { await new Promise((r) => setTimeout(r, 800 * (k + 1))); continue; }
      toast(e.message, true);
      return null;
    }
  }
}

// ---- Getting in.

function screen(...kids) {
  document.body.className = 'gate';
  app.replaceChildren(h('main', { class: 'gate-card' }, h('img', { src: 'icon.png', alt: '', width: 84, height: 84 }), ...kids));
}

function button(label, onclick, kind = 'primary', symbol = '') {
  return h('button', { type: 'button', class: `btn ${kind}`, onclick }, symbol ? icon(symbol, 20) : null, label);
}

/** One step the phone's owner confirms: a tap, Face ID, then on. */
function confirming(head, text, label, step, after) {
  const say = h('p', { class: 'gate-note', role: 'status' });
  const go = button(label, async () => {
    go.disabled = true;
    say.textContent = '';
    try { await step(); await after(); } catch (e) {
      go.disabled = false;
      say.textContent = e.message;
      if (e.kind !== 'unsure' && e.kind !== 'away') go.remove();
    }
  }, 'primary', 'face');
  screen(h('h1', {}, head), h('p', {}, text), go, say);
  go.focus();
}

function howToAdd(note = '') {
  screen(h('h1', {}, 'Add this phone'), note ? h('p', { class: 'gate-note' }, note) : null,
    h('ol', { class: 'gate-steps' }, h('li', {}, 'On your Mac, open Pilot’s Settings and choose Phone.'), h('li', {}, 'Press Add a Phone and confirm with Touch ID.'), h('li', {}, 'Point this phone’s camera at the code on the Mac.')));
}

function ended(why) {
  S.screen?.close();
  S.link = null;
  stopWatching();
  forget().catch(() => {});
  howToAdd(why);
  return null;
}

function deviceName() {
  const ua = navigator.userAgent, home = matchMedia('(display-mode: standalone)').matches;
  const kind = /iPhone/.test(ua) ? 'iPhone' : /iPad/.test(ua) || (/Mac/.test(ua) && navigator.maxTouchPoints > 1) ? 'iPad' : /Android/.test(ua) ? (/Mobile/.test(ua) ? 'Android phone' : 'Android tablet') : /Mac/.test(ua) ? 'Mac' : /Windows/.test(ua) ? 'Windows PC' : 'Computer';
  const browser = /CriOS|Chrome/.test(ua) && !/Edg/.test(ua) ? 'Chrome' : /FxiOS|Firefox/.test(ua) ? 'Firefox' : /Edg/.test(ua) ? 'Edge' : 'Safari';
  return home ? kind : `${kind} (${browser})`;
}

async function start() {
  const code = /^#pair=([\w-]{43})$/.exec(location.hash);
  // The secret goes out of the address, and so out of the history, before anything else.
  if (location.hash) history.replaceState(null, '', location.pathname);
  if (code) {
    screen(h('h1', {}, 'One moment'), h('p', {}, 'Finding your Mac…'));
    const cant = await cantCheck();
    if (cant) return howToAdd(cant);
    try {
      const step = await pairing(unb64(code[1]), deviceName());
      return confirming('Add this phone to Pilot?', 'It will be able to do what you can do in Pilot’s chat on your Mac, from anywhere. Confirm that it’s you.', 'Continue with Face ID', step, enter);
    } catch (e) { return howToAdd(e.message); }
  }
  const device = await kept('device').catch(() => null);
  if (device) return enter();
  try {
    const step = await returning();
    if (step) return confirming('Welcome back', 'This browser was added before. Confirm that it’s you to go on.', 'Continue with Face ID', step, enter);
  } catch (e) {
    screen(h('h1', {}, 'Not reachable'), h('p', {}, e.message), button('Try Again', start));
    return null;
  }
  return howToAdd();
}

async function enter() {
  const device = await kept('device');
  S.link = new Link(device);
  S.mac = device.name || 'your Mac';
  shell();
  watching();
}

// ---- News from the Mac.

let watcher = null;

function stopWatching() {
  if (watcher) watcher.abort();
  watcher = null;
}

/** Asks for what changed, again and again, for as long as the page is looked at. */
async function watching() {
  if (watcher || !S.link || document.hidden) return;
  const mine = watcher = new AbortController();
  let wait = 0;
  while (!mine.signal.aborted) {
    try {
      // Back after a gap, everything at once, not whenever there is news.
      const got = await S.link.say({ do: 'watch', boot: S.up ? S.boot : '', since: S.n }, null, mine.signal);
      wait = 0;
      reachable(true);
      if (got.data) {
        S.boot = got.data.boot;
        S.n = got.data.n;
        news(got.data.parts);
      }
    } catch (e) {
      if (mine.signal.aborted) break;
      if (e.kind === 'gone') { ended(e.message); break; }
      reachable(false, e.message);
      wait = Math.min(wait ? wait * 2 : 1000, 15000);
      await new Promise((r) => { const t = setTimeout(r, wait); mine.signal.addEventListener('abort', () => { clearTimeout(t); r(); }, { once: true }); });
    }
  }
  if (watcher === mine) watcher = null;
}

document.addEventListener('visibilitychange', () => { S.screen?.pause(document.hidden); if (document.hidden) stopWatching(); else watching(); });
addEventListener('online', () => { stopWatching(); watching(); });
addEventListener('pageshow', (e) => { if (e.persisted) { stopWatching(); watching(); } });

function reachable(up, why = '') {
  if (up === S.up) return;
  S.up = up;
  const bar = $('.away');
  if (bar) { bar.hidden = up; bar.textContent = up ? '' : why; }
  drawHead();
}

function news(parts) {
  const was = live();
  Object.assign(S.parts, parts);
  // A channel made from here, or branched, or renamed: gone to once it is there.
  if (parts.chats && S.expecting) {
    const made = chats().find((c) => !S.expecting.names.has(c.name));
    if (made) { S.expecting = null; goTo(made.name); } else if (Date.now() > S.expecting.until) S.expecting = null;
  }
  if ((!S.chat || !chatOf(S.chat)) && !(S.expecting && S.chat)) { S.chat = S.parts.here || 'Main'; swapDraft(S.chat); drawLog(true); }
  if (parts.chats) { drawChats(); refresh(); }
  // What came of what was asked for here.
  if (parts.word?.n && S.asked) { S.asked--; toast(parts.word.text, !parts.word.ok); }
  if (parts.subs || parts.tasks) drawWays();
  if (parts.setup || parts.next) { drawOver(); drawLog(); }
  if (parts.live) {
    if (was.busy !== parts.live.busy || was.chat !== parts.live.chat) drawChats();
    drawLive();
    if (was.busy !== parts.live.busy) { drawOver(); drawLog(); }
  }
  drawHead();
  drawBox();
  redrawSheets();
}

// ---- The page once inside.

function shell() {
  document.body.className = '';
  app.replaceChildren(
    h('nav', { class: 'side', 'aria-label': 'Chats' }, h('div', { class: 'side-top' }, h('h2', {}, 'Pilot'), h('button', { type: 'button', class: 'round', 'aria-label': 'New channel', onclick: newChat }, icon('plus'))),
      h('label', { class: 'find' }, icon('search', 18), h('input', { type: 'search', placeholder: 'Search', 'aria-label': 'Search your channels', enterKeyHint: 'search', oninput: (e) => find(e.target.value) })),
      h('ul', { class: 'ways' }), h('div', { class: 'side-list' })),
    h('div', { class: 'scrim', onclick: () => side(false) }),
    h('section', { class: 'chat' },
      h('header', { class: 'head' },
        h('button', { type: 'button', class: 'round only-narrow', 'aria-label': 'Chats', onclick: () => side(true) }, icon('menu')),
        h('div', { class: 'head-mid' }, h('button', { type: 'button', class: 'name', 'aria-haspopup': 'dialog', onclick: () => chatMenu(S.chat) }, h('h1', {}, h('span'), icon('chevdown', 13)), h('p', { class: 'state', role: 'status' }))),
        h('div', { class: 'head-end' }, h('button', { type: 'button', class: 'round watch', 'aria-label': 'Watch your Mac’s screen', onclick: watch }, icon('screen')))),
      h('div', { class: 'away', role: 'alert', hidden: true }),
      h('button', { type: 'button', class: 'elsewhere', hidden: true, onclick: elsewhere }),
      h('main', { class: 'log', tabIndex: -1, onscroll: scrolled }, h('div', { class: 'older' }), h('div', { class: 'msgs' }), h('div', { class: 'live' })),
      composer()));
  swipeChats($('.head'));
  // Read back a little while writing, the keyboard goes.
  let from = 0;
  $('.log').addEventListener('touchstart', (e) => { from = e.touches[0].clientY; }, { passive: true });
  $('.log').addEventListener('touchmove', (e) => { if (e.touches[0].clientY - from > 40) $('.box textarea').blur(); }, { passive: true });
  // The list pushed back to the left goes, as it came.
  const list = $('.side');
  follow(list, true, 80, (way) => way < 0 && !wide.matches, (d) => { list.style.transition = 'none'; list.style.transform = `translateX(${Math.min(0, d)}px)`; }, (d, through) => { list.style.transition = list.style.transform = ''; if (through && d < 0) side(false); });
  drawWays();
  drawHead();
  drawBox();
}

function side(open) {
  document.body.classList.toggle('side-open', open);
  if (open) $('.side button')?.focus({ preventScroll: true });
}

function drawHead() {
  const name = $('.head h1'), state = $('.state');
  if (!name) return;
  const l = live(), c = chatOf(S.chat), here = l.chat === S.chat;
  name.firstChild.textContent = title(S.chat) || 'Pilot';
  let words = S.up ? (l.busy ? (here ? phaseWords(l) : `Working in ${title(l.chat)}`) : `On ${S.mac}`) : 'Not reachable';
  state.replaceChildren(h('i', { class: `dot ${!S.up ? 'off' : l.asking ? 'ask' : l.busy ? 'busy' : ''}` }), words);
  const crew = subs().find((s) => s.state === 'asking'), wants = l.asking && !here;
  $('.elsewhere').hidden = !wants && !crew;
  if (wants || crew) $('.elsewhere').textContent = wants ? `Pilot asks something in ${title(l.chat)}` : `“${crew.name || 'A subagent'}” needs your answer`;
  document.title = l.asking || crew ? 'Pilot needs your answer' : l.busy ? 'Pilot is working' : 'Pilot';
  const hex = c?.color || '#c8643f';
  document.documentElement.style.setProperty('--tint', hex);
  document.documentElement.style.setProperty('--on-tint', inkOn(hex));
}

function phaseWords(l) {
  if (l.asking) return 'Needs your answer';
  if (l.phase === 'Working') return `Working · step ${l.steps.length || 1}`;
  return l.phase;
}

function elsewhere() {
  const l = live(), crew = subs().find((s) => s.state === 'asking');
  if (l.asking && l.chat !== S.chat) goTo(l.chat); else if (crew) sub(crew.id);
}

/** Across the top, from chat to chat, as Safari goes from tab to tab: the name beside comes
 *  in with the finger, and at an end of the list it only gives a little. */
function swipeChats(head) {
  const mid = $('.head-mid', head), log = () => $('.log');
  let beside = null;
  const near = (way) => { const all = ordered(), i = all.findIndex((c) => c.name === S.chat); return i < 0 ? null : all[i - way]; };
  const put = (el, x, back) => { el.classList.toggle('back', back); el.style.transform = x ? `translateX(${x}px)` : ''; };
  const slide = (d, back) => { put($('.name', head), d, back); log().classList.toggle('back', back); log().style.opacity = d ? Math.max(0.35, 1 - Math.abs(d) / mid.offsetWidth) : ''; };
  follow(head, true, 64, () => ordered().length > 1, (d) => {
    const to = near(Math.sign(d)), w = mid.offsetWidth + 24;
    slide(to ? d : give(Math.abs(d), 0) * Math.sign(d), false);
    if (!beside) { beside = h('span', { class: 'beside', 'aria-hidden': 'true' }); mid.append(beside); }
    beside.textContent = to ? title(to.name) : '';
    put(beside, d > 0 ? d - w : d + w, false);
  }, (d, through) => {
    const way = Math.sign(d), to = near(way), w = mid.offsetWidth + 24, was = beside;
    beside = null;
    if (!to || !through) { slide(0, true); if (was) { put(was, -way * w, true); setTimeout(() => was.remove(), 330); } return; }
    put($('.name', head), way * w, true);
    if (was) put(was, 0, true);
    setTimeout(() => { goTo(to.name); slide(0, false); was?.remove(); }, calm.matches ? 0 : 200);
  });
}

// ---- The Mac's screen.

function watch() {
  if (S.screen) { S.screen.close(); return; }
  if (!canWatch()) { toast('Watching needs a newer browser: Safari on iOS 16.4 or later, or Chrome.', true); return; }
  S.screen = new Screen(() => S.link, (why) => {
    S.screen = null;
    document.body.classList.remove('watching');
    $('.watch')?.setAttribute('aria-pressed', 'false');
    if (why) toast(why, true);
  });
  $('.log').before(S.screen.el);
  document.body.classList.add('watching');
  $('.watch').setAttribute('aria-pressed', 'true');
  drawFoot();
  if (atEnd) toEnd();
}

/** Under the screen when it fills the page: what Pilot does, its question, and Stop. */
let footAsk = null;
function drawFoot() {
  if (!S.screen) return;
  const l = live(), last = l.steps[l.steps.length - 1];
  if (l.asking) { if (footAsk?.n !== l.ask) footAsk = { n: l.ask, card: asking(l) }; S.screen.foot.replaceChildren(footAsk.card); return; }
  footAsk = null;
  S.screen.foot.replaceChildren(...(l.busy ? [h('p', {}, last ? last.text : 'Thinking…'), button('Stop', () => act({ kind: 'stop' }), 'danger')] : []));
}

// ---- The list of chats.

/** The chats in the order of the Mac's sidebar: pinned ones, folders, the rest. */
function ordered() {
  const all = chats().filter((c) => !c.archived), by = [...all.filter((c) => !c.place), ...all.filter((c) => c.place).sort((a, b) => a.place - b.place)];
  const folders = [...new Set(by.filter((c) => !c.pinned && c.folder).map((c) => c.folder))].sort();
  return [...by.filter((c) => c.pinned), ...folders.flatMap((f) => by.filter((c) => !c.pinned && c.folder === f)), ...by.filter((c) => !c.pinned && !c.folder)];
}

function drawChats() {
  const list = $('.side-list');
  if (!list || touching()) return;
  if (S.hits) { list.replaceChildren(...found()); return; }
  const kids = [];
  let folder = null, rows = [];
  const flush = () => { if (rows.length) kids.push(h('ul', { class: 'rows' }, rows)); rows = []; };
  for (const c of ordered()) {
    const f = c.pinned ? 'Pinned' : c.folder || '';
    if (f !== folder) { flush(); if (f || folder) kids.push(h('p', { class: 'rows-name' }, f || 'Channels')); folder = f; }
    rows.push(chatRow(c));
  }
  flush();
  const old = chats().filter((c) => c.archived);
  if (old.length) kids.push(h('button', { type: 'button', class: 'rows-name', 'aria-expanded': String(!!S.archived), onclick: () => { S.archived = !S.archived; drawChats(); } }, 'Archived', icon('chevron', 14)), S.archived ? h('ul', { class: 'rows' }, old.map(chatRow)) : '');
  list.replaceChildren(...kids);
}

/** The other places to go: tasks, saved commands, memory. */
function drawWays() {
  const el = $('.ways');
  if (!el) return;
  const asks = subs().filter((s) => s.state === 'asking').length + (live().asking ? 1 : 0), busy = subs().filter(working).length;
  const way = (symbol, label, on, end = null) => h('li', {}, h('button', { type: 'button', class: 'way', onclick: () => { side(false); on(); } }, icon(symbol, 20), h('span', {}, label), end));
  el.replaceChildren(way('steps', 'Tasks', tasks, asks ? h('i', { class: 'count', 'aria-label': `${asks} need your answer` }, asks) : busy ? h('i', { class: 'spin', style: { width: '16px', height: '16px', margin: '0' } }) : null), way('bolt', 'Saved', saved), way('star', 'Memory', memory));
}

let finding = 0;
function find(q) {
  S.find = q.trim();
  clearTimeout(finding);
  if (S.find.length < 2) { S.hits = null; drawChats(); return; }
  S.hits = S.hits || [];
  drawChats();
  finding = setTimeout(async () => {
    try {
      const { data } = await S.link.say({ do: 'search', q });
      if (S.find === q.trim()) { S.hits = data; drawChats(); }
    } catch (e) { toast(e.message, true); }
  }, 180);
}

function found() {
  const q = S.find.toLowerCase(), named = chats().filter((c) => title(c.name).toLowerCase().includes(q)), rows = [];
  if (named.length) rows.push(h('p', { class: 'rows-name' }, 'Channels'), h('ul', { class: 'rows' }, named.map(chatRow)));
  if (S.hits.length) rows.push(h('p', { class: 'rows-name' }, 'Messages'), h('ul', { class: 'rows' }, S.hits.map((x) => h('li', {}, h('button', { type: 'button', class: 'row', onclick: () => goTo(x.chat, x.at) }, h('span', { class: 'row-text' }, h('b', {}, title(x.chat)), h('small', {}, plainWords(x.words))), h('span', { class: 'row-end' }, h('time', {}, ago(x.at))))))));
  return rows.length ? rows : [h('p', { class: 'nothing' }, 'Nothing found.')];
}

function chatRow(c) {
  const fresh = c.count > c.read && c.name !== S.chat;
  return h('li', {}, h('button', { type: 'button', class: `row${c.name === S.chat ? ' on' : ''}`, 'aria-current': c.name === S.chat ? 'page' : null, onclick: () => goTo(c.name), oncontextmenu: (e) => { e.preventDefault(); chatMenu(c.name); } },
    h('span', { class: 'badge', style: { background: c.color, color: inkOn(c.color) } }, c.icon || [...title(c.name)][0] || '?'),
    h('span', { class: 'row-text' }, h('b', {}, title(c.name)), h('small', {}, live().busy && live().chat === c.name ? 'Working…' : c.said)),
    h('span', { class: 'row-end' }, c.last ? h('time', {}, ago(c.last)) : null, fresh ? h('i', { class: 'new', 'aria-label': 'New' }) : null)));
}

function goTo(name, at = 0) {
  if (!chatOf(name)) { toast('That channel is no longer there.', true); return; }
  if (name !== S.chat) {
    const was = S.chat;
    S.chat = name;
    swapDraft(name, was);
    drawLog(true);
    drawLive();
    refresh();
    drawChats();
    drawHead();
    drawBox();
    drawOver();
  }
  side(false);
  if (at) showMessage(at);
}

/** Goes to a message, reading back as far as it takes, and lights it up a moment. */
async function showMessage(at) {
  const chat = S.chat;
  for (let k = 0; k < 40 && S.chat === chat; k++) {
    const m = S.msgs.get(chat), el = $(`.msgs [data-key="${at}"]`);
    if (el) {
      atEnd = false;
      el.scrollIntoView({ block: 'center', behavior: calm.matches ? 'auto' : 'smooth' });
      el.classList.add('flash');
      setTimeout(() => el.classList.remove('flash'), 1500);
      return;
    }
    if (m && (!m.more || m.list[0]?.at < at)) break;
    if (m) await older(); else await new Promise((r) => setTimeout(r, 150));
  }
  if (S.chat === chat) toast('That message is no longer there.', true);
}

// ---- A chat's messages.

const seen = new Map();

/** Asks for the chat's newest messages when the Mac has others than those here. */
async function refresh() {
  const name = S.chat, c = chatOf(name);
  if (!c || !S.link) return;
  const mark = `${c.last}/${c.count}`;
  if (seen.get(name) === mark) return;
  seen.set(name, mark);
  try {
    const { data } = await S.link.say({ do: 'messages', chat: name, before: 0 });
    const old = S.msgs.get(name)?.list || [], first = data.messages[0]?.at ?? Infinity;
    // Older ones read before stay, unless there is nothing older any more (the chat was cleared).
    const before = data.more ? old.filter((m) => m.at < first) : [];
    S.msgs.set(name, { list: [...before, ...data.messages], more: before.length ? S.msgs.get(name).more : data.more });
    if (S.chat === name) { drawLog(); drawLive(); drawOver(); read(); }
  } catch (e) {
    seen.delete(name);
    if (e.kind === 'gone') ended(e.message);
  }
}

/** Tells the Mac that what is here was seen, so that it isn't new there either. */
function read() {
  const c = chatOf(S.chat);
  if (c && c.count > c.read && !document.hidden) S.link.say({ do: 'act', key: crypto.randomUUID(), kind: 'seen', chat: c.name }).catch(() => {});
}

let loading = false;
async function older() {
  const name = S.chat, m = S.msgs.get(name);
  if (loading || !m?.more || !m.list.length) return;
  loading = true;
  const log = $('.log');
  $('.older').replaceChildren(h('i', { class: 'spin' }));
  try {
    const { data } = await S.link.say({ do: 'messages', chat: name, before: m.list[0].at });
    m.list = [...data.messages, ...m.list];
    m.more = data.more;
    if (S.chat === name) {
      // What was on the screen stays where it was.
      const tall = log.scrollHeight, at = log.scrollTop;
      drawLog();
      log.scrollTop = at + log.scrollHeight - tall;
    }
  } catch (e) { toast(e.message, true); }
  $('.older')?.replaceChildren();
  loading = false;
}

let atEnd = true;
function scrolled() {
  const log = $('.log');
  atEnd = log.scrollHeight - log.scrollTop - log.clientHeight < 60;
  $('.to-end').hidden = atEnd;
  if (log.scrollTop < 300) older();
}

function toEnd(smooth = false) {
  const log = $('.log');
  if (log) log.scrollTo({ top: log.scrollHeight, behavior: smooth && !calm.matches ? 'smooth' : 'auto' });
}

/** Draws the messages, each made again only when it changed. */
function drawLog(fresh = false) {
  const box = $('.msgs');
  if (!box || (!fresh && touching())) { if (box) setTimeout(drawLog, 700); return; }
  const stay = !fresh && !atEnd, m = S.msgs.get(S.chat);
  const had = new Map(fresh ? [] : [...box.children].map((el) => [el.dataset.key, el])), next = [];
  let last = '';
  for (const [i, e] of (m?.list || []).entries()) {
    const d = day(e.at);
    if (d !== last) {
      last = d;
      next.push(had.get(`day ${d}`) || h('p', { class: 'day', 'data-key': `day ${d}` }, d));
    }
    const text = JSON.stringify(e) + (i === m.list.length - 1) + (i === m.list.length - 1 && planned(e)) + wide.matches;
    const was = had.get(String(e.at));
    if (was && was.dataset.text === text) next.push(was);
    else { const el = turn(e, i === m.list.length - 1); el.dataset.key = e.at; el.dataset.text = text; next.push(el); }
  }
  if (!next.length && !live().busy) next.push(h('div', { class: 'empty', 'data-key': 'empty' }, h('img', { src: 'icon.png', alt: '', width: 64, height: 64 }), h('p', {}, m ? 'Send Pilot something to do on your Mac.' : '')));
  box.replaceChildren(...next);
  if (!stay) toEnd();
}

/** A command and what came of it. */
function turn(e, newest) {
  const mine = !e.from && e.said ? h('div', { class: 'you' }, e.said) : null, answer = h('div', { class: `pilot${e.ok === false ? ' bad' : ''}` }, markdown(e.shown || e.answer || 'Done.', copy));
  if (mine) swipeToReply(mine, () => replyTo(e, true));
  swipeToReply(answer, () => replyTo(e, false));
  return h('article', { class: 'turn' },
    e.from ? h('p', { class: 'note' }, e.watched ? `New in ${e.from}` : e.agent ? `Agent “${e.from}” has news` : `Subagent “${e.from}” finished`) : null,
    e.reply?.text ? h('button', { type: 'button', class: 'quote', 'aria-label': `In reply to: ${e.reply.text}`, onclick: () => showMessage(e.reply.at) }, e.reply.text) : null,
    e.files?.length ? given(e.files, () => S.link, S.chat, e.at) : null, mine, (e.added || []).flatMap((a) => added(a)), answer, sources(e), newest && planned(e) ? planCard(e) : null, under(e));
}

/** A message sent while Pilot worked, under what Pilot had said by the time it read it. */
function added(a, live) {
  const how = { waiting: 'Delivered · Pilot reads it next', next: 'Delivered · Pilot does it next', unread: 'Not read: Pilot was stopped first', sending: 'Sending…' }[a.state] || (live ? 'Read' : '');
  const names = (a.files || []).map((f) => f.split('/').pop()).join(', ');
  return [a.before ? h('div', { class: 'pilot' }, markdown(a.shown || a.before, copy)) : null, h('div', { class: 'you' }, a.text), names ? h('p', { class: 'how' }, names) : null, how ? h('p', { class: 'how', role: live ? 'status' : null }, how) : null];
}

const planned = (e) => !e.from && !live().busy && !!next().plan && next().plan === e.said;

/** A plan waits for its yes, which covers the steps it names. */
function planCard(e) {
  const chat = S.chat;
  const go = button('Run This Plan', async () => { go.disabled = true; if (await submit({ kind: 'run_plan', chat, at: e.at }, e.said) === null) go.disabled = false; });
  return h('div', { class: 'plan' }, go, button('Not Now', () => act({ kind: 'drop_plan' }), 'plain'));
}

function sources(e) {
  if (!e.sources?.length) return null;
  return h('div', { class: 'sources', 'aria-label': 'Sources' }, e.sources.map((l) => {
    const [name, to] = l.split('\t'), a = inlineLink(to);
    return a ? h('a', { href: a.href, target: '_blank', rel: 'noopener noreferrer', title: to }, icon('link', 15), h('span', {}, name || a.hostname)) : null;
  }));
}
const inlineLink = (to) => { try { const u = new URL(to); return /^https?:$/.test(u.protocol) ? u : null; } catch { return null; } };

/** Under a reply: what Pilot did for it, and what can be done with it. */
function under(e) {
  const mine = !e.from, n = e.did?.length || 0, tool = (symbol, label, on) => h('button', { type: 'button', class: 'tool', 'aria-label': label, title: label, onclick: on }, icon(symbol, 18));
  let list = null;
  const did = n || e.shots ? h('button', { type: 'button', class: 'did', 'aria-expanded': 'false', onclick: () => {
    if (list) { list.remove(); list = null; } else { list = doneSteps(e); row.after(list); }
    did.setAttribute('aria-expanded', String(!!list));
  } }, n ? `Did ${n} step${n === 1 ? '' : 's'}` : 'The screen', icon('chevron', 14)) : null;
  const again = () => resend(e), row = h('div', { class: 'under' }, tool('copy', 'Copy the reply', (x) => copy(e.answer || 'Done.', x.currentTarget)), tool('reply', 'Reply to it', () => replyTo(e, false)),
    ...(wide.matches ? (mine ? [tool('edit', 'Edit your message', () => edit(e)), tool('retry', 'Ask again', again), tool('branch', 'Branch from here', () => branch(e))] : []) : [tool('more', 'More', () => messageMenu(e))]), did, h('span', { class: 'grow' }), e.speed && wide.matches ? h('span', { class: 'speed' }, e.speed) : null, h('time', {}, clock(e.at)));
  return row;
}

function messageMenu(e) {
  const mine = !e.from;
  menu(clock(e.at) + (e.speed ? ` · ${e.speed}` : ''), () => [[{ symbol: 'copy', label: 'Copy the reply', on: () => copy(e.answer || 'Done.') }, ...(mine ? [{ symbol: 'copy', label: 'Copy your message', on: () => copy(e.said) }] : [])],
    [{ symbol: 'reply', label: 'Reply to Pilot’s answer', on: () => replyTo(e, false) }, ...(mine ? [{ symbol: 'reply', label: 'Reply to your message', on: () => replyTo(e, true) }] : [])],
    mine ? [{ symbol: 'edit', label: 'Edit your message', note: 'It is sent again in its place; what came after goes.', disabled: live().busy, on: () => edit(e) }, { symbol: 'retry', label: 'Ask again', note: 'What came after goes.', disabled: live().busy, on: () => resend(e) }, { symbol: 'branch', label: 'Branch from here', note: 'A new channel with the messages up to this one.', on: () => branch(e) }] : []]);
}

function doneSteps(e) {
  const chat = S.chat;
  return h('div', {}, h('ol', { class: 'steps' }, (e.did || []).map((d) => h('li', {}, h('i', { class: 'mark' }, icon('check', 12)), h('div', {}, d)))), e.shots ? shots(e.at, e.shots) : null);
}

/** The pictures of the screen Pilot took: small ones, and each larger at a tap. */
function shots(at, n) {
  return h('div', { class: 'shots' }, Array.from({ length: n }, (_, k) => {
    const b = h('button', { type: 'button', class: 'shot', 'aria-label': `Screen ${k + 1} of ${n}`, onclick: () => shownLarge(at, k, n) }, icon('screen', 24));
    shot(at, k).then((src) => b.replaceChildren(h('img', { src, alt: '' })), () => {});
    return b;
  }));
}

const pictures = new Map();
function shot(at, k, large = false) {
  // Those of the command being done are made anew by the next one.
  const key = `${at || `live ${live().said}`}/${k}/${large}`;
  if (!pictures.has(key)) pictures.set(key, S.link.say({ do: 'shot', at, k, large }).then(({ bytes }) => URL.createObjectURL(new Blob([bytes], { type: 'image/png' }))).catch((e) => { pictures.delete(key); throw e; }));
  return pictures.get(key);
}

function shownLarge(at, first, n) {
  let k = first;
  const img = h('img', { alt: '' }), name = h('b'), box = h('div', { class: 'view-box' }, img);
  const go = async (to) => {
    k = Math.max(0, Math.min(n - 1, to));
    const mine = k;
    name.textContent = `Screen ${k + 1} of ${n}`;
    prev.disabled = k === 0;
    then.disabled = k === n - 1;
    try { img.src = await shot(at, k); const full = await shot(at, k, true); if (mine === k) img.src = full; } catch (e) { toast(e.message, true); }
  };
  const prev = h('button', { type: 'button', class: 'round', 'aria-label': 'Previous', onclick: () => go(k - 1) }, icon('left')), then = h('button', { type: 'button', class: 'round', 'aria-label': 'Next', onclick: () => go(k + 1) }, icon('chevron'));
  const el = h('dialog', { class: 'view', 'aria-label': 'The screen', onclose: () => el.remove(), onkeydown: (e) => { if (e.key === 'ArrowLeft') go(k - 1); if (e.key === 'ArrowRight') go(k + 1); } },
    h('header', {}, h('button', { type: 'button', class: 'round', 'aria-label': 'Close', onclick: () => el.close() }, icon('x')), name, prev, then), box);
  follow(box, true, 60, () => n > 1, (d) => { img.style.transform = `translateX(${d}px)`; }, (d, through) => { img.style.transform = ''; if (through) go(k - Math.sign(d)); });
  document.body.append(el);
  el.showModal();
  go(k);
}

// ---- Replying, editing, asking again.

const cut = (t, n) => { const w = [...t.replace(/\s+/g, ' ').trim()]; return w.length > n ? `${w.slice(0, n - 1).join('')}…` : w.join(''); };

function replyTo(e, mine) {
  S.with.set(S.chat, { reply: { at: e.at, mine, text: cut(mine ? e.said : e.answer || 'Done.', 160) } });
  drawOver();
  $('.box textarea').focus();
}

function edit(e) {
  if (live().busy) { toast('Pilot is still working. Stop it first, or wait.', true); return; }
  S.with.set(S.chat, { edit: e.at, files: e.files?.length || 0, was: S.drafts.get(S.chat) || '' });
  const t = $('.box textarea');
  t.value = e.said;
  typed();
  t.focus();
}

function resend(e) {
  if (live().busy) { toast('Pilot is still working. Stop it first, or wait.', true); return; }
  takeBack(S.chat, e.at);
  submit({ kind: 'send', chat: S.chat, text: e.said, at: e.at }, e.said);
}

/** What the Mac is about to take away goes here at once; `refresh` puts right what it kept. */
function takeBack(chat, at) {
  const m = S.msgs.get(chat);
  if (!m) return;
  m.list = m.list.filter((x) => x.at < at);
  seen.delete(chat);
  if (S.chat === chat) drawLog();
}

function branch(e) {
  expect();
  act({ kind: 'fork', chat: S.chat, at: e.at });
}

/** The channel that is about to appear is the one to go to. */
function expect(on = true) { S.expecting = on ? { names: new Set(chats().map((c) => c.name)), until: Date.now() + 20000 } : null; }

/** The question that is up and its card, kept while it is, so that a tap isn't lost to a redraw. */
let asked = null;

/** What Pilot is doing now, at the end of its chat, until the message it becomes arrives. */
function drawLive() {
  drawFoot();
  const box = $('.live');
  if (!box) return;
  const l = live(), stay = !atEnd, here = l.chat === S.chat;
  const list = S.msgs.get(S.chat)?.list || [], newest = list[list.length - 1];
  // Done, and in the list: the message there says it all.
  const over = !l.busy && (!l.said || (newest && newest.said === l.said.slice(0, 1000)) || !['Done', "Didn't work"].includes(l.phase));
  // On its way from here, to this chat: not yet what Pilot is doing.
  const mineNow = S.waiting !== null && S.sent.chat === S.chat;
  if ((!here || over) && !mineNow) { box.replaceChildren(); return; }
  const words = l.busy && here || !mineNow ? l.said : S.waiting;
  const mine = S.sent && (mineNow || S.sent.words === l.said) ? S.sent.files : [];
  const kids = [mine.length ? h('ul', { class: 'given' }, mine.map((o) => h('li', {}, o.preview ? h('span', { class: 'tile' }, h('img', { src: o.preview, alt: o.name })) : h('span', { class: 'doc' }, icon('file', 18), h('span', {}, o.name))))) : null, h('div', { class: 'you' }, words)];
  // What was sent to it since: read, over what it does now; on its way or waiting, under that.
  const more = here && l.busy ? l.added || [] : [], held = (a) => a.state === 'waiting' || a.state === 'next';
  if (l.busy) S.adding = S.adding.filter((a) => a.chat !== l.chat || !more.some((b) => b.text === a.text && b.at > a.after)); else S.adding = [];
  kids.push(...more.filter((a) => !held(a)).flatMap((a) => added(a, true)));
  if (here && l.steps.length) kids.push(steps(l.steps));
  if (here && l.shots) {
    // Kept while there are no more of them, so that they stay where they were scrolled to.
    const key = `${l.said}/${l.shots}`;
    if (S.shots?.key !== key) S.shots = { key, el: shots(0, l.shots) };
    kids.push(S.shots.el);
  }
  if (here && l.reply) kids.push(h('div', { class: 'pilot' }, markdown(l.reply, copy)));
  else if (here && !l.busy && l.result) kids.push(h('div', { class: 'pilot bad' }, markdown(l.result, copy)));
  else if (!l.asking) kids.push(h('div', { class: 'thinking' }, h('i'), h('i'), h('i'), h('span', {}, l.thought ? lastWords(l.thought) : l.phase === 'Working' ? '' : l.looking || '')));
  if (here && l.asking) kids.push(asked && asked.n === l.ask ? asked.card : (asked = { n: l.ask, card: asking(l) }).card);
  kids.push(...more.filter(held).flatMap((a) => added(a, true)), ...S.adding.filter((a) => a.chat === S.chat).flatMap((a) => added(a, true)));
  box.replaceChildren(h('article', { class: 'turn' }, kids));
  if (!stay) toEnd();
}

const lastWords = (t) => { const w = t.trim().split(/\s+/); return (w.length > 18 ? '…' : '') + w.slice(-18).join(' '); };

function steps(list) {
  const open = list.length > 4 && !S.openSteps ? list.slice(-3) : list;
  return h('ol', { class: 'steps' },
    open.length < list.length ? h('li', {}, h('button', { type: 'button', class: 'link', onclick: () => { S.openSteps = true; drawLive(); } }, `${list.length - open.length} earlier steps`)) : null,
    open.map((s) => h('li', { class: s.mark }, h('i', { class: 'mark', role: 'img', 'aria-label': { doing: 'Now', did: 'Done', missed: "Didn't work" }[s.mark] }, s.mark === 'did' ? icon('check', 12) : s.mark === 'missed' ? icon('x', 12) : null), h('div', {}, s.text, s.output ? h('details', {}, h('summary', {}, 'What it printed'), h('pre', {}, s.output)) : null))));
}

/** Pilot's question, and the two answers. They name the question, so that one that has just
 *  changed on the Mac isn't answered by a tap meant for the one before. */
const asking = (l) => question(l.asking, (yes) => act({ kind: 'answer', n: l.ask, yes }));

function question(text, answer) {
  const card = h('div', { class: 'question', role: 'group', 'aria-label': 'Pilot asks' }, h('p', { role: 'alert' }, text),
    h('div', { class: 'question-row' }, button('Do It', () => reply(true)), button("Don't", () => reply(false), 'plain')));
  const reply = async (yes) => {
    for (const b of card.querySelectorAll('button')) b.disabled = true;
    if (await answer(yes) === null) for (const b of card.querySelectorAll('button')) b.disabled = false;
  };
  return card;
}

// ---- The box to write in.

function composer() {
  const pick = h('input', { type: 'file', multiple: true, hidden: true, onchange: () => { attach([...pick.files]); pick.value = ''; } });
  const text = h('textarea', { rows: 1, placeholder: 'Message Pilot', 'aria-label': 'Message Pilot', enterKeyHint: 'enter', autocapitalize: 'sentences', role: 'combobox', 'aria-autocomplete': 'list', 'aria-expanded': 'false', 'aria-controls': 'offers', oninput: typed, onkeydown: keys, onpaste: (e) => { const f = [...e.clipboardData.files]; if (f.length) { e.preventDefault(); attach(f); } } });
  return h('form', { class: 'box', onsubmit: (e) => { e.preventDefault(); send(); } },
    h('ul', { class: 'tray', 'aria-label': 'Files to send' }),
    h('button', { type: 'button', class: 'round to-end', 'aria-label': 'To the newest message', hidden: true, onclick: () => toEnd(true) }, icon('down')),
    h('div', { class: 'over' }),
    h('div', { class: 'box-row' }, text, pick,
      h('div', { class: 'box-tools' }, h('button', { type: 'button', class: 'round add', 'aria-label': 'Attach, plan first, or hand to a subagent', onclick: () => plusMenu(pick) }, icon('plus')),
        h('button', { type: 'button', class: 'pick mode', 'aria-haspopup': 'dialog', onclick: modeMenu }, h('span'), icon('chevdown', 12)),
        h('button', { type: 'button', class: 'pick model', 'aria-haspopup': 'dialog', onclick: () => modelMenu(S.chat) }, h('span'), icon('chevdown', 12)),
        h('span', { class: 'gap' }), h('span', { class: 'full-ring', role: 'img', hidden: true }, h('i')),
        h('button', { type: 'submit', class: 'go also', 'aria-label': 'Send to Pilot while it works', hidden: true }, icon('up')),
        h('button', { type: 'submit', class: 'go main', 'aria-label': 'Send', onclick: (e) => { if (e.currentTarget.dataset.want === 'stop') { e.preventDefault(); stop(); } } }, icon('up')))));
}

function plusMenu(pick) {
  menu('Add', () => [[{ symbol: 'image', label: 'Photos, videos or files', keep: true, on: (me) => { pick.click(); me.close(); } }],
    [{ symbol: 'steps', label: 'Plan first', note: 'Pilot writes its steps for this message and waits for your yes.', checked: S.plan, on: () => { S.plan = !S.plan; S.crew = false; drawOver(); } },
      { symbol: 'crew', label: 'Hand to a subagent', note: 'It does this message on its own while Pilot goes on.', checked: S.crew, on: () => { S.crew = !S.crew; S.plan = false; drawOver(); drawBox(); } }],
    [{ symbol: 'bolt', label: 'Commands', note: 'Or type /', on: () => { const t = $('.box textarea'); t.value = '/'; t.focus(); typed(); } }]]);
}

/** What stands over the box: what it goes with, a list to pick from, or a few ideas. */
function drawOver() {
  const box = $('.over');
  if (!box) return;
  const w = withIt(), kids = [], strip = (symbol, name, text, off, ...more) => h('div', { class: 'with-it' }, icon(symbol, 18), h('span', {}, h('b', {}, name), text ? h('small', {}, text) : null), more, off ? h('button', { type: 'button', class: 'round', style: { width: '36px', height: '36px' }, 'aria-label': 'Cancel', onclick: off }, icon('x', 16)) : null);
  const drop = () => { const t = $('.box textarea'); if (w.edit) { t.value = w.was; typed(); } S.with.delete(S.chat); drawOver(); };
  const resume = next().resume;
  if (resume && !live().busy && S.chat === next().chat) kids.push(strip('retry', 'This was cut short', resume, () => act({ kind: 'resume', go: false }), button('Go On', () => submit({ kind: 'resume', go: true }, resume), 'primary')));
  if (w.reply) kids.push(strip('reply', w.reply.mine ? 'Replying to your message' : 'Replying to Pilot', w.reply.text, drop));
  if (w.edit) kids.push(strip('edit', 'Editing your message', `What came after it goes when you send it.${w.files ? ` Its ${w.files === 1 ? 'file stays' : 'files stay'}.` : ''}`, drop));
  if (S.plan) kids.push(strip('steps', 'Plan first', 'Pilot writes its steps and waits for your yes.', () => { S.plan = false; drawOver(); }));
  if (S.crew) kids.push(strip('crew', 'For a subagent', 'It works on its own while Pilot goes on.', () => { S.crew = false; drawOver(); drawBox(); }));
  const typedNow = $('.box textarea').value;
  if (S.offers?.list.length) kids.push(offersList());
  else if (!kids.length && !typedNow && !tray().length && !live().busy && S.waiting === null && !S.parts.next?.plan) { const all = ideas(); if (all.length) kids.push(h('div', { class: 'ideas' }, all.map((t) => h('button', { type: 'button', class: 'idea', onclick: () => run(t) }, t)))); }
  box.replaceChildren(...kids);
  $('.box textarea').setAttribute('aria-expanded', String(!!S.offers?.list.length));
  if (atEnd) toEnd();
}

/** What the model suggests to ask next, once it has; else your saved commands, or a start. */
function ideas() {
  const n = next(), newest = S.msgs.get(S.chat)?.list.at(-1);
  if (!S.msgs.get(S.chat)) return [];
  const out = n.ideas?.length && n.ideas_for === S.chat && n.ideas_at === newest?.at ? [...n.ideas] : [];
  for (const t of S.parts.saved || []) if (out.length < 3) out.push(t);
  return out.length ? out : ["What's on my screen?", 'Open my latest download', 'What do you remember about me?'];
}

/** Sends words as they are, not what is in the box. */
const run = (text) => { side(false); if (live().busy) { toast('Pilot is still working. Stop it first, or wait.', true); return; } submit({ kind: 'send', chat: S.chat, text, plan: S.plan }, text); };

// ---- What starts with / or @.

const COMMANDS = [['new', '', 'Start a new channel', () => newChat()], ['search', '', 'Search your channels', () => { side(true); $('.find input').focus(); }],
  ['attach', '', 'Attach photos, videos or files', () => $('.box input[type=file]').click()], ['plan', 'what to do', 'Plan first: Pilot writes its steps and waits for your yes', (t) => { S.plan = true; if (t) say(t); else drawOver(); }],
  ['subagent', 'what to do', 'Hand it to a subagent, which works on its own', (t) => (t ? act({ kind: 'new_sub', chat: S.chat, text: t }).then((ok) => ok && toast('A subagent is on it')) : newSub())],
  ['model', '', 'Use another model', () => modelMenu(S.chat)], ['think', 'off, low, high…', 'How much the model thinks first', async (t) => {
    const { levels, note } = thinkingOf(chatOf(S.chat)?.model || setup().model), l = t.trim().toLowerCase();
    if (!levels.length) { toast(note, true); return; }
    if (await act({ kind: 'think', text: l })) toast(levels.includes(l) ? `Thinking: ${levelName(l)}` : `Thinking: the nearest to ${l} the model has`);
  }],
  ['mode', '', 'When Pilot asks first', () => modeMenu()], ['copy', '', "Copy Pilot's last reply", () => { const e = newestOwn(); if (e) copy(e.answer); }],
  ['edit', '', 'Edit your last message and send it again', () => { const e = newestOwn(); if (e) edit(e); }], ['retry', '', 'Ask the last message again', () => { const e = newestOwn(); if (e) resend(e); }],
  ['fork', '', 'Branch this channel into a new one', () => { expect(); act({ kind: 'fork', chat: S.chat, at: 0 }); }], ['pin', '', 'Pin this channel, or unpin it', () => act({ kind: 'pin', chat: S.chat, on: !chatOf(S.chat).pinned })],
  ['folder', 'name', 'Put this channel in a folder (no name takes it out)', (t) => act({ kind: 'folder', chat: S.chat, text: t })], ['export', '', 'Save this channel as Markdown', () => exported(S.chat, false)],
  ['share', '', 'Copy this channel as Markdown', () => exported(S.chat, true)], ['channel', '', 'This channel’s settings, archive and delete', () => chatMenu(S.chat)], ['stop', '', 'Stop what Pilot is doing', () => act({ kind: 'stop' })],
  ['tasks', '', 'What Pilot and its subagents do and did', () => tasks()], ['schedule', '9:00 what to do', 'Do something at a time every day, on some days (“weekdays at 9 …”), once (“tomorrow at 5pm …”) or every N minutes', (t) => { S.asked = (S.asked || 0) + 1; act({ kind: 'schedule', chat: S.chat, text: t }); }],
  ['watch', 'what to look out for', 'Keep an eye on your mail, calendar or a chat and tell you what is new (“every 30m mail from Ana”)', (t) => { S.asked = (S.asked || 0) + 1; act({ kind: 'watch', text: t }); }],
  ['memory', '', 'What Pilot remembers about you', () => memory()], ['saved', '', 'Your saved commands', () => saved()], ['screen', '', 'Watch your Mac’s screen', () => watch()]];
const newestOwn = () => (S.msgs.get(S.chat)?.list || []).findLast((e) => !e.from);
const commands = () => [...COMMANDS, ...(setup().skills || []).filter((s) => !COMMANDS.some((c) => c[0] === s)).map((s) => [s, 'what to do', `Use the ${s} skill`, (t) => say(`Use the ${s} skill${t ? `: ${t}` : '.'}`)])];

/** What the words typed so far may become, over the box. */
let asks = 0;
async function offer() {
  const t = $('.box textarea'), text = t.value.slice(0, t.selectionStart), mine = ++asks;
  let list = [];
  const slash = /^\/([\w-]*)$/.exec(t.value), at = /(?:^|\s)@("?[^\s"]*|"[^"]*)$/.exec(text);
  if (slash) {
    const q = slash[1].toLowerCase(), rank = (c) => (c[0] === q ? 0 : c[0].startsWith(q) ? 1 : c[0].includes(q) ? 2 : q.length > 2 && c[2].toLowerCase().includes(q) ? 3 : 9);
    list = commands().map((c, k) => [rank(c), k, c]).filter((x) => x[0] < 9).sort((a, b) => a[0] - b[0] || a[1] - b[1]).slice(0, q ? 7 : 40).map(([, , c]) => ({ name: `/${c[0]}${c[1] ? ` ${c[1]}` : ''}`, note: c[2], take: () => { if (c[1]) put(`/${c[0]} `); else { put(''); c[3](''); } } }));
  } else if (at) {
    const word = at[1].replace(/^"/, ''), q = word.toLowerCase(), from = text.length - at[1].length - 1;
    const as = (w, note) => ({ name: w, note, take: () => { const more = /\/"?$/.test(w); put(`${t.value.slice(0, from)}${w}${more ? '' : ' '}${t.value.slice(text.length)}`, from + w.length + (more ? 0 : 1) - (w.endsWith('/"') ? 1 : 0)); } });
    if (/^[/~]/.test(word)) {
      try { list = (await S.link.say({ do: 'path', typed: word })).data.map((l) => as(...l.split('\t'))); } catch { /* typed on */ }
      if (mine !== asks) return;
    } else {
      list = [['@clipboard', 'What your Mac copied last'], ['@screen', 'A picture of your Mac’s screen now'], ['@memory', 'What Pilot remembers about you']].filter((x) => x[0].slice(1).startsWith(q)).map((x) => as(...x));
      const cq = q.replace(/^chat:/, '');
      for (const c of chats()) if (c.name !== S.chat && c.name.toLowerCase().includes(cq)) list.push(as(`@chat:${/\s/.test(c.name) ? `"${c.name}"` : c.name}`, 'Channel'));
      if (!q) list.push({ name: '@~/', note: 'A file on your Mac', take: () => put(`${t.value.slice(0, from)}@~/${t.value.slice(text.length)}`, from + 3) });
      list = list.slice(0, 7);
    }
  }
  S.offers = list.length ? { list, at: 0 } : null;
  drawOver();
}

function put(text, at = text.length) {
  const t = $('.box textarea');
  t.value = text;
  t.focus();
  t.setSelectionRange(at, at);
  typed();
}

function offersList() {
  const o = S.offers;
  return h('div', { class: 'offers', id: 'offers', role: 'listbox' }, o.list.map((x, k) => h('button', { type: 'button', class: 'offer', role: 'option', tabIndex: -1, 'aria-selected': String(k === o.at), onpointerdown: (e) => { if (e.pointerType === 'mouse') e.preventDefault(); }, onclick: x.take }, h('b', {}, x.name), x.note ? h('small', {}, x.note) : null)));
}

/** A message that is one of Pilot's commands is done at once; whether it was one. */
function commanded(text) {
  const m = /^\/([\w-]+)(?:\s+([\s\S]*))?$/.exec(text), c = m && commands().find((x) => x[0] === m[1].toLowerCase());
  if (!c) return false;
  put('');
  $('.box textarea').blur();
  c[3]((m[2] || '').trim());
  return true;
}

function typed() {
  const t = $('.box textarea');
  S.drafts.set(S.chat, t.value);
  t.style.height = 'auto';
  t.style.height = `${Math.min(t.scrollHeight, 160)}px`;
  drawBox();
  offer();
}

function keys(e) {
  if (S.offers && offerKeys(e)) { e.preventDefault(); return; }
  // With a real keyboard, Return sends, as on the Mac; on a phone it is a new line.
  if (e.key === 'Enter' && !e.shiftKey && !e.isComposing && matchMedia('(hover: hover) and (pointer: fine)').matches) { e.preventDefault(); send(); }
}

/** The list over the box by the keyboard. */
function offerKeys(e) {
  const o = S.offers, by = { ArrowDown: 1, ArrowUp: -1 }[e.key];
  if (by) { o.at = (o.at + by + o.list.length) % o.list.length; drawOver(); $('.offer[aria-selected=true]')?.scrollIntoView({ block: 'nearest' }); return true; }
  if (e.key === 'Escape') { S.offers = null; drawOver(); e.stopPropagation(); return true; }
  if ((e.key === 'Enter' && !e.shiftKey && !e.isComposing) || e.key === 'Tab') {
    // A command written whole is done, not completed.
    o.list[o.at].take();
    return true;
  }
  return false;
}

// With a keyboard, as on the Mac: Esc stops Pilot, and ⌘K lists the commands.
addEventListener('keydown', (e) => {
  if (!S.link || anySheet() || $('dialog[open]')) return;
  if (e.key === 'Escape' && !e.defaultPrevented) {
    if (S.screen?.isFull) S.screen.full(false);
    else if (document.body.classList.contains('side-open')) side(false);
    else if (live().busy) act({ kind: 'stop' });
  }
  if (e.key.toLowerCase() === 'k' && (e.metaKey || e.ctrlKey)) { e.preventDefault(); put('/'); }
});

const tray = () => S.files.get(S.chat) || [];

function attach(files) {
  const mine = tray(), room = MOST - mine.length;
  if (files.length > room) toast(`A message takes ${MOST} files at most.`, true);
  const chat = S.chat;
  S.files.set(chat, [...mine, ...files.slice(0, Math.max(room, 0)).map((f) => new Outgoing(f, () => S.link, () => { if (S.chat === chat) { drawTray(); drawBox(); } }))]);
  drawTray();
  drawBox();
}

function drawTray() {
  const box = $('.tray');
  if (!box) return;
  const mine = tray();
  for (const el of [...box.children]) if (!mine.includes(el.file)) el.remove();
  for (const o of mine) {
    const was = [...box.children].find((el) => el.file === o), now = chip(o, () => {
      o.drop();
      S.files.set(S.chat, tray().filter((x) => x !== o));
      drawTray();
      drawBox();
    });
    now.file = o;
    // Only a new one comes in with a movement; one that goes on is changed in place.
    if (was) { now.classList.add('still'); was.replaceWith(now); } else box.append(now);
  }
  if (atEnd) toEnd();
}

// Files dropped on the page from a computer.
let over = 0;
const carries = (e) => S.link && e.dataTransfer?.types.includes('Files');
addEventListener('dragenter', (e) => { if (carries(e)) { over++; document.body.classList.add('dropping'); } });
addEventListener('dragleave', (e) => { if (carries(e) && --over <= 0) { over = 0; document.body.classList.remove('dropping'); } });
addEventListener('dragover', (e) => { if (carries(e)) e.preventDefault(); });
addEventListener('drop', (e) => { if (carries(e)) { e.preventDefault(); over = 0; document.body.classList.remove('dropping'); attach([...e.dataTransfer.files]); } });

function swapDraft(to) {
  const t = $('.box textarea');
  if (!t) return;
  t.value = S.drafts.get(to) || '';
  t.style.height = 'auto';
  t.style.height = `${Math.min(t.scrollHeight, 160)}px`;
  S.offers = null;
  drawTray();
  drawOver();
}

const MODES = { ask: 'Ask', plan: 'Plan first', auto: 'Auto' };

function drawBox() {
  const go = $('.box .go.main'), also = $('.box .go.also');
  if (!go) return;
  const s = setup(), mode = $('.pick.mode'), model = $('.pick.model'), ring = $('.full-ring'), n = next();
  mode.firstChild.textContent = MODES[s.mode] || 'Ask';
  mode.classList.toggle('set', !!s.mode && s.mode !== 'ask');
  mode.setAttribute('aria-label', `When Pilot asks: ${MODES[s.mode] || 'Ask'}`);
  model.firstChild.textContent = modelName(chatOf(S.chat)?.model || s.model);
  model.setAttribute('aria-label', `Model: ${model.firstChild.textContent}`);
  ring.hidden = n.chat !== S.chat || !n.share;
  ring.title = n.context || '';
  ring.setAttribute('aria-label', n.context || '');
  ring.style.setProperty('--share', n.share || 0);
  const l = live(), stop = (l.busy || S.waiting !== null) && !S.crew;
  const want = stop ? 'stop' : 'up';
  if (go.dataset.want !== want) {
    go.dataset.want = want;
    go.replaceChildren(icon(want));
    go.classList.toggle('stop', stop);
    go.setAttribute('aria-label', stop ? 'Stop Pilot' : 'Send');
  }
  // Beside Stop, which keeps its place: a tap meant to stop never sends.
  also.hidden = !steers() || !written();
  also.disabled = !S.up;
  $('.box textarea').placeholder = steers() ? 'Message Pilot while it works' : 'Message Pilot';
  go.disabled = !S.up || (!stop && !$('.box textarea').value.trim() && !tray().some((o) => !o.error));
}

const written = () => !!$('.box textarea').value.trim() || tray().some((o) => !o.error);

/** Whether what is written goes to the command Pilot is on: it runs in this chat. */
const steers = () => live().busy && live().phase !== 'Listening' && live().chat === S.chat && !S.crew && !withIt().edit;

function stop() {
  if (live().busy) return act({ kind: 'stop' });
  // Not on its way to Pilot yet: only held for its files.
  if (S.waiting !== null) { S.waiting = null; drawLive(); drawBox(); }
}

/** Sends a message to the running command: shown at once, and back in the box if it didn't get there. */
async function steer(text) {
  const t = $('.box textarea'), chat = S.chat, files = tray(), w = withIt(), l = live();
  if (files.some((o) => o.error)) { toast('Take off the file that couldn\u2019t be sent first.', true); return; }
  const words = text || (files.length === 1 ? 'Look at this.' : 'Look at these.');
  const one = { chat, text: words, files: files.map((o) => o.name), state: 'sending', after: (l.added || []).at(-1)?.at || 0 };
  const what = { kind: 'send', chat, text };
  if (l.asking) what.ask = l.ask;
  if (w.reply) what.reply = w.reply;
  S.adding.push(one);
  S.with.delete(chat); S.files.delete(chat); S.drafts.delete(chat);
  t.value = '';
  typed(); drawTray(); drawOver();
  atEnd = true;
  drawLive();
  const whole = await Promise.all(files.map((o) => o.whole));
  what.files = files.map((o) => o.id);
  if (whole.every(Boolean) && await act(what) !== null) return;
  S.adding = S.adding.filter((a) => a !== one);
  S.files.set(chat, [...files, ...(S.files.get(chat) || [])]);
  if (w.reply) S.with.set(chat, w);
  const now = S.drafts.get(chat);
  S.drafts.set(chat, now ? `${text}\n${now}` : text);
  if (S.chat === chat) { t.value = S.drafts.get(chat); typed(); drawTray(); drawOver(); }
  drawLive();
}

async function send() {
  const t = $('.box textarea'), text = t.value.trim();
  if (S.crew && text) {
    // Pilot goes on; this one works beside it.
    if (await act({ kind: 'new_sub', chat: S.chat, text }) !== null) { S.crew = false; S.drafts.delete(S.chat); put(''); t.blur(); toast('A subagent is on it'); }
    return;
  }
  if (commanded(text)) return;
  if (live().busy) {
    if (!text && !tray().length) return;
    if (steers()) await steer(text); else toast(withIt().edit ? 'Pilot is still working. Stop it first, or wait.' : `Pilot is still working in ${title(live().chat)}. Your message stays here.`, true);
    return;
  }
  if (S.waiting !== null) return;
  const chat = S.chat, files = tray(), w = withIt();
  if (!text && !files.length) return;
  if (files.some((o) => o.error)) { toast('Take off the file that couldn\u2019t be sent first.', true); return; }
  S.waiting = text || (files.length === 1 ? 'Look at this.' : 'Look at these.');
  S.sent = { words: S.waiting, files, chat };
  atEnd = true;
  drawLive();
  drawBox();
  // What is still on its way goes first.
  const all = await Promise.all(files.map((o) => o.whole));
  if (S.waiting === null) return;
  if (!all.every(Boolean)) { S.waiting = null; drawLive(); drawBox(); return; }
  const what = { kind: 'send', chat, text, files: files.map((o) => o.id), plan: S.plan };
  if (w.edit) what.at = w.edit;
  if (w.reply) what.reply = w.reply;
  await submit(what, S.waiting, () => {
    if (w.edit) takeBack(chat, w.edit);
    S.plan = false;
    S.with.delete(chat);
    S.files.delete(chat);
    S.drafts.delete(chat);
    if (S.chat === chat) { t.value = ''; typed(); drawTray(); }
  });
}

/** Sends a command, shown at once; `sent` runs when Pilot has taken it. */
async function submit(what, words, sent = () => {}) {
  if (S.waiting !== words) S.sent = { words, files: [], chat: what.chat || S.chat };
  S.waiting = words;
  S.openSteps = false;
  atEnd = true;
  drawLive();
  drawBox();
  drawOver();
  const ok = await act(what);
  S.waiting = null;
  if (ok !== null) sent(); else { seen.delete(what.chat); refresh(); }
  drawLive();
  drawBox();
  drawOver();
  return ok;
}

/** Sends words as the box would, with what stands over it. */
function say(text) { put(text); return send(); }

// The keyboard covers part of the page on an iPhone, which tells only this of it.
if (window.visualViewport) {
  const fit = () => {
    document.documentElement.style.setProperty('--seen', `${visualViewport.height}px`);
    if (visualViewport.offsetTop) scrollTo(0, 0);
    if (atEnd) toEnd();
  };
  visualViewport.addEventListener('resize', fit);
  visualViewport.addEventListener('scroll', fit);
  fit();
}

lend({ added, parts: () => S.parts, chats, chatOf, title, live, act, goTo, toast, copy, ago, run, question, expect, say: (what) => S.link.say(what), chat: () => S.chat,
  // A channel by another name: its words, files and place on the page go along.
  renamed: (was) => { if (S.chat === was) S.expecting = { names: new Set(chats().map((c) => c.name)), until: Date.now() + 20000 }; S.msgs.delete(was); seen.delete(was); },
  cleared: (name) => { S.msgs.set(name, { list: [], more: false }); seen.delete(name); if (S.chat === name) drawLog(true); } });
wide.addEventListener('change', () => { if (S.link) { closeSheets(); drawLog(); } });

start();
