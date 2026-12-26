// The sealed line between this page and Pilot on the Mac (pilot/devices.uni has the other end
// and says how it works). Everything here is the browser's own cryptography: P-256, HKDF-SHA256,
// HMAC and AES-256-GCM. The private keys are made so that no script, this one included, can
// read them out.

const enc = new TextEncoder(), dec = new TextDecoder();
const P256 = { name: 'ECDH', namedCurve: 'P-256' };

export function b64(bytes) {
  let s = '';
  for (const b of new Uint8Array(bytes)) s += String.fromCharCode(b);
  return btoa(s).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
}

export function unb64(text) {
  const s = atob(text.replace(/-/g, '+').replace(/_/g, '/'));
  return Uint8Array.from(s, (c) => c.charCodeAt(0));
}

function join(...parts) {
  const all = parts.map((p) => (typeof p === 'string' ? enc.encode(p) : new Uint8Array(p)));
  const out = new Uint8Array(all.reduce((n, p) => n + p.length, 0));
  let at = 0;
  for (const p of all) { out.set(p, at); at += p.length; }
  return out;
}

const sha = async (bytes) => new Uint8Array(await crypto.subtle.digest('SHA-256', bytes));
const pair = () => crypto.subtle.generateKey(P256, false, ['deriveBits']);
const raw = async (key) => new Uint8Array(await crypto.subtle.exportKey('raw', key));

async function agree(priv, pub) {
  const other = await crypto.subtle.importKey('raw', pub, P256, false, []);
  return new Uint8Array(await crypto.subtle.deriveBits({ name: 'ECDH', public: other }, priv, 256));
}

async function derive(from, salt, info, bytes) {
  const k = await crypto.subtle.importKey('raw', from, 'HKDF', false, ['deriveBits']);
  return new Uint8Array(await crypto.subtle.deriveBits({ name: 'HKDF', hash: 'SHA-256', salt, info: enc.encode(info) }, k, bytes * 8));
}

const box = (key, use) => crypto.subtle.importKey('raw', key, 'AES-GCM', false, [use]);

function number(n) {
  const out = new Uint8Array(8);
  new DataView(out.buffer).setBigUint64(0, BigInt(n));
  return out;
}

const gcm = (n, about) => ({ name: 'AES-GCM', iv: join(new Uint8Array(4), number(n)), additionalData: about });
const seal = async (key, n, about, data) => new Uint8Array(await crypto.subtle.encrypt(gcm(n, about), key, data));
const open = async (key, n, about, data) => new Uint8Array(await crypto.subtle.decrypt(gcm(n, about), key, data));

async function mark(key, data) {
  const k = await crypto.subtle.importKey('raw', key, { name: 'HMAC', hash: 'SHA-256' }, false, ['sign']);
  return new Uint8Array(await crypto.subtle.sign('HMAC', k, data));
}

function same(a, b) {
  if (a.length !== b.length) return false;
  let d = 0;
  for (let i = 0; i < a.length; i++) d |= a[i] ^ b[i];
  return d === 0;
}

/** What went wrong, in words for the page: `kind` is `gone` (removed from the Mac), `away`
 *  (the Mac can't be reached), or `no`. */
export class LinkError extends Error {
  constructor(message, kind = 'no', status = 0) {
    super(message);
    this.kind = kind;
    this.status = status;
  }
}

const AWAY = "Your Mac can't be reached. It may be asleep or offline.", OUT = "Your Mac can't be reached. Pilot may be closed there.";

/** What a refusal says: the Mac's words if there are any. */
function refused(status, why) {
  const away = status >= 500 || !why;
  return new LinkError(away ? OUT : why.trim().slice(0, 300), away ? 'away' : status === 403 ? 'gone' : 'no', status);
}

async function post(path, body, signal) {
  const sealed = body instanceof Uint8Array;
  let res;
  try {
    res = await fetch(path, {
      method: 'POST', cache: 'no-store', credentials: 'same-origin', redirect: 'error', signal,
      headers: { 'content-type': sealed ? 'application/octet-stream' : 'application/json' },
      body: sealed ? body : JSON.stringify(body),
    });
  } catch (e) {
    if (e.name === 'AbortError') throw e;
    throw new LinkError(AWAY, 'away');
  }
  if (!res.ok) throw refused(res.status, (res.headers.get('content-type') || '').startsWith('text/plain') ? await res.text() : '');
  return res;
}

