// Pilot on a phone: the chat this page shows is the one in Pilot's window on the Mac. What
// Pilot is doing arrives as parts (`watch`), a chat's messages are asked for, and everything
// done here is done by Pilot there (`act`). link.js seals all of it.

import { Link, LinkError, cantCheck, forget, kept, pairing, returning, unb64 } from './link.js';
import { MOST, Outgoing, chip, given } from './files.js';
import { Screen, canWatch } from './screen.js';
import { h, icon, markdown } from './words.js';

const app = document.getElementById('app');
const $ = (sel, from = document) => from.querySelector(sel);
const calm = matchMedia('(prefers-reduced-motion: reduce)');
const wide = matchMedia('(min-width: 860px)');

/** What the page knows: the Mac's parts, the chat shown, each chat's messages, what is typed. */
const S = { link: null, sent: null, mac: 'your Mac', parts: {}, boot: '', n: 0, chat: '', msgs: new Map(), drafts: new Map(), files: new Map(), up: false, waiting: null };

const live = () => S.parts.live || { phase: 'Ready', steps: [], busy: false };
const chats = () => S.parts.chats || [];
const chatOf = (name) => chats().find((c) => c.name === name);
const title = (name) => (name === 'Main' ? 'Everything' : name);

// ---- Small things used everywhere.

let toastTimer = 0;
function toast(text, bad = false) {
  let t = $('.toast');
  if (!t) { t = h('div', { class: 'toast', role: 'status' }); document.body.append(t); }
  t.textContent = text;
  t.className = `toast show${bad ? ' bad' : ''}`;
  clearTimeout(toastTimer);
  toastTimer = setTimeout(() => t.classList.remove('show'), bad ? 5000 : 2200);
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

const pad = (n) => String(n).padStart(2, '0');
const clock = (ms) => new Date(ms).toLocaleTimeString([], { hour: 'numeric', minute: '2-digit' });
function day(ms) {
  const d = new Date(ms), now = new Date(), days = Math.round((new Date(now.toDateString()) - new Date(d.toDateString())) / 864e5);
  if (days === 0) return 'Today';
  if (days === 1) return 'Yesterday';
  return d.toLocaleDateString([], days < 7 ? { weekday: 'long' } : { month: 'short', day: 'numeric', ...(d.getFullYear() !== now.getFullYear() && { year: 'numeric' }) });
}
const ago = (ms) => { const d = new Date(ms); return day(ms) === 'Today' ? clock(ms) : Date.now() - ms < 6 * 864e5 ? d.toLocaleDateString([], { weekday: 'short' }) : `${d.getMonth() + 1}/${pad(d.getDate())}`; };

/** Black or white, whichever reads better on a colour. */
function inkOn(hex) {
  const v = [1, 3, 5].map((k) => parseInt(hex.slice(k, k + 2), 16) / 255).map((x) => (x <= 0.03928 ? x / 12.92 : ((x + 0.055) / 1.055) ** 2.4));
  return 0.2126 * v[0] + 0.7152 * v[1] + 0.0722 * v[2] > 0.36 ? '#1d1d1f' : '#ffffff';
}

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
      const got = await S.link.say({ do: 'watch', boot: S.boot, since: S.n }, null, mine.signal);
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
  if (!S.chat || !chatOf(S.chat)) { S.chat = S.parts.here || 'Main'; swapDraft(S.chat); drawLog(true); }
  if (parts.chats) { drawChats(); refresh(); }
  if (parts.live) {
    if (was.busy !== parts.live.busy || was.chat !== parts.live.chat) drawChats();
    drawLive();
  }
  drawHead();
  drawBox();
}

// ---- The page once inside.

