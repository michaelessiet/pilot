// The public end of Pilot's tunnel: a Cloudflare Worker, with one Durable Object for each Mac.
//
// The Mac is the server. Pilot dials out to `/mac` here and keeps that WebSocket open, and what
// a phone asks for goes down it and the Mac's answer comes back up. Nothing is kept here, there
// are no accounts, and what is said is sealed between the phone and the Mac with keys this end
// never has (docs/phone.md). A Mac's name is the hash of a public key, and it shows on every
// connection that it has the private half, so nobody can answer in its place.
//
//   A name of its own for each Mac   DOMAIN = "example.com"   https://<name>.example.com
//   One Mac at the Worker's address  DOMAIN = ""              the first name in MACS
//
// Two programs on a Mac may be reached, each by a connection of its own: Pilot at `/`, and Pilot Code
// at `/code/`. They share the Mac's key, its name and what may pass in a day, and nothing else, so
// either is there when the other is closed.

import { DurableObject } from 'cloudflare:workers';
import pages from './pages.json';

const NAME = /^[0-9a-f]{32}$/;
/** What a phone may send, and the largest it may be: a piece of a file and its wrapping. */
const POSTS = new Set(['/pair/1', '/pair/2', '/visit', '/back/1', '/back/2', '/say']);
const MOST_OPEN = 16384, MOST = 1200000;
/** Pilot Code's place, and what may be asked there: it has no page, and phones are added in Pilot. */
const CODE = '/code', CODE_POSTS = new Set(['/visit', '/say']);
/** Lines from browsers to one Mac, and connections that haven't shown yet whose they are. */
const MOST_LINES = 16, MOST_NEW = 4;
const WAIT_MS = 40000, MOST_WAITING = 64;
/** One message in this many is counted, as so many: a count that needs nothing remembered. */
const SAMPLE = 1000;
const HEADERS = ['content-type', 'cache-control', 'content-security-policy', 'x-content-type-options', 'referrer-policy', 'cross-origin-opener-policy', 'cross-origin-resource-policy', 'permissions-policy'];
const TYPES = /^(application\/(json|octet-stream)|text\/plain)\b/;

const enc = new TextEncoder(), dec = new TextDecoder();
const hex = (b) => [...new Uint8Array(b)].map((x) => x.toString(16).padStart(2, '0')).join('');
const sha = async (b) => new Uint8Array(await crypto.subtle.digest('SHA-256', b));
const b64 = (b) => btoa(String.fromCharCode(...new Uint8Array(b))).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
const unb64 = (t) => Uint8Array.from(atob(String(t).replace(/-/g, '+').replace(/_/g, '/')), (c) => c.charCodeAt(0));

export function join(...parts) {
  const all = parts.map((p) => (typeof p === 'string' ? enc.encode(p) : new Uint8Array(p)));
  const out = new Uint8Array(all.reduce((n, p) => n + p.length, 0));
  let at = 0;
  for (const p of all) { out.set(p, at); at += p.length; }
  return out;
}

function number(n) {
  const b = new Uint8Array(4);
  new DataView(b.buffer).setUint32(0, n);
  return b;
}

function plain(status, text, more = {}) {
  return new Response(text, { status, headers: { 'content-type': 'text/plain; charset=utf-8', 'cache-control': 'no-store', 'x-content-type-options': 'nosniff', ...more } });
}

const list = (env) => String(env.MACS || '').split(/[\s,]+/).filter((m) => NAME.test(m));
const listed = (env, name) => list(env).includes(name);

/** Whose address this is; empty when nobody's. */
export function macAt(host, env) {
  const domain = String(env.DOMAIN || '').toLowerCase();
  if (!domain) return list(env)[0] || '';
  const name = host.toLowerCase().endsWith('.' + domain) ? host.slice(0, -domain.length - 1).toLowerCase() : '';
  return NAME.test(name) && (env.OPEN === 'yes' || listed(env, name)) ? name : '';
}