const ask = async (path, body) => (await post(path, body)).json();

// ---- What this browser keeps: its key pair, the Mac's public key, and names.

function store(mode, work) {
  return new Promise((done, fail) => {
    const req = indexedDB.open('pilot', 1);
    req.onupgradeneeded = () => req.result.createObjectStore('kept');
    req.onerror = () => fail(req.error);
    req.onsuccess = () => {
      const db = req.result, t = db.transaction('kept', mode), r = work(t.objectStore('kept'));
      t.oncomplete = () => { db.close(); done(r && r.result); };
      t.onerror = t.onabort = () => { db.close(); fail(t.error); };
    };
  });
}

export const kept = (name) => store('readonly', (s) => s.get(name));
export const keep = (name, value) => store('readwrite', (s) => s.put(value, name));
export const forget = () => store('readwrite', (s) => s.clear());

// ---- Face ID, through a passkey.

/** Whether this browser can check whose phone it is; why not, in words. */
export async function cantCheck() {
  if (!window.isSecureContext || !window.crypto || !crypto.subtle) return 'This page needs a secure connection.';
  if (!window.PublicKeyCredential) return "This browser can't check Face ID or Touch ID. Open the link in Safari or Chrome.";
  try {
    if (await PublicKeyCredential.isUserVerifyingPlatformAuthenticatorAvailable()) return '';
  } catch { /* falls through */ }
  return "This device has no Face ID, Touch ID or fingerprint set up, and Pilot needs one. Set it up in the device's settings, then scan the code again.";
}

function refusal(e) {
  if (e && e.name === 'NotAllowedError') return new LinkError('Not confirmed. Try again when you are ready.', 'unsure');
  if (e && e.name === 'InvalidStateError') return new LinkError('This device already has a passkey for that.', 'no');
  return e instanceof LinkError ? e : new LinkError(`Your device couldn't confirm it's you (${(e && e.name) || 'unknown'}).`, 'unsure');
}

/** Starts letting this phone in, with the secret from the QR code. The step it returns asks
 *  for Face ID, and has to be called from a tap: browsers want one. */
export async function pairing(secret, name) {
  const none = new Uint8Array(0);
  const me = await pair(), mine = await raw(me.publicKey);
  const id = b64(await derive(secret, none, 'pilot pair 1 id', 16));
  const k = await derive(secret, none, 'pilot pair 1 mark', 32);
  const a = await ask('pair/1', { id, key: b64(mine), mark: b64(await mark(k, join('phone', mine))) });
  const mac = unb64(a.key), what = unb64(a.ask);
  if (!same(unb64(a.mark), await mark(k, join('mac', mine, mac, what, a.device)))) throw new LinkError("That isn't your Mac. Nothing was sent. Show a new code and try again.");
  const agreed = join(await agree(me.privateKey, mac), secret), about = enc.encode('pilot pair 1');
  const up = await box(await derive(agreed, secret, 'pilot pair 1 up', 32), 'encrypt');
  const down = await box(await derive(agreed, secret, 'pilot pair 1 down', 32), 'decrypt');
  const challenge = await sha(join('pilot passkey 1', what, mine, mac));
  // What the passkey hands back later says which Mac it was for.
  const user = join(await sha(mac), unb64(b64(enc.encode(a.device.slice(0, 16)))));
  let sent = null;
  return async () => {
    if (!sent) {
      let made;
      try {
        made = await navigator.credentials.create({ publicKey: {
          challenge, rp: { name: 'Pilot' }, user: { id: user, name: 'Pilot on my Mac', displayName: 'Pilot on my Mac' },
          pubKeyCredParams: [{ type: 'public-key', alg: -7 }], attestation: 'none', timeout: 120000,
          authenticatorSelection: { authenticatorAttachment: 'platform', residentKey: 'required', requireResidentKey: true, userVerification: 'required' },
        } });
      } catch (e) { throw refusal(e); }
      const auth = made.response.getAuthenticatorData ? made.response.getAuthenticatorData() : authData(new Uint8Array(made.response.attestationObject));
      sent = enc.encode(JSON.stringify({ name, client: b64(made.response.clientDataJSON), auth: b64(auth) }));
    }
    const done = await ask('pair/2', { id, box: b64(await seal(up, 1, about, sent)) });
    const yes = JSON.parse(dec.decode(await open(down, 1, about, unb64(done.box))));
    await keep('device', { id: a.device, keys: me, mine, mac, name: yes.mac });
    try { if (navigator.storage && navigator.storage.persist) navigator.storage.persist(); } catch { /* only a wish */ }
    return yes.mac;
  };
}

