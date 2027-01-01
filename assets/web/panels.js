// The page's other views, each a sheet: a chat's settings, the tasks, the subagents, the saved
// commands, what Pilot remembers, the models. `P` is what app.js lends them.

import { h, icon, markdown, plainWords } from './words.js';
import { field, item, menu, sheet, sure, toggle } from './more.js';

let P = null;
export const lend = (p) => { P = p; };

const COLORS = { '#bf5636': 'Clay', '#2f6fdb': 'Blue', '#1f8255': 'Green', '#7c4fd0': 'Purple', '#c23f7a': 'Pink', '#19808c': 'Teal', '#e0a526': 'Amber', '#5b6170': 'Graphite' };
const setup = () => P.parts().setup || {};
const btn = (label, on, kind = 'plain') => h('button', { type: 'button', class: `btn ${kind}`, onclick: on }, label);
const nothing = (text) => h('p', { class: 'nothing' }, text);

/** The models to choose from: `local\tid\tname` lines, as value and name. */
const models = () => (setup().models || []).map((l) => { const [a, b, name] = l.split('\t'); return { to: `${a}\t${b}`, name: name || b }; });
export const modelName = (to) => models().find((m) => m.to === to)?.name || (to || '').split('\t')[1] || 'Model';

// ---- A chat's name, colour and settings.

function look(color, letter) {
  let hex = color;
  const rows = [...new Set([...Object.keys(COLORS), color])].map((c) => h('button', { type: 'button', class: 'swatch', 'aria-label': COLORS[c] || 'Its colour', 'aria-pressed': String(c === hex), style: { background: c, color: c }, onclick: (e) => { hex = c; for (const b of e.currentTarget.parentNode.children) b.setAttribute('aria-pressed', String(b === e.currentTarget)); } }));
  const mark = h('input', { value: letter, placeholder: 'An emoji or a letter', autocomplete: 'off' });
  return { hex: () => hex, icon: () => mark.value.trim(), el: [h('div', { class: 'field' }, h('span', {}, 'Colour'), h('div', { class: 'swatches' }, rows)), field('Icon', mark)] };
}

export function newChat() {
  const used = new Set(P.chats().filter((c) => !c.archived).map((c) => c.color)), all = Object.keys(COLORS);
  const name = h('input', { placeholder: 'What it is about', autocomplete: 'off', autocapitalize: 'sentences' });
  const paint = look(all.find((c, k) => k && !used.has(c)) || all[1], '');
  const s = sheet('New channel', (me) => h('form', { class: 'sheet-body', style: { padding: '0' }, onsubmit: async (e) => {
    e.preventDefault();
    P.expect();
    if (await P.act({ kind: 'new', text: name.value.trim(), color: paint.hex(), icon: paint.icon() }) !== null) me.close(); else P.expect(false);
  } }, field('Name', name), paint.el, h('button', { type: 'submit', class: 'btn primary' }, 'Create')));
  name.focus();
  return s;
}

function editChat(c) {
  const main = c.name === 'Main', paint = look(c.color, c.icon || '');
  const name = h('input', { value: P.title(c.name), autocomplete: 'off', disabled: main });
  const told = h('textarea', { rows: 3, placeholder: 'Like “Prices in euros” or “Answer in French”' }, c.instructions || '');
  const model = h('select', {}, h('option', { value: '' }, 'The one Pilot uses'), models().map((m) => h('option', { value: m.to, selected: m.to === c.model }, m.name)));
  const voice = h('select', {}, [['', 'As in Pilot’s settings'], ['on', 'On'], ['off', 'Off']].map(([v, t]) => h('option', { value: v, selected: v === (c.voice || '') }, t)));
  const own = toggle('A memory of its own', !!c.own_memory, 'What is remembered here stays here.');
  sheet('Channel', (me) => [main ? null : field('Name', name), paint.el, field('What Pilot is told in it', told), field('Model', model), field('Spoken replies on the Mac', voice), main ? null : own.el,
    btn('Save', async () => {
      if (await P.act({ kind: 'change', chat: c.name, name: name.value.trim(), color: paint.hex(), icon: paint.icon(), text: told.value.trim(), model: model.value, voice: voice.value, own_memory: own.box.checked }) === null) return;
      if (!main && name.value.trim() && name.value.trim() !== c.name) P.renamed(c.name);
      me.close();
    }, 'primary')]);
}

