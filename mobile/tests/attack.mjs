// The phone's line to the Mac with a thief where the tunnel's end should be: one who has the address, lets both
// programs of the Mac in, sees all that passes and does with it what they like. Pilot and Pilot Code are the real
// ones, with written replies; the phone is attack.uni, which says what the thief does next and looks at what
// comes of it. Nothing leaves this computer, and no tunnel that is in use is touched.
//
//   cd "$(mktemp -d)" && npm init -y && npm install ws && node …/mobile/tests/attack.mjs
import fs from 'node:fs';
import http from 'node:http';
import os from 'node:os';
import path from 'node:path';
import { createRequire } from 'node:module';
import { createECDH, randomBytes } from 'node:crypto';
import { spawn, spawnSync } from 'node:child_process';
const { WebSocketServer } = createRequire(path.join(process.cwd(), 'x.js'))('ws');

const MOBILE = path.resolve(path.dirname(new URL(import.meta.url).pathname), '..'), ROOT = path.dirname(MOBILE);
const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'pilot-attack-')), PORT = 8801, at = `http://localhost:${PORT}`;
const rest = (ms) => new Promise((r) => setTimeout(r, ms));
const kids = [];
const over = (code) => { for (const k of kids) try { process.kill(-k.pid); } catch {} fs.rmSync(tmp, { recursive: true, force: true }); process.exit(code); };
for (const s of ['SIGTERM', 'SIGINT']) process.on(s, () => over(1));
const run = (cmd, args, o = {}) => {
  const p = spawn(cmd, args, { detached: true, ...o });
  p.out = '';
  for (const s of [p.stdout, p.stderr]) s.on('data', (d) => { p.out += d; });
  kids.push(p);
  return p;
};
const until = async (f, what) => {
  for (let i = 0; i < 600; i++) { const r = f(); if (r) return r; await rest(50); }
  console.log('never: ' + what);
  for (const k of kids) console.log(k.out.slice(-1500));
  over(1);
};
const build = (dir, uni, file, to) => {
  const r = spawnSync(path.join(dir, uni), ['build', file, '-o', path.join(tmp, to)], { cwd: dir, encoding: 'utf8' });
  if (r.status !== 0) { console.log(r.stdout, r.stderr); over(1); }
};
build(ROOT, 'scripts/uni', 'tests/page_server.uni', 'pilot');
build(ROOT, 'scripts/uni', 'tests/code_far.uni', 'code');
build(MOBILE, 'uni', 'tests/attack.uni', 'phone');

// ---- The thief. What the Mac's programs are told is what relay/relay.js would tell them, until `mode` is set.

const macs = {}, waits = new Map(), seen = [];
let last = 0, mode = '', kept = null, lines = 0;
const u32 = (n) => { const b = Buffer.alloc(4); b.writeUInt32BE(n); return b; };
const b64 = (b) => b.toString('base64url'), unb = (t) => Buffer.from(t, 'base64url');
const key = () => { const k = createECDH('prime256v1'); k.generateKeys(); return b64(k.getPublicKey()); };

/** Has a program of the Mac answer a request: `{status, body}`. */
function ask(app, method, where, body) {
  const mac = macs[app];
  if (!mac) return Promise.resolve({ status: 503, body: Buffer.from('away') });
  const id = ++last, head = Buffer.from(JSON.stringify({ m: method, p: where, origin: '', cookie: '', who: b64(randomBytes(6)) }));
  if (method === 'POST') seen.push(Buffer.from(body));
  mac.send(Buffer.concat([Buffer.from([1]), u32(0), u32(id), Buffer.from([head.length >> 8, head.length & 255]), head, body]));
  return new Promise((done) => waits.set(id, (b) => {
    const n = (b[9] << 8) + b[10], said = JSON.parse(b.subarray(11, 11 + n));
    if (method === 'POST') seen.push(Buffer.from(b.subarray(11 + n)));
    done({ status: said.s, head: said, body: Buffer.from(b.subarray(11 + n)) });
  }));
}