export default {
  async fetch(req, env) {
    const url = new URL(req.url), name = macAt(url.hostname, env);
    const socket = (req.headers.get('upgrade') || '').toLowerCase() === 'websocket';
    if (!name) return plain(404, "Pilot's tunnel ends here, and this address is no Mac's.\nhttps://github.com/michaelessiet/pilot\n");
    const code = url.pathname.startsWith(CODE + '/');
    if (code) url.pathname = url.pathname.slice(CODE.length);
    if (socket ? !['/mac', '/line'].includes(url.pathname) : req.method === 'POST' ? !(code ? CODE_POSTS : POSTS).has(url.pathname) : code || !['GET', 'HEAD'].includes(req.method) || !/^\/[\w.-]{0,60}$/.test(url.pathname)) return plain(404, 'Not found');
    if (Number(req.headers.get('content-length') || 0) > (url.pathname === '/say' ? MOST : MOST_OPEN)) return plain(413, 'Too large');
    // A room for each program: what one does never ends the other's connections.
    return env.ROOMS.get(env.ROOMS.idFromName(code ? name + CODE : name)).fetch(new Request(url, new Request(req, { headers: named(req.headers, name) })));
  },
};

function named(headers, name) {
  const out = new Headers(headers);
  out.set('x-pilot-mac', name);
  return out;
}

/** One program's end of the tunnel, on one Mac. */
export class Room extends DurableObject {
  constructor(ctx, env) {
    super(ctx, env);
    this.waits = new Map();
    this.last = 0;
  }

  // ---- Who is connected. Cloudflare may put this object to sleep between messages and wake it
  // with nothing but its sockets, so what has to last is kept with each of them.

