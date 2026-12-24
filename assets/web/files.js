// Files on their way to the Mac with a message, a piece at a time, and files of messages
// brought back from it. Every piece is a sealed message like any other (link.js).

import { h, icon } from './words.js';

const PIECE = 1000000;
/** As pilot/inbox.uni has it. */
const LARGEST = 500000000;
export const MOST = 12;

const KINDS = { image: ['jpg', 'jpeg', 'png', 'gif', 'webp', 'heic', 'heif', 'bmp', 'tiff'], video: ['mov', 'mp4', 'm4v', 'webm', 'mkv', 'avi'] };
const TYPES = { jpg: 'image/jpeg', jpeg: 'image/jpeg', png: 'image/png', gif: 'image/gif', webp: 'image/webp', heic: 'image/heic', mov: 'video/quicktime', mp4: 'video/mp4', m4v: 'video/mp4', webm: 'video/webm' };
const ending = (name) => (/\.([^./]+)$/.exec(name)?.[1] || '').toLowerCase();
export const nameOf = (path) => path.replace(/\/+$/, '').split('/').pop() || path;
export const kindOf = (name) => (KINDS.image.includes(ending(name)) ? 'image' : KINDS.video.includes(ending(name)) ? 'video' : 'file');
export const sizeWords = (n) => (n < 1000 ? `${n} B` : n < 1e6 ? `${Math.round(n / 1000)} KB` : n < 1e9 ? `${(n / 1e6).toFixed(1)} MB` : `${(n / 1e9).toFixed(1)} GB`);
const rest = (ms) => new Promise((r) => setTimeout(r, ms));

/** Two at a time: enough to fill a phone's connection, and the chat still gets through. */
let busy = 0;
const queue = [];
async function turn(work) {
  if (busy >= 2) await new Promise((r) => queue.push(r));
  busy++;
  try { return await work(); } finally { busy--; queue.shift()?.(); }
}

/** A file being sent. `changed` is called as it goes; `whole` settles when it is there. */
export class Outgoing {
  constructor(file, link, changed) {
    this.id = [...crypto.getRandomValues(new Uint8Array(16))].map((b) => b.toString(16).padStart(2, '0')).join('');
    this.name = file.name || (file.type.startsWith('image/') ? `picture.${file.type.split('/')[1]}` : 'file');
    this.size = file.size;
    this.got = 0;
    this.error = '';
    this.preview = kindOf(this.name) === 'image' ? URL.createObjectURL(file) : '';
    this.stop = new AbortController();
    this.changed = changed;
    this.link = link;
    this.whole = this.size > LARGEST ? this.fail(`It is ${sizeWords(this.size)}. The most is ${sizeWords(LARGEST)}.`) : turn(() => this.#send(file));
  }

  get done() { return this.arrived === true; }

  fail(why) { this.error = why; this.changed(); return Promise.resolve(false); }

  async #send(file) {
    let tries = 0;
    do {
      if (this.stop.signal.aborted) return false;
      try {
        const bytes = new Uint8Array(await file.slice(this.got, this.got + PIECE).arrayBuffer());
        // What the Mac has by now is where the next piece starts, so a lost answer costs one piece.
        const { data } = await this.link().say({ do: 'put', id: this.id, name: this.name, size: this.size, at: this.got }, bytes, this.stop.signal);
        this.got = data;
        tries = 0;
        this.changed();
      } catch (e) {
        if (this.stop.signal.aborted) return false;
        if (e.kind !== 'away' || ++tries > 8) return this.fail(e.name === 'NotReadableError' ? "This file couldn't be read. Choose it again." : e.message);
        await rest(Math.min(500 * 2 ** tries, 8000));
      }
    } while (this.got < this.size);
    this.arrived = true;
    this.changed();
    return true;
  }

  /** Not sent after all. */
  drop() {
    this.stop.abort();
    if (this.preview) URL.revokeObjectURL(this.preview);
    if (this.got || this.done) this.link().say({ do: 'drop', id: this.id }).catch(() => {});
  }
}

/** A file over the box, before its message is sent: what it is, how far it is, and an x. */
export function chip(o, remove) {
  const part = o.size ? Math.min(o.got / o.size, 1) : o.done ? 1 : 0;
  return h('li', { class: `chip${o.error ? ' bad' : ''}`, title: o.error || o.name },
    o.preview ? h('img', { src: o.preview, alt: '', onerror: (e) => e.target.replaceWith(h('span', { class: 'chip-icon' }, icon('image', 20))) }) : h('span', { class: 'chip-icon' }, icon(kindOf(o.name) === 'video' ? 'play' : 'file', 20)),
    h('span', { class: 'chip-text' }, h('b', {}, o.name), h('small', {}, o.error || (o.done ? sizeWords(o.size) : `${Math.round(part * 100)}% of ${sizeWords(o.size)}`))),
    h('button', { type: 'button', class: 'chip-x', 'aria-label': `Remove ${o.name}`, onclick: remove }, icon('x', 14)),
    o.done || o.error ? null : h('i', { class: 'bar', style: { width: `${part * 100}%` } }));
}