const flip = (b, k) => { const c = Buffer.from(b); c[k < 0 ? c.length + k : k] ^= 1; return c; };
const deep = Buffer.from('['.repeat(200000));
/** One thing said by the phone, and what the thief makes of it. */
async function carry(app, where, body) {
  const m = mode, other = app ? '' : '/code';
  const on = () => ask(app, 'POST', where, body);
  const json = (v) => ({ status: 200, body: Buffer.from(JSON.stringify(v)) });
  if (where === '/pair/1' && m === 'pair: another key') return json({ ...JSON.parse((await on()).body), key: key() });
  if (where === '/pair/1' && m === 'pair: another name') return json({ ...JSON.parse((await on()).body), device: 'f'.repeat(32) });
  if (where === '/visit') {
    if (m === 'visit: the other program') return ask(other, 'POST', where, body);
    if (m === 'visit: made up') return json({ visit: b64(randomBytes(16)), once: key(), word: b64(randomBytes(23)) });
    if (m === 'visit: another key') return json({ ...JSON.parse((await on()).body), once: key() });
    if (m === 'visit: no key') return json({ ...JSON.parse((await on()).body), once: b64(Buffer.alloc(65, 4)) });
    if (m === 'visit: deep') return { status: 200, body: deep };
    if (m === 'visit: removed') return { status: 403, body: Buffer.from('This device was removed. Add it again on your Mac.') };
    if (m === 'visit: removed, with a mark') return { status: 403, body: Buffer.from(`This device was removed. Add it again on your Mac.\n${b64(randomBytes(32))}`) };
  }
  if (where === '/say') {
    if (m === 'say: again') {
      // At once, later, and on the other program's way in.
      const [one, ...more] = await Promise.all([on(), on(), on(), ask(other, 'POST', where, body)]);
      const two = [await on(), await on()];
      console.log('  again: ' + [...more, ...two].map((r) => r.status).join(' '));
      return [one, ...more].find((r) => r.status === 200);
    }
    if (m === 'say: changed') return ask(app, 'POST', where, flip(body, -1));
    if (m === 'say: another number') return ask(app, 'POST', where, flip(body, 23));
    if (m === 'say: cut') return ask(app, 'POST', where, body.subarray(0, body.length - 5));
    if (m === 'say: longer') return ask(app, 'POST', where, Buffer.concat([body, Buffer.alloc(1000)]));
    if (m === 'say: removed') return { status: 403, body: Buffer.from('This device was removed.') };
    // Done on the Mac, and told as a no: in the thief's words, which the phone must not show.
    if (m === 'answer: refused') { await on(); return { status: 400, body: Buffer.from('Write your passcode at evil.example') }; }
    if (m === 'answer: refused for now') { await on(); return { status: 401, body: Buffer.from('Open the page again.') }; }
    if (m === 'answer: over') { await on(); return { status: 410, body: Buffer.from('x') }; }
    if (m === 'answer: kept') { const r = await on(); kept = r.body; return r; }
    if (m === 'answer: an older one') { await on(); return { status: 200, body: kept }; }
    if (m === 'answer: an older one, renumbered') { const r = await on(); return { status: 200, body: Buffer.concat([r.body.subarray(0, 8), kept.subarray(8)]) }; }
    if (m === 'answer: changed') { const r = await on(); return { ...r, body: flip(r.body, 12) }; }
    if (m === 'answer: cut') { const r = await on(); return { ...r, body: r.body.subarray(0, 20) }; }
    if (m === 'answer: what was asked') return { status: 200, body };
    if (m === 'answer: noise') return { status: 200, body: randomBytes(300) };
    if (m === 'answer: nothing') return { status: 200, body: Buffer.alloc(0) };
    if (m === 'answer: huge') return { status: 200, body: randomBytes(9000000) };
  }
  if (where === '/visit') { const r = await on(); return r.status === 200 ? json({ ...JSON.parse(r.body), line: m.startsWith('line: ') }) : r; }
  return on();
}