function shell() {
  document.body.className = '';
  app.replaceChildren(
    h('nav', { class: 'side', 'aria-label': 'Chats' }, h('div', { class: 'side-top' }, h('h2', {}, 'Pilot')), h('div', { class: 'side-list' }), h('div', { class: 'side-foot' })),
    h('div', { class: 'scrim', onclick: () => side(false) }),
    h('section', { class: 'chat' },
      h('header', { class: 'head' },
        h('button', { type: 'button', class: 'round only-narrow', 'aria-label': 'Chats', onclick: () => side(true) }, icon('menu')),
        h('div', { class: 'head-mid' }, h('h1'), h('p', { class: 'state', role: 'status' })),
        h('div', { class: 'head-end' }, h('button', { type: 'button', class: 'round watch', 'aria-label': 'Watch your Mac’s screen', onclick: watch }, icon('screen')))),
      h('div', { class: 'away', role: 'alert', hidden: true }),
      h('button', { type: 'button', class: 'elsewhere', hidden: true, onclick: () => goTo(live().chat) }),
      h('main', { class: 'log', tabIndex: -1, onscroll: scrolled }, h('div', { class: 'older' }), h('div', { class: 'msgs' }), h('div', { class: 'live' })),
      h('button', { type: 'button', class: 'round to-end', 'aria-label': 'To the newest message', hidden: true, onclick: () => toEnd(true) }, icon('down')),
      composer()));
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
  name.textContent = title(S.chat) || 'Pilot';
  let words = S.up ? (l.busy ? (here ? phaseWords(l) : `Working in ${title(l.chat)}`) : `On ${S.mac}`) : 'Not reachable';
  state.replaceChildren(h('i', { class: `dot ${!S.up ? 'off' : l.asking ? 'ask' : l.busy ? 'busy' : ''}` }), words);
  const wants = l.asking && !here;
  $('.elsewhere').hidden = !wants;
  if (wants) $('.elsewhere').textContent = `Pilot asks something in ${title(l.chat)}`;
  document.title = l.asking ? 'Pilot needs your answer' : l.busy ? 'Pilot is working' : 'Pilot';
  const hex = c?.color || '#c8643f';
  document.documentElement.style.setProperty('--tint', hex);
  document.documentElement.style.setProperty('--on-tint', inkOn(hex));
}

function phaseWords(l) {
  if (l.asking) return 'Needs your answer';
  if (l.phase === 'Working') return `Working · step ${l.steps.length || 1}`;
  return l.phase;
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

function drawChats() {
  const list = $('.side-list');
  if (!list) return;
  const shown = chats().filter((c) => !c.archived);
  list.replaceChildren(h('ul', { class: 'rows' }, shown.map(chatRow)));
}

function chatRow(c) {
  const fresh = c.count > c.read && c.name !== S.chat;
  return h('li', {}, h('button', { type: 'button', class: `row${c.name === S.chat ? ' on' : ''}`, 'aria-current': c.name === S.chat ? 'page' : null, onclick: () => goTo(c.name) },
    h('span', { class: 'badge', style: { background: c.color, color: inkOn(c.color) } }, c.icon || [...title(c.name)][0] || '?'),
    h('span', { class: 'row-text' }, h('b', {}, title(c.name)), h('small', {}, live().busy && live().chat === c.name ? 'Working…' : c.said)),
    h('span', { class: 'row-end' }, c.last ? h('time', {}, ago(c.last)) : null, fresh ? h('i', { class: 'new', 'aria-label': 'New' }) : null)));
}

function goTo(name) {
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
  }
  side(false);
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
    if (S.chat === name) { drawLog(); drawLive(); }
  } catch (e) {
    seen.delete(name);
    if (e.kind === 'gone') ended(e.message);
  }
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
  if (!box) return;
  const stay = !fresh && !atEnd, m = S.msgs.get(S.chat);
  const had = new Map(fresh ? [] : [...box.children].map((el) => [el.dataset.key, el])), next = [];
  let last = '';
  for (const [i, e] of (m?.list || []).entries()) {
    const d = day(e.at);
    if (d !== last) {
      last = d;
      next.push(had.get(`day ${d}`) || h('p', { class: 'day', 'data-key': `day ${d}` }, d));
    }
    const text = JSON.stringify(e) + (i === m.list.length - 1);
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
  return h('article', { class: 'turn' },
    e.from ? h('p', { class: 'note' }, e.watched ? `New in ${e.from}` : `Subagent “${e.from}” finished`) : e.said ? said(e) : null,
    h('div', { class: `pilot${e.ok === false ? ' bad' : ''}` }, markdown(e.answer || 'Done.', copy)),
    under(e, newest));
}