/** The authenticator's data in an attestation, for browsers that don't hand it out apart:
 *  the CBOR byte string after the key `authData`. */
function authData(cbor) {
  const key = enc.encode('authData');
  for (let i = 0; i + key.length + 3 < cbor.length; i++) {
    if (!key.every((c, k) => cbor[i + k] === c)) continue;
    const at = i + key.length, kind = cbor[at];
    if (kind === 0x58) return cbor.slice(at + 2, at + 2 + cbor[at + 1]);
    if (kind === 0x59) return cbor.slice(at + 3, at + 3 + (cbor[at + 1] << 8) + cbor[at + 2]);
  }
  throw new LinkError("The passkey couldn't be read.");
}

/** For a browser that has no key but was let in before: what its cookie says, or null. The
 *  step it returns asks for Face ID, from a tap. */
export async function returning() {
  let a;
  try { a = await ask('back/1', {}); } catch (e) { if (e.status === 404) return null; throw e; }
  const mac = unb64(a.key);
  return async () => {
    const me = await pair(), mine = await raw(me.publicKey);
    let got;
    try {
      got = await navigator.credentials.get({ publicKey: {
        challenge: await sha(join('pilot passkey back 1', unb64(a.ask), mine, mac)), timeout: 120000, userVerification: 'required',
        allowCredentials: [{ type: 'public-key', id: unb64(a.passkey), transports: ['internal'] }],
      } });
    } catch (e) { throw refusal(e); }
    const whose = got.response.userHandle && new Uint8Array(got.response.userHandle);
    if (!whose || !same(whose.slice(0, 32), await sha(mac))) throw new LinkError("That isn't your Mac. Nothing was sent.");
    const done = await ask('back/2', { ask: a.ask, key: b64(mine), client: b64(got.response.clientDataJSON), auth: b64(got.response.authenticatorData), sig: b64(got.response.signature) });
    await keep('device', { id: done.device, keys: me, mine, mac, name: done.mac });
    return done.mac;
  };
}

// ---- Through Pilot's own tunnel: one connection for many messages, each with a number.

class Line {
  constructor() {
    this.waits = new Map();
    this.n = 0;
    this.ws = new WebSocket(`${location.protocol === 'https:' ? 'wss' : 'ws'}://${location.host}/line`);
    this.ws.binaryType = 'arraybuffer';
    this.ready = new Promise((done, fail) => {
      this.ws.onopen = done;
      this.ws.onclose = this.ws.onerror = () => { this.#over(); fail(); };
    });
    this.ready.catch(() => {});
    setTimeout(() => { if (this.ws.readyState === 0) this.close(); }, 10000);
    this.ws.onmessage = ({ data }) => {
      const v = new DataView(data), wait = this.waits.get(v.getUint32(0));
      if (!wait) return;
      const status = v.getUint16(4), body = new Uint8Array(data, 6);
      if (status === 200) wait.done(body); else wait.fail(refused(status, dec.decode(body)));
    };
  }

  close() {
    this.#over();
    this.ws.close();
  }

  #over() {
    this.closed = true;
    for (const w of [...this.waits.values()]) w.fail(new LinkError(AWAY, 'away'));
  }

  /** The answer to one message. */
  send(message, signal) {
    const n = this.n = (this.n + 1) >>> 0;
    return new Promise((done, fail) => {
      const end = (f) => (x) => { clearTimeout(late); signal?.removeEventListener('abort', stop); this.waits.delete(n); f(x); };
      const stop = () => end(fail)(new DOMException('Stopped', 'AbortError'));
      // The Mac answers within 38 seconds, if only to say it is busy: the line is dead.
      const late = setTimeout(() => this.close(), 45000);
      if (signal?.aborted) { clearTimeout(late); stop(); return; }
      signal?.addEventListener('abort', stop);
      this.waits.set(n, { done: end(done), fail: end(fail) });
      const head = new Uint8Array(4);
      new DataView(head.buffer).setUint32(0, n);
      this.ws.send(join(head, message));
    });
  }
}