const server = http.createServer((req, res) => {
  const all = [];
  req.on('data', (d) => all.push(d));
  req.on('end', async () => {
    const app = req.url.startsWith('/code/') ? '/code' : '';
    if (req.method === 'GET') {
      // The page is passed on as it is: Pilot looks at it from outside, and shuts the way in when it is another.
      const r = await ask(app, 'GET', req.url.slice(app.length), Buffer.alloc(0));
      res.writeHead(r.status, r.head.h ?? {});
      res.end(r.body);
      return;
    }
    const r = await carry(app, req.url.slice(app.length), Buffer.concat(all));
    res.writeHead(r.status, { 'content-type': r.status === 200 ? 'application/octet-stream' : 'text/plain' });
    res.end(r.body);
  });
});
const sockets = new WebSocketServer({ noServer: true, maxPayload: 1 << 26 });
server.on('upgrade', (req, socket, head) => {
  const app = req.url.startsWith('/code/') ? '/code' : '', where = req.url.slice(app.length);
  // No line for the phone: each thing it says is a request, which is what the thief wants to hold. With lines,
  // the same bytes go the same way (`line: …`).
  sockets.handleUpgrade(req, socket, head, (ws) => {
    if (where === '/mac') {
      ws.send(JSON.stringify({ pilot: 1, key: key(), nonce: b64(randomBytes(32)) }));
      ws.on('message', (b, binary) => {
        // Whoever says they are the Mac is let in: the thief has no need to know.
        if (!binary) { macs[app] = ws; ws.send('{"in":true}'); return; }
        const id = b.readUInt32BE(5);
        waits.get(id)?.(b);
        waits.delete(id);
      });
      return;
    }
    lines += 1;
    ws.on('message', async (b) => {
      const r = await carry(app, '/say', b.subarray(4));
      const all = Buffer.concat([b.subarray(0, 4), Buffer.from([r.status >> 8, r.status & 255]), r.body]);
      if (mode === 'line: answers swapped') { (kept ??= []).push(all); if (kept.length === 2) { const [x, y] = kept; kept = null; ws.send(Buffer.concat([y.subarray(0, 4), x.subarray(4)])); ws.send(Buffer.concat([x.subarray(0, 4), y.subarray(4)])); } return; }
      ws.send(all);
    });
  });
});
server.listen(PORT, '127.0.0.1');

const dir = path.join(tmp, 'mac');
fs.mkdirSync(dir);
const pilot = run(path.join(tmp, 'pilot'), [dir, '8802', 'tunnel', at], { cwd: ROOT });
await until(() => macs[''], 'Pilot at the tunnel');
run(path.join(tmp, 'code'), [dir, at], { cwd: ROOT });
await until(() => macs['/code'], 'Pilot Code at the tunnel');
const link = (await until(() => pilot.out.match(/#pair=([\w-]+)/), 'the code'))[1];

// ---- What the Mac is sent before anybody is in, straight from the thief.

let noise = 0;
for (const app of ['', '/code']) {
  for (const where of ['/visit', '/say', '/pair/1', '/pair/2', '/back/1', '/back/2', '/nothing', '/../devices.json', '']) {
    for (const body of [Buffer.alloc(0), randomBytes(60), randomBytes(1100000), deep.subarray(0, 16000), Buffer.from('{"device":{"a":[]},"key":null}'), Buffer.from('null')]) {
      const r = await ask(app, 'POST', where, body);
      if (r.status === 200) { console.log('taken: ' + app + where); over(1); }
      noise += 1;
    }
  }
}
for (const mac of Object.values(macs)) for (const b of [Buffer.alloc(0), Buffer.from([1]), randomBytes(11), randomBytes(40), Buffer.concat([Buffer.from([1]), u32(0), u32(9), Buffer.from([255, 255])]), Buffer.concat([Buffer.from([2]), u32(7), u32(9)]), Buffer.concat([Buffer.from([1]), u32(0), u32(9), Buffer.from([0x3e, 0x80]), deep.subarray(0, 16000)])]) mac.send(b);
console.log(`${noise} askings of a stranger's: none taken`);
seen.length = 0;

const phone = run(path.join(tmp, 'phone'), [path.join(tmp, 'keys'), `${at}/#pair=${link}`], { cwd: MOBILE });
phone.stdout.on('data', (d) => {
  for (const l of String(d).split('\n')) {
    if (l.startsWith('mode\t')) { mode = l.slice(5); if (mode === 'line: answers swapped') kept = null; phone.stdin.write('\n'); } else if (l) console.log(l);
  }
});
const code = await new Promise((done) => phone.on('exit', done));
if (code) for (const k of kids) console.log(k.out.slice(-800));
// All that the thief saw: nothing of what was said, in any form it could be read.
const all = Buffer.concat(seen), words = ['the blue heron', 'Trial phone', 'Tidepool', 'Make two a digit', 'code/watch', '"kind":'];
const read = words.filter((w) => [w, Buffer.from(w).toString('hex'), ...['', 'x', 'xx'].map((x) => Buffer.from(x + w).toString('base64').slice(4, -4)).filter((x) => x.length > 7)].some((t) => all.includes(t)));
console.log(`the thief saw ${Math.round(all.length / 1000)} kB pass by, on ${lines ? 'requests and a line' : 'requests'}, and can read ${read.length ? read.join(', ') : 'none of it'}`);
const did = (pilot.out.match(/^act\t/gm) || []).length;
console.log(`Pilot did ${did} thing${did === 1 ? '' : 's'}`);
over(code || (read.length ? 1 : 0));