/** What can be done with a chat. */
export function chatMenu(name) {
  const c = P.chatOf(name);
  if (!c) return;
  const main = name === 'Main', next = P.parts().next || {};
  menu(P.title(name), () => [
    [{ symbol: 'edit', label: main ? 'Colour, icon and model' : 'Name, colour and model', on: () => editChat(c) },
      { symbol: 'pin', label: c.pinned ? 'Unpin' : 'Pin', on: () => P.act({ kind: 'pin', chat: name, on: !c.pinned }) },
      { symbol: 'folder', label: c.folder ? `In “${c.folder}”` : 'Put in a folder', on: () => folder(c) },
      { symbol: 'branch', label: 'Branch into a new channel', on: () => { P.expect(); P.act({ kind: 'fork', chat: name, at: 0 }); } }],
    [{ symbol: 'share', label: 'Save as Markdown', on: () => exported(name, false) }, { symbol: 'copy', label: 'Copy as Markdown', on: () => exported(name, true) }],
    [{ symbol: 'x', label: 'Clear the messages', danger: true, on: async () => { if (await sure('Clear this channel?', `Its messages are taken away from ${P.title(name)}. The channel stays.`, 'Clear')) { if (await P.act({ kind: 'clear', chat: name }) !== null) P.cleared(name); } } },
      ...(main ? [] : [{ symbol: 'box', label: c.archived ? 'Bring back from the archive' : 'Archive', on: () => archive(c, !c.archived) },
        { symbol: 'trash', label: 'Delete', danger: true, on: async () => {
          if (!await sure(`Delete “${name}”?`, 'The channel and its messages go. You can undo it for a moment.', 'Delete')) return;
          if (await P.act({ kind: 'delete', chat: name }) === null) return;
          if (P.chat() === name) P.goTo('Main');
          P.toast(`Deleted “${name}”`, false, ['Undo', () => P.act({ kind: 'undelete', chat: name })]);
        } }])],
    next.chat === name ? [h('p', { class: 'item sheet-text' }, next.context)] : [],
  ]);
}

async function archive(c, on, certain = false) {
  const got = await P.act({ kind: 'archive', chat: c.name, on, sure: certain });
  if (got === null) return;
  if (typeof got === 'string') { if (await sure(`Archive “${c.name}”?`, `It has ${got}. They go on.`, 'Archive', false)) archive(c, on, true); return; }
  if (on && P.chat() === c.name) P.goTo('Main');
  if (on) P.toast(`Archived “${c.name}”`, false, ['Undo', () => P.act({ kind: 'archive', chat: c.name, on: false })]);
}

function folder(c) {
  const all = [...new Set(P.chats().map((x) => x.folder).filter(Boolean))].sort();
  const to = (me, text) => { me.close(); P.act({ kind: 'folder', chat: c.name, text }); };
  const name = h('input', { placeholder: 'A new folder', autocomplete: 'off' });
  sheet('Folder', (me) => [all.length || c.folder ? h('div', { class: 'group' }, all.map((f) => item(me, { symbol: 'folder', label: f, checked: f === c.folder, on: () => to(me, f) })), c.folder ? item(me, { symbol: 'x', label: 'Out of its folder', on: () => to(me, '') }) : null) : null,
    h('form', { class: 'sheet-body', style: { padding: '0' }, onsubmit: (e) => { e.preventDefault(); if (name.value.trim()) to(me, name.value.trim()); } }, field('Name', name), h('button', { type: 'submit', class: 'btn primary' }, 'Make Folder'))]);
}

export async function exported(name, copied) {
  // The clipboard is only open to a tap: it is given the promise of the words.
  const words = P.say({ do: 'markdown', chat: name, offset: -new Date().getTimezoneOffset() }).then((a) => a.data);
  try {
    if (copied) {
      if (window.ClipboardItem) await navigator.clipboard.write([new ClipboardItem({ 'text/plain': words.then((t) => new Blob([t], { type: 'text/plain' })) })]);
      else await navigator.clipboard.writeText(await words);
      P.toast('Copied');
      return;
    }
    const file = new File([await words], `${P.title(name).replace(/[/\\:]/g, '-')}.md`, { type: 'text/markdown' });
    if (matchMedia('(pointer: coarse)').matches && navigator.canShare?.({ files: [file] })) { await navigator.share({ files: [file] }); return; }
    const src = URL.createObjectURL(file);
    h('a', { href: src, download: file.name }).click();
    setTimeout(() => URL.revokeObjectURL(src), 60000);
  } catch (e) { if (e.name !== 'AbortError') P.toast(e.message || "It couldn't be copied.", true); }
}

// ---- How Pilot works.

export function modeMenu() {
  const set = (text) => () => P.act({ kind: 'mode', text }), s = setup();
  menu('When Pilot asks', () => [[
    { label: 'Ask', note: 'It asks before it sends, deletes or pays.', checked: setup().mode === 'ask', on: set('ask') },
    { label: 'Plan first', note: 'It writes its steps and waits for your yes.', checked: setup().mode === 'plan', on: set('plan') },
    { label: 'Auto', note: s.mode === 'auto' ? (s.auto_away ? 'It goes ahead with what you asked for.' : 'On your Mac only: what you send from here still asks.') : 'Can only be switched on at your Mac.', checked: setup().mode === 'auto', disabled: s.mode !== 'auto', on: set('auto') }]]);
}