  #socket(kind) {
    return this.ctx.getWebSockets(kind);
  }

  #mac() {
    return this.ctx.getWebSockets('mac').find((w) => w.readyState === 1 && w.deserializeAttachment()?.in);
  }

  async fetch(req) {
    const url = new URL(req.url), name = req.headers.get('x-pilot-mac');
    if (url.pathname === '/mac') return this.#knock(name, url.host);
    const mac = this.#mac();
    if (!mac) return away(req.method !== 'POST' && url.pathname === '/');
    if (url.pathname === '/line') return this.#line(req, url);
    if (this.waits.size >= MOST_WAITING) return plain(429, 'Too much at once. Wait a moment.');
    const body = new Uint8Array(req.method === 'POST' ? await req.arrayBuffer() : 0);
    if (body.length > (url.pathname === '/say' ? MOST : MOST_OPEN)) return plain(413, 'Too large');
    // Of the cookies, Pilot's; of who asks, a mark that says no more than "the same as before".
    const cookie = (req.headers.get('cookie') || '').split(/;\s*/).find((c) => c.startsWith('__Host-pilot=')) || '';
    const head = enc.encode(JSON.stringify({ m: req.method, p: url.pathname, origin: req.headers.get('origin') || '', cookie, who: await this.#who(req, name) }));
    const id = this.last = (this.last + 1) >>> 0;
    let late;
    const answer = new Promise((done) => { this.waits.set(id, done); late = setTimeout(() => done(null), WAIT_MS); });
    this.#count(name);
    try { mac.send(join([1], number(0), number(id), [head.length >> 8, head.length & 255], head, body)); } catch { this.waits.get(id)(null); }
    const got = await answer;
    // Nothing left running, so that Cloudflare can put this object to sleep.
    clearTimeout(late);
    this.waits.delete(id);
    if (!got) return away(false);
    return answered(got, req.method, listed(this.env, name));
  }

  async #who(req, name) {
    return hex((await sha(join(name, '\n', req.headers.get('cf-connecting-ip') || 'here'))).slice(0, 8));
  }

  // ---- The Mac's side.

  /** Someone says they are the Mac: they are asked to show it. */
  async #knock(name, host) {
    const waiting = this.#socket('mac').filter((w) => !w.deserializeAttachment()?.in);
    for (const w of waiting.slice(0, Math.max(0, waiting.length - MOST_NEW + 1))) w.close(4003, 'too many');
    const key = await crypto.subtle.generateKey({ name: 'ECDH', namedCurve: 'P-256' }, true, ['deriveBits']);
    const mine = new Uint8Array(await crypto.subtle.exportKey('raw', key.publicKey)), nonce = crypto.getRandomValues(new Uint8Array(32));
    const { 0: theirs, 1: ours } = new WebSocketPair();
    this.ctx.acceptWebSocket(ours, ['mac']);
    ours.serializeAttachment({ in: false, name, host, nonce: b64(nonce), mine: b64(mine), key: await crypto.subtle.exportKey('jwk', key.privateKey) });
    ours.send(JSON.stringify({ pilot: 1, key: b64(mine), nonce: b64(nonce) }));
    return new Response(null, { status: 101, webSocket: theirs });
  }

  /** Lets the Mac in if its key is the one its name was made from and it has the other half. */
  async #enter(ws, a, text) {
    let ok = false;
    try {
      const said = JSON.parse(text), key = unb64(said.key), mark = unb64(said.mark);
      if (key.length === 65 && nameOf(await sha(join('pilot name 1', key))) === a.name) {
        const other = await crypto.subtle.importKey('raw', key, { name: 'ECDH', namedCurve: 'P-256' }, false, []);
        const mine = await crypto.subtle.importKey('jwk', a.key, { name: 'ECDH', namedCurve: 'P-256' }, false, ['deriveBits']);
        const agreed = await crypto.subtle.deriveBits({ name: 'ECDH', public: other }, mine, 256);
        const from = await crypto.subtle.importKey('raw', agreed, 'HKDF', false, ['deriveBits']);
        const k = await crypto.subtle.deriveBits({ name: 'HKDF', hash: 'SHA-256', salt: unb64(a.nonce), info: enc.encode('pilot tunnel 1') }, from, 256);
        const by = await crypto.subtle.importKey('raw', k, { name: 'HMAC', hash: 'SHA-256' }, false, ['verify']);
        ok = await crypto.subtle.verify('HMAC', by, mark, join('mac', a.host, '\n', unb64(a.mine), key));
      }
    } catch { /* not a Mac */ }
    if (!ok) { ws.close(4001, 'not that Mac'); return; }
    if (!(await this.#left(a.name))) { ws.send('{"in":false,"why":"used"}'); ws.close(4008, 'used up for today'); return; }
    // One at a time: the newest is the one that works.
    for (const w of this.#socket('mac')) if (w !== ws && w.deserializeAttachment()?.in) { w.serializeAttachment({ in: false }); w.close(4000, 'connected anew'); }
    this.#hangUp();
    ws.serializeAttachment({ in: true, name: a.name });
    ws.send('{"in":true}');
  }

  /** What browsers wait for won't come: they ask again. */
  #hangUp(code = 4004, why = 'the Mac went') {
    for (const w of this.#socket('line')) try { w.close(code, why); } catch { /* gone already */ }
    for (const done of this.waits.values()) done(null);
  }

  // ---- A browser's line: many sealed messages on one connection.

  async #line(req, url) {
    // A browser says which page a connection comes from; another site's gets none.
    if (req.headers.get('origin') !== url.origin) return plain(403, 'Not from this page.');
    if (this.#socket('line').length >= MOST_LINES) return plain(429, 'Too many connections');
    const { 0: theirs, 1: ours } = new WebSocketPair();
    const n = crypto.getRandomValues(new Uint32Array(1))[0] || 1, name = req.headers.get('x-pilot-mac');
    this.ctx.acceptWebSocket(ours, ['line', `line:${n}`]);
    ours.serializeAttachment({ line: n, name, who: await this.#who(req, name) });
    return new Response(null, { status: 101, webSocket: theirs });
  }

  async webSocketMessage(ws, message) {
    const a = ws.deserializeAttachment() || {};
    if (a.line) {
      // [number][sealed message], and to the Mac with whose line it is and who asks before it.
      if (typeof message === 'string' || message.byteLength < 5 || message.byteLength > MOST) { ws.close(1009, 'too large'); return; }
      const mac = this.#mac();
      if (!mac) { ws.close(4004, 'the Mac went'); return; }
      this.#count(a.name);
      const b = new Uint8Array(message);
      mac.send(join([2], number(a.line), b.subarray(0, 4), a.who, b.subarray(4)));
    } else if (!a.in) {
      if (typeof message === 'string' && message.length < 1000 && a.key) await this.#enter(ws, a, message);
      else ws.close(4001, 'not that Mac');
    } else if (typeof message !== 'string' && message.byteLength >= 11) {
      this.#count(a.name);
      const b = new Uint8Array(message), v = new DataView(message), line = v.getUint32(1);
      if (line) { for (const w of this.ctx.getWebSockets(`line:${line}`)) try { w.send(b.subarray(5)); } catch { /* it left */ } }
      else this.waits.get(v.getUint32(5))?.(b);
    }
  }

  async webSocketClose(ws, code) {
    const a = ws.deserializeAttachment() || {};
    try { ws.close(code === 1005 || code === 1006 ? 1000 : code); } catch { /* closed */ }
    if (a.in) this.#hangUp();
  }

  async webSocketError(ws) {
    await this.webSocketClose(ws, 1011);
  }

  // ---- How much is used, so that no Mac and no bad day costs more than you allow.

  #meter() {
    return this.env.METER.get(this.env.METER.idFromName('all'));
  }

  async #left(name) {
    try { return await this.#meter().left(name); } catch { return true; }
  }

  #count(name) {
    if (Math.random() * SAMPLE >= 1) return;
    this.ctx.waitUntil(this.#meter().add(name, SAMPLE).then((left) => {
      if (left) return;
      for (const w of this.#socket('mac')) { w.send('{"in":false,"why":"used"}'); w.close(4008, 'used up for today'); }
      this.#hangUp();
    }).catch(() => {}));
  }
}

/** Counts the messages of a day (UTC), each Mac's and everyone's. */
export class Meter extends DurableObject {
  async #today() {
    const day = new Date().toISOString().slice(0, 10);
    if ((await this.ctx.storage.get('day')) !== day) {
      await this.ctx.storage.deleteAll();
      await this.ctx.storage.put('day', day);
    }
  }

  #ok(mac, all) {
    return mac < Number(this.env.MESSAGES_A_MAC || Infinity) && all < Number(this.env.MESSAGES_A_DAY || Infinity);
  }

  async left(name) {
    await this.#today();
    return this.#ok((await this.ctx.storage.get('mac:' + name)) || 0, (await this.ctx.storage.get('all')) || 0);
  }

  async add(name, n) {
    await this.#today();
    const mac = ((await this.ctx.storage.get('mac:' + name)) || 0) + n, all = ((await this.ctx.storage.get('all')) || 0) + n;
    await this.ctx.storage.put({ ['mac:' + name]: mac, all });
    return this.#ok(mac, all);
  }
}