const said = (e) => [e.files?.length ? given(e.files, () => S.link, S.chat, e.at) : null, h('div', { class: 'you' }, e.said)];
const under = () => null;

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
  if (here && l.steps.length) kids.push(steps(l.steps));
  if (here && l.reply) kids.push(h('div', { class: 'pilot' }, markdown(l.reply, copy)));
  else if (here && !l.busy && l.result) kids.push(h('div', { class: 'pilot bad' }, markdown(l.result, copy)));
  else if (!l.asking) kids.push(h('div', { class: 'thinking' }, h('i'), h('i'), h('i'), h('span', {}, l.thought ? lastWords(l.thought) : l.phase === 'Working' ? '' : l.looking || '')));
  if (here && l.asking) kids.push(asked && asked.n === l.ask ? asked.card : (asked = { n: l.ask, card: asking(l) }).card);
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
function asking(l) {
  const card = h('div', { class: 'question', role: 'group', 'aria-label': 'Pilot asks' }, h('p', { role: 'alert' }, l.asking),
    h('div', { class: 'question-row' }, button('Do It', () => reply(true)), button("Don't", () => reply(false), 'plain')));
  const reply = async (yes) => {
    for (const b of card.querySelectorAll('button')) b.disabled = true;
    if (await act({ kind: 'answer', n: l.ask, yes }) === null) for (const b of card.querySelectorAll('button')) b.disabled = false;
  };
  return card;
}

// ---- The box to write in.

function composer() {
  const pick = h('input', { type: 'file', multiple: true, hidden: true, onchange: () => { attach([...pick.files]); pick.value = ''; } });
  const text = h('textarea', { rows: 1, placeholder: 'Message Pilot', 'aria-label': 'Message Pilot', enterKeyHint: 'enter', autocapitalize: 'sentences', oninput: typed, onkeydown: keys, onpaste: (e) => { const f = [...e.clipboardData.files]; if (f.length) { e.preventDefault(); attach(f); } } });
  return h('form', { class: 'box', onsubmit: (e) => { e.preventDefault(); send(); } },
    h('ul', { class: 'tray', 'aria-label': 'Files to send' }),
    h('div', { class: 'box-row' },
      h('button', { type: 'button', class: 'round add', 'aria-label': 'Attach photos, videos or files', onclick: () => pick.click() }, icon('plus')), pick, text, h('button', { type: 'submit', class: 'go', 'aria-label': 'Send' }, icon('up'))));
}

function typed() {
  const t = $('.box textarea');
  S.drafts.set(S.chat, t.value);
  t.style.height = 'auto';
  t.style.height = `${Math.min(t.scrollHeight, 160)}px`;
  drawBox();
}

function keys(e) {
  // With a real keyboard, Return sends, as on the Mac; on a phone it is a new line.
  if (e.key === 'Enter' && !e.shiftKey && !e.isComposing && matchMedia('(hover: hover) and (pointer: fine)').matches) { e.preventDefault(); send(); }
}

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
  drawTray();
}

function drawBox() {
  const go = $('.go');
  if (!go) return;
  const l = live(), stop = l.busy || S.waiting !== null;
  const want = stop ? 'stop' : 'up';
  if (go.dataset.want !== want) {
    go.dataset.want = want;
    go.replaceChildren(icon(want));
    go.classList.toggle('stop', stop);
    go.setAttribute('aria-label', stop ? 'Stop Pilot' : 'Send');
  }
  go.disabled = !S.up || (!stop && !$('.box textarea').value.trim() && !tray().some((o) => !o.error));
}

async function send() {
  const t = $('.box textarea'), text = t.value.trim();
  if (live().busy) { await act({ kind: 'stop' }); return; }
  // Not on its way to Pilot yet: only held for its files.
  if (S.waiting !== null) { S.waiting = null; drawLive(); drawBox(); return; }
  const chat = S.chat, files = tray();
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
  await submit({ kind: 'send', chat, text, files: files.map((o) => o.id) }, S.waiting, () => {
    S.files.delete(chat);
    S.drafts.delete(chat);
    if (S.chat === chat) { t.value = ''; typed(); drawTray(); }
  });
}

/** Sends a command, shown at once; `sent` runs when Pilot has taken it. */
async function submit(what, words, sent = () => {}) {
  S.waiting = words;
  S.openSteps = false;
  atEnd = true;
  drawLive();
  drawBox();
  const ok = await act(what);
  S.waiting = null;
  if (ok !== null) sent();
  drawLive();
  drawBox();
}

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

start();