/** What a level is called; `on` is a model that is only switched. */
export const levelName = (t) => (t === 'xhigh' ? 'extra high' : t);

/** What `model` does at Pilot's level, and what there is to pick for it (nothing for one that always thinks, or never). */
export const thinkingOf = (model) => setup().levels?.[model] || { at: setup().thinking, levels: ['off', 'low', 'medium', 'high'] };

function thinkingItems(model) {
  const { at, levels, note } = thinkingOf(model);
  if (!levels.length) return note ? [h('p', { class: 'item sheet-text' }, note)] : [];
  return levels.map((t) => ({ label: `Thinking: ${levelName(t)}`, checked: t === at, on: () => P.act({ kind: 'think', text: t }) }));
}

export function modelMenu(chat) {
  menu('Model', () => {
    const s = setup(), own = P.chatOf(chat)?.model;
    return [own ? [h('p', { class: 'item sheet-text' }, `${P.title(chat)} uses ${modelName(own)}. Change that in the channel’s settings.`)] : [],
      models().map((m) => ({ label: m.name, checked: m.to === s.model, on: () => P.act({ kind: 'model', to: m.to }) })),
      thinkingItems(own || s.model)];
  });
}

// ---- Saved commands, and what Pilot remembers.

const lines = (list, symbol, tap, word, drop) => h('div', { class: 'group' }, list.map((t) => h('div', { class: 'item with' }, tap ? h('button', { type: 'button', class: 'item-text', style: { 'text-align': 'left', 'min-height': '36px' }, onclick: () => tap(t) }, h('b', {}, t)) : h('span', { class: 'item-text' }, h('b', {}, t)), h('button', { type: 'button', class: 'round', 'aria-label': `${word} “${t}”`, onclick: () => drop(t) }, icon('trash', 19)))));

export function saved() {
  sheet('Saved', (me) => {
    const all = P.parts().saved || [];
    return all.length ? [h('p', { class: 'sheet-text' }, 'Commands Pilot knows by heart. Tap one to run it.'), lines(all, 'bolt', (t) => { me.close(); P.run(t); }, 'Forget', (t) => P.act({ kind: 'forget_saved', text: t }))] : nothing('Nothing yet. A command that worked twice the same way is kept here.');
  });
}

export function memory() {
  sheet('Memory', () => {
    const all = P.parts().facts || [];
    return all.length ? [h('p', { class: 'sheet-text' }, 'What Pilot keeps in mind in every chat. Tell it “remember that…” to add to it.'), lines(all, 'star', null, 'Forget', (t) => P.act({ kind: 'forget', text: t }))] : nothing('Nothing yet. Tell Pilot “remember that…” and it is kept here.');
  });
}

// ---- Tasks and subagents.

export const working = (s) => ['queued', 'working', 'waiting', 'asking'].includes(s.state);
const tone = (s) => ({ asking: 'ask', done: '', failed: 'bad', stopped: 'idle', queued: 'idle' }[s.state] ?? 'busy');
const doing = (s) => ({ queued: 'Waiting to start', waiting: s.yours ? 'You have its page open' : s.web ? 'Waiting for a page' : 'Waiting for the screen', asking: 'Needs your answer', stopped: 'Stopped', failed: "Didn't finish" }[s.state] || (working(s) ? s.steps.at(-1) || 'Thinking' : plainWords(s.entries.at(-1)?.answer || 'Done')));

/** An always-on agent, which rests between two stretches of work, and how it stands. */
const rests = (s) => s.keeps && !working(s);

export function tasks() {
  sheet('Tasks', (me) => {
    const l = P.live(), subs = P.parts().subs || [], done = P.parts().tasks || [];
    const now = [l.busy && l.said ? line(me, l.asking ? 'ask' : 'busy', l.said, l.asking || l.steps.at(-1)?.text || 'Thinking', l.chat, () => P.goTo(l.chat)) : null, ...subs.filter(working).map((s) => line(me, tone(s), s.name || s.task, doing(s), s.chat, () => sub(s.id)))].filter(Boolean);
    return [h('div', { class: 'group' }, item(me, { symbol: 'crew', label: 'Start a subagent', note: 'It works on its own while Pilot goes on.', on: () => newSub() })),
      ...(now.length ? [h('p', { class: 'group-name' }, 'Now'), h('div', { class: 'group' }, now)] : []),
      ...(subs.some(rests) ? [h('p', { class: 'group-name' }, 'Always on'), h('div', { class: 'group' }, subs.filter(rests).map((s) => line(me, 'idle', s.name || s.task, `${s.when} · ${s.stands}`, s.chat, () => sub(s.id))))] : []),
      ...(subs.some((s) => !working(s) && !s.keeps) ? [h('p', { class: 'group-name' }, 'Subagents'), h('div', { class: 'group' }, subs.filter((s) => !working(s) && !s.keeps).map((s) => line(me, tone(s), s.name || s.task, doing(s), s.chat, () => sub(s.id))))] : []),
      ...(done.length ? [h('p', { class: 'group-name' }, 'Done'), h('div', { class: 'group' }, done.map((t) => line(me, t.ok ? '' : 'bad', t.title, plainWords(t.line), t.chat, () => P.goTo(t.chat, t.at), P.ago(t.at))))] : now.length ? [] : [nothing('What Pilot does for you is listed here.')])];
  });
}