export const nameOf = (hash) => hex(hash.slice(0, 16));

/** The Mac's answer, as the browser gets it: `[1][0][number][length][head][body]`. */
async function answered(b, method, known) {
  const n = (b[9] << 8) + b[10], body = b.slice(11 + n);
  let head;
  try { head = JSON.parse(dec.decode(b.subarray(11, 11 + n))); } catch { return away(false); }
  const status = head.s >= 200 && head.s < 600 && !(head.s >= 300 && head.s < 400) ? head.s : 502;
  const headers = new Headers({ 'x-content-type-options': 'nosniff', 'strict-transport-security': 'max-age=31536000' });
  for (const k of HEADERS) if (typeof head.h?.[k] === 'string') headers.set(k, head.h[k]);
  if (method === 'POST' || status !== 200) {
    // Never something a browser would show as a page.
    if (!TYPES.test(headers.get('content-type') || '')) headers.set('content-type', 'application/octet-stream');
    if (typeof head.cookie === 'string' && head.cookie.startsWith('__Host-pilot=')) headers.append('set-cookie', head.cookie);
  } else if (!known && !pages[hex(await sha(body))]) {
    // A stranger's Mac may show Pilot's own page here, and nothing else.
    return plain(403, "This isn't a page of a Pilot this tunnel knows. Update Pilot on your Mac.");
  }
  return new Response(method === 'HEAD' || status === 204 ? null : body, { status, headers });
}

const AWAY = `<!doctype html><html lang="en"><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover"><meta name="color-scheme" content="light dark"><meta name="robots" content="noindex"><title>Pilot</title>
<style>body{margin:0;min-height:100dvh;display:grid;place-content:center;gap:8px;padding:32px;box-sizing:border-box;text-align:center;font:17px/1.45 -apple-system,system-ui,sans-serif;background:light-dark(#f5f5f7,#1c1c1e);color:light-dark(#1d1d1f,#f5f5f7)}h1{font-size:22px;font-weight:600;margin:0}p{margin:0;max-width:22em;color:light-dark(#6e6e73,#98989d)}a{justify-self:center;margin-top:16px;padding:10px 22px;border-radius:980px;background:light-dark(#007aff,#0a84ff);color:#fff;font-weight:500;text-decoration:none}</style>
<h1>Your Mac can’t be reached</h1><p>It may be asleep or offline, or Pilot isn’t running there.</p><a href="">Try Again</a></html>`;

function away(page) {
  if (!page) return plain(503, "Your Mac can't be reached.");
  return new Response(AWAY, { status: 503, headers: { 'content-type': 'text/html; charset=utf-8', 'cache-control': 'no-store', 'x-content-type-options': 'nosniff', 'referrer-policy': 'no-referrer', 'content-security-policy': "default-src 'none'; style-src 'unsafe-inline'; base-uri 'none'; form-action 'none'; frame-ancestors 'none'" } });
}