/** Two lines, so that a large file doesn't hold up the screen. */
const lines = new Map();
// A phone that slept, or changed networks, may hold a line that is dead and not know it.
const redial = () => { for (const l of lines.values()) l.close(); lines.clear(); };
let hid = 0;
document.addEventListener('visibilitychange', () => {
  if (document.hidden) hid = Date.now();
  else if (hid && Date.now() - hid > 20000) redial();
});
addEventListener('online', redial);

/** Says a sealed message on a line; by a request of its own when none can be had. */
async function online(which, message, signal) {
  let line = lines.get(which);
  if (!line || line.closed) {
    try { line = new Line(); } catch { return null; }
    lines.set(which, line);
  }
  try { await line.ready; } catch { return null; }
  if (signal?.aborted) throw new DOMException('Stopped', 'AbortError');
  return line.closed ? null : line.send(message, signal);
}

// ---- A visit, and what is said in it.

export class Link {
  constructor(device) {
    this.device = device;
    this.at = null;
    this.opening = null;
  }

  /** The keys for this visit, from the lasting ones and a pair made for it. */
  async #open() {
    const d = this.device, once = await pair(), mine = await raw(once.publicKey);
    const a = await ask('visit', { device: d.id, key: b64(d.mine), once: b64(mine) });
    const id = unb64(a.visit), theirs = unb64(a.once);
    const agreed = join(await agree(once.privateKey, theirs), await agree(d.keys.privateKey, theirs), await agree(once.privateKey, d.mac), await agree(d.keys.privateKey, d.mac));
    const salt = await sha(join(d.id, id, d.mine, d.mac, mine, theirs));
    const up = await box(await derive(agreed, salt, 'pilot web 1 up', 32), 'encrypt');
    const down = await box(await derive(agreed, salt, 'pilot web 1 down', 32), 'decrypt');
    let word;
    try { word = dec.decode(await open(down, 0, id, unb64(a.word))); } catch { /* not the Mac's */ }
    if (word !== 'welcome') throw new LinkError("That isn't your Mac. Nothing was sent.");
    return { id, up, down, n: 0, line: a.line === true };
  }

  async #visit() {
    if (this.at) return this.at;
    if (!this.opening) this.opening = this.#open().finally(() => { this.opening = null; });
    this.at = await this.opening;
    return this.at;
  }

  /** Says something, with bytes after it when there are any: `{data, bytes}`. */
  async say(what, bytes = null, signal = undefined) {
    const head = enc.encode(JSON.stringify(what)), size = new Uint8Array(4);
    new DataView(size.buffer).setUint32(0, head.length);
    const message = bytes ? join(size, head, bytes) : join(size, head);
    for (let k = 0; ; k++) {
      const v = await this.#visit(), n = ++v.n;
      let got;
      try {
        const sealed = join(v.id, number(n), await seal(v.up, n, v.id, message));
        this.lined = v.line;
        got = v.line ? await online(what.do === 'look' ? 'screen' : 'chat', sealed, signal) : null;
        got ??= new Uint8Array(await (await post('say', sealed, signal)).arrayBuffer());
      } catch (e) {
        // The visit is over (the page slept, Pilot started again): a new one, once. The Mac
        // took nothing of a message it answers so.
        if (e.status === 401 && k < 2) { if (this.at === v) this.at = null; continue; }
        throw e;
      }
      if (got.length < 28 || !same(got.slice(0, 8), number(n))) throw new LinkError('That answer was changed on its way.');
      let data;
      try { data = await open(v.down, n, v.id, got.slice(8)); } catch { throw new LinkError('That answer was changed on its way.'); }
      const len = new DataView(data.buffer, data.byteOffset).getUint32(0);
      const said = JSON.parse(dec.decode(data.slice(4, 4 + len)));
      if (said.status !== 'ok') throw new LinkError(typeof said.data === 'string' ? said.data : "That didn't work.");
      return { data: said.data, bytes: data.slice(4 + len) };
    }
  }
}