// ---- Files that went with messages.

const small = new Map();

/** The small picture of a file, as an address for an <img>. */
function smallOf(link, where) {
  const key = `${where.chat}/${where.at}/${where.k}`;
  if (!small.has(key)) small.set(key, turn(async () => {
    const { bytes } = await link().say({ do: 'file', small: true, ...where });
    return URL.createObjectURL(new Blob([bytes], { type: bytes[0] === 0x89 ? 'image/png' : 'image/jpeg' }));
  }).catch((e) => { small.delete(key); throw e; }));
  return small.get(key);
}

const near = new IntersectionObserver((all) => {
  for (const e of all) if (e.isIntersecting) { near.unobserve(e.target); e.target.look(); }
}, { rootMargin: '400px' });

/** The files of a message, under it: pictures and videos as pictures, the rest by name. */
export function given(paths, link, chat, at) {
  return h('ul', { class: 'given' }, paths.map((path, k) => {
    const name = nameOf(path), kind = kindOf(name), where = { chat, at, k };
    const open = () => view(name, kind, link, where);
    if (kind === 'file') return h('li', {}, h('button', { type: 'button', class: 'doc', onclick: open }, icon('file', 18), h('span', {}, name)));
    const tile = h('button', { type: 'button', class: 'tile', 'aria-label': `Open ${name}`, onclick: open }, icon(kind === 'video' ? 'play' : 'image', 26));
    tile.look = async () => {
      try {
        const src = await smallOf(link, where);
        tile.replaceChildren(h('img', { src, alt: name }), ...(kind === 'video' ? [h('span', { class: 'tile-play' }, icon('play', 22))] : []));
      } catch { tile.replaceChildren(icon(kind === 'video' ? 'play' : 'image', 26), h('small', {}, name)); }
    };
    near.observe(tile);
    return h('li', {}, tile);
  }));
}

/** A file brought from the Mac whole, and shown when the browser can: to look at and to keep. */
function view(name, kind, link, where) {
  const stop = new AbortController(), type = TYPES[ending(name)];
  let file = null, src = '';
  const box = h('div', { class: 'view-box' }, h('i', { class: 'spin' })), say = h('p', { class: 'view-note', role: 'status' });
  const keep = h('button', { type: 'button', class: 'btn plain', disabled: true, onclick: async () => {
    // A phone's own sheet puts it in Photos or Files; elsewhere it is a download.
    if (matchMedia('(pointer: coarse)').matches && navigator.canShare?.({ files: [file] })) {
      try { await navigator.share({ files: [file] }); } catch { /* closed */ }
      return;
    }
    const a = h('a', { href: src, download: name });
    a.click();
  } }, icon('share', 20), 'Save');
  const sheet = h('dialog', { class: 'view', 'aria-label': name },
    h('header', {}, h('button', { type: 'button', class: 'round', 'aria-label': 'Close', onclick: () => sheet.close() }, icon('x')), h('b', {}, name)), box, say, h('footer', {}, keep));
  sheet.addEventListener('close', () => { stop.abort(); if (src) URL.revokeObjectURL(src); sheet.remove(); });
  sheet.addEventListener('click', (e) => { if (e.target === sheet) sheet.close(); });
  document.body.append(sheet);
  sheet.showModal();
  (async () => {
    try {
      const parts = [];
      let got = 0, size = 1, tries = 0;
      while (got < size) {
        try {
          const { data, bytes } = await link().say({ do: 'file', from: got, ...where }, null, stop.signal);
          size = data.size;
          if (!bytes.length && size) throw new Error('It changed on the Mac while it was read.');
          parts.push(bytes);
          got += bytes.length;
          tries = 0;
          say.textContent = got < size ? `${Math.round((got / size) * 100)}% of ${sizeWords(size)}` : sizeWords(size);
        } catch (e) { if (e.kind !== 'away' || ++tries > 5) throw e; await rest(600 * tries); }
      }
      // Anything but a picture or a video is only bytes here, never something to run.
      file = new File(parts, name, { type: type || 'application/octet-stream' });
      src = URL.createObjectURL(file);
      keep.disabled = false;
      const plain = () => box.replaceChildren(icon('file', 56));
      if (kind === 'image') box.replaceChildren(h('img', { src, alt: name, onerror: plain }));
      else if (kind === 'video') box.replaceChildren(h('video', { src, controls: true, playsInline: true, onerror: plain }));
      else plain();
    } catch (e) {
      if (stop.signal.aborted) return;
      box.replaceChildren(icon('file', 56));
      say.textContent = e.message;
    }
  })();
}