const line = (me, kind, title, note, chat, on, when) => h('button', { type: 'button', class: 'item', onclick: () => { me.close(); on(); } }, h('i', { class: `tone ${kind}` }), h('span', { class: 'item-text' }, h('b', {}, title), h('small', {}, `${P.title(chat)}${when ? `, ${when}` : ''} · ${note}`)));

export function newSub(text = '') {
  const what = h('textarea', { rows: 4, placeholder: 'What should it do?' }, text), reads = toggle('Only reads', false, 'It never clicks or types, so it needn’t wait for the screen.');
  sheet('New subagent', (me) => [field('Task', what), reads.el, btn('Start', async () => { if (what.value.trim() && await P.act({ kind: 'new_sub', chat: P.chat(), text: what.value.trim(), on: reads.box.checked }) !== null) { me.close(); P.toast('A subagent is on it'); } }, 'primary')]);
  what.focus();
}

/** A subagent's conversation: what it was asked, what it did, its question, and a box. */
export function sub(id) {
  const find = () => (P.parts().subs || []).find((s) => s.id === id);
  if (!find()) return;
  const text = h('textarea', { rows: 1, placeholder: 'Write to it', 'aria-label': 'Write to the subagent' });
  const write = h('form', { class: 'write', onsubmit: async (e) => { e.preventDefault(); if (text.value.trim() && await P.act({ kind: 'sub', id, what: 'message', text: text.value.trim() }) !== null) text.value = ''; } }, text, h('button', { type: 'submit', class: 'go', 'aria-label': 'Send' }, icon('up')));
  sheet(find().name || 'Subagent', (me) => {
    const s = find();
    if (!s) { setTimeout(me.close); return nothing('This subagent was removed.'); }
    return [s.keeps ? h('p', { class: 'sheet-text' }, `${s.task} · ${s.when} · ${s.stands}`) : null,
      h('div', {}, s.entries.map((e) => h('article', { class: 'turn' }, s.keeps && e.from ? h('p', { class: 'sheet-text' }, e.from) : h('div', { class: 'you' }, e.said), (e.added || []).flatMap((a) => P.added(a)), e.did?.length ? h('details', {}, h('summary', {}, `Did ${e.did.length} step${e.did.length === 1 ? '' : 's'}`), h('ol', { class: 'steps' }, e.did.map((d) => h('li', {}, h('i', { class: 'mark' }, icon('check', 12)), h('div', {}, d))))) : null, h('div', { class: `pilot${e.ok === false ? ' bad' : ''}` }, markdown(e.answer || 'Done.', P.copy)))),
      working(s) ? h('article', { class: 'turn' }, s.keeps && s.doing === s.task ? null : h('div', { class: 'you' }, s.doing || s.task), (s.added || []).flatMap((a) => P.added(a, true)), s.steps.length ? h('ol', { class: 'steps' }, s.steps.map((d, k) => h('li', { class: k === s.steps.length - 1 ? 'doing' : '' }, h('i', { class: 'mark' }, k === s.steps.length - 1 ? null : icon('check', 12)), h('div', {}, d)))) : null, s.asking ? null : h('p', { class: 'sheet-text' }, s.reply || doing(s))) : null),
    s.asking ? P.question(s.asking, (yes) => P.act({ kind: 'sub', id, what: 'answer', n: s.ask_n, yes })) : null,
    write,
    rests(s) ? h('div', { class: 'sheet-end' }, s.keeps.paused ? btn('Resume', () => P.act({ kind: 'sub', id, what: 'pause', on: true })) : [btn('Work now', () => P.act({ kind: 'sub', id, what: 'wake', on: true })), btn('Pause', () => P.act({ kind: 'sub', id, what: 'pause', on: false }))]) : null,
    h('div', { class: 'sheet-end' }, working(s) ? btn('Stop', () => P.act({ kind: 'sub', id, what: 'stop' }), 'danger') : btn('Remove', async () => { if (await P.act({ kind: 'sub', id, what: 'remove' }) !== null) me.close(); }, 'danger'))];
  });
}
