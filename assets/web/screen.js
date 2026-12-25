// The Mac's screen, live: the pieces of its video asked for a few asks ahead, opened like any
// message (link.js), and decoded by the browser. Only to look at: nothing goes back.

import { h, icon } from './words.js';

/** How many asks wait on the Mac at once: enough that the next picture never waits for the
 *  network's way there. The older kind of connection has six in all, some of them the chat's. */
const LEAST = 3, MOST = 8;
const many = (link) => link?.lined || ['h2', 'h3'].includes(performance.getEntriesByType('navigation')[0]?.nextHopProtocol);
const HEAD = 48;
const rest = (ms) => new Promise((r) => setTimeout(r, ms));

export const canWatch = () => typeof VideoDecoder === 'function';

export class Screen {
  /** `closed` is called when it goes, with why when it wasn't asked to. */
  constructor(link, closed) {
    this.link = link;
    this.closed = closed;
    this.canvas = h('canvas', { width: 16, height: 10, role: 'img', 'aria-label': 'Your Mac’s screen, live', onclick: () => this.full(true) });
    this.pen = this.canvas.getContext('2d', { alpha: false, desynchronized: true });
    this.tag = h('button', { type: 'button', class: 'live-tag', 'aria-label': 'Live. Show the frame rate and delay', onclick: () => { this.tell = !this.tell; this.#say(); } }, h('i'), h('span', {}, 'Connecting…'));
    this.foot = h('div', { class: 'screen-foot' });
    this.grow = h('button', { type: 'button', class: 'glass-btn', 'aria-label': 'Fill the page', onclick: () => this.full(!this.isFull) }, icon('grow', 20));
    this.el = h('section', { class: 'screen', 'aria-label': 'Mac’s screen' }, this.canvas,
      h('div', { class: 'screen-top' }, this.tag, h('span', { class: 'gap' }), this.grow, h('button', { type: 'button', class: 'glass-btn', 'aria-label': 'Stop watching', onclick: () => this.close() }, icon('x', 20))), this.foot);
    this.numbers = { fps: 0, delay: 0, kbps: 0 };
    this.start();
  }

  start() {
    this.stop = new AbortController();
    this.queue = new Map();
    this.next = -1;
    this.lost = true;
    this.frames = [];
    this.turns = 0;
    this.spare = 9;
    this.drawn = this.bytes = 0;
    this.since = performance.now();
    this.skew = null;
    this.asks = 0;
    this.#ahead(1);
    setTimeout(() => this.#ahead(LEAST), 60);
    this.timer = setInterval(() => this.#count(), 1000);
    this.#clock();
    navigator.wakeLock?.request('screen').then((l) => { this.awake = l; if (this.stop.signal.aborted) l.release(); }).catch(() => {});
  }

  /** The page went out of sight, or came back. */
  pause(on) {
    if (on && !this.stop.signal.aborted) {
      this.#halt();
      this.link().say({ do: 'look-away' }).catch(() => {});
    } else if (!on && this.stop.signal.aborted && !this.over) this.start();
  }

  #halt() {
    this.stop.abort();
    clearInterval(this.timer);
    this.awake?.release().catch(() => {});
    for (const f of this.frames) f.close();
    this.frames = [];
    if (this.decoder && this.decoder.state !== 'closed') this.decoder.close();
    this.decoder = null;
  }

  close(why = '') {
    if (this.over) return;
    this.over = true;
    this.#halt();
    this.full(false);
    if (!why) this.link()?.say({ do: 'look-away' }).catch(() => {});
    this.el.remove();
    this.closed(why);
  }

  full(on) {
    this.isFull = on;
    this.el.classList.toggle('full', on);
    this.grow.replaceChildren(icon(on ? 'shrink' : 'grow', 20));
    this.grow.setAttribute('aria-label', on ? 'Back beside the chat' : 'Fill the page');
  }

  #ahead(n) {
    while (this.asks < n && !this.stop.signal.aborted) { this.asks++; this.#asking(this.stop.signal); }
  }

  async #asking(signal) {
    let tries = 0, again = false;
    while (!signal.aborted) {
      try {
        const { data, bytes } = await this.link().say({ do: 'look', again }, null, signal);
        again = false;
        tries = 0;
        if (typeof data === 'number') this.#take(data, bytes);
      } catch (e) {
        if (signal.aborted) return;
        if (e.kind === 'gone' || e.kind === 'no') { this.close(e.message); return; }
        // What was on its way is lost: from a whole picture on.
        this.lost = again = true;
        this.tag.classList.remove('on');
        await rest(Math.min(400 * 2 ** tries++, 6000));
      }
    }
  }

  /** Answers may come out of turn: each is used when those before it were. */
  #take(n, bytes) {
    this.bytes += bytes.length;
    if (this.lost) {
      if (new DataView(bytes.buffer, bytes.byteOffset).getUint32(12) !== 2) return;
      this.lost = false;
      this.next = n;
      this.queue.clear();
    }
    if (n < this.next) return;
    this.queue.set(n, bytes);
    while (this.queue.has(this.next)) {
      const b = this.queue.get(this.next);
      this.queue.delete(this.next++);
      this.#pieces(b);
    }
    if (this.queue.size > 20) this.lost = true;
  }

  #pieces(bytes) {
    const view = new DataView(bytes.buffer, bytes.byteOffset, bytes.byteLength);
    for (let at = 0; at + HEAD <= bytes.length;) {
      const [size, kind, , when, width, height] = [0, 8, 16, 24, 32, 40].map((k) => Number(view.getBigUint64(at + k)));
      const data = bytes.subarray(at + HEAD, at + HEAD + size);
      at += HEAD + size;
      if (kind === 2) this.#setup(data, width, height);
      else if (this.decoder?.state === 'configured') {
        // Behind on decoding: what is coming is newer, so a phone that can't keep up skips on.
        if (kind === 0 && this.decoder.decodeQueueSize > 12) { this.lost = true; return; }
        this.decoder.decode(new EncodedVideoChunk({ type: kind === 1 ? 'key' : 'delta', timestamp: when * 1000, data }));
      }
    }
  }

  #setup(setup, codedWidth, codedHeight) {
    const same = this.setup && this.setup.length === setup.length && this.setup.every((b, i) => b === setup[i]);
    if (same && this.decoder?.state === 'configured') return;
    this.setup = setup.slice();
    if (this.decoder && this.decoder.state !== 'closed') this.decoder.close();
    this.decoder = new VideoDecoder({ output: (f) => this.#picture(f), error: () => { this.lost = true; this.setup = null; } });
    const codec = `avc1.${[...setup.subarray(1, 4)].map((b) => b.toString(16).padStart(2, '0')).join('')}`;
    this.decoder.configure({ codec, description: this.setup, codedWidth, codedHeight, optimizeForLatency: true });
  }

  /** Pictures that come two or three together, as the network has them, are drawn one with each
   *  refresh of the display, so that movement stays even; more than that, and the oldest go. */
  #picture(frame) {
    if (this.stop.signal.aborted) { frame.close(); return; }
    this.frames.push(frame);
    while (this.frames.length > 4) this.frames.shift().close();
    if (this.frames.length === 1) requestAnimationFrame(() => this.#draw());
  }

  #draw() {
    // One that is never needed to bridge a gap only adds delay: it goes.
    this.spare = Math.min(this.spare, this.frames.length - 1);
    if (++this.turns >= 40) {
      if (this.spare > 0) this.frames.shift().close();
      this.turns = 0;
      this.spare = 9;
    }
    const f = this.frames.shift();
    if (!f) return;
    if (this.frames.length) requestAnimationFrame(() => this.#draw());
    if (this.canvas.width !== f.displayWidth || this.canvas.height !== f.displayHeight) {
      this.canvas.width = f.displayWidth;
      this.canvas.height = f.displayHeight;
      this.el.style.setProperty('--shape', f.displayWidth / f.displayHeight);
    }
    this.pen.drawImage(f, 0, 0);
    this.drawn++;
    if (this.skew !== null) this.last = Date.now() + this.skew - f.timestamp / 1000;
    f.close();
    if (!this.tag.classList.contains('on')) { this.tag.classList.add('on'); this.#say(); }
  }

  /** How far the Mac's clock is from this one, by the quickest of a few asks. */
  async #clock() {
    let best = Infinity;
    for (let k = 0; k < 4 && !this.stop.signal.aborted; k++) {
      try {
        const from = Date.now(), { data } = await this.link().say({ do: 'now' }), took = Date.now() - from;
        if (took < best) { best = took; this.skew = data - (from + took / 2); }
      } catch { return; }
      await rest(150);
    }
    if (many(this.link())) this.#ahead(Math.min(MOST, LEAST + Math.ceil(best / 20)));
  }

  #count() {
    const now = performance.now(), s = (now - this.since) / 1000;
    this.numbers = { fps: Math.round(this.drawn / s), delay: Math.max(0, Math.round(this.last ?? 0)), kbps: Math.round((this.bytes * 8) / s / 1000) };
    this.drawn = this.bytes = 0;
    this.since = now;
    this.#say();
  }

  #say() {
    const n = this.numbers, on = this.tag.classList.contains('on');
    this.tag.lastChild.textContent = !on ? 'Connecting…' : !this.tell ? 'Live' : n.fps ? `${n.fps} fps, ${n.delay} ms` : 'Live, nothing moves';
  }
}
