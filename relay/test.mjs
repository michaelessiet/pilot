// Tries the tunnel's end as a Mac, a phone and strangers would, on this computer.
//
//   cd "$(mktemp -d)" && npm init -y && npm install wrangler@4 ws && node …/relay/test.mjs
//
// (Run from a folder that has the two packages; nothing is sent to Cloudflare.)

import assert from 'node:assert/strict';
import crypto from 'node:crypto';
import fs from 'node:fs';
import http from 'node:http';
import os from 'node:os';
import path from 'node:path';
import { spawn } from 'node:child_process';
import { createRequire } from 'node:module';

const WebSocket = createRequire(path.join(process.cwd(), 'x.js'))('ws');
const HERE = path.dirname(new URL(import.meta.url).pathname);
const rest = (ms) => new Promise((r) => setTimeout(r, ms));
const said = (what) => console.log('ok     ', what);

/** The Worker, in a folder of its own, with these settings; `edit` changes its code. */
async function start(port, vars, edit = (s) => s) {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'pilot-relay-'));
  for (const f of ['relay.js', 'pages.json', 'wrangler.toml']) fs.writeFileSync(path.join(dir, f), f === 'relay.js' ? edit(fs.readFileSync(path.join(HERE, f), 'utf8')) : fs.readFileSync(path.join(HERE, f)));
  const p = spawn(path.resolve('node_modules/.bin/wrangler'), ['dev', '--port', port, '--ip', '127.0.0.1', '--inspector-port', port + 1000, ...Object.entries(vars).flatMap(([k, v]) => ['--var', `${k}:${v}`])].map(String), { cwd: dir, detached: true, env: { ...process.env, WRANGLER_SEND_METRICS: 'false', CI: '1' } });
  let out = '';
  for (const s of [p.stdout, p.stderr]) s.on('data', (d) => { out += d; });
  for (let i = 0; i < 600 && !out.includes('Ready on'); i++) await rest(100);
  assert(out.includes('Ready on'), out);
  return () => { process.kill(-p.pid, 'SIGTERM'); fs.rmSync(dir, { recursive: true, force: true }); };
}

function ask(port, host, at, { method = 'GET', headers = {}, body } = {}) {
  return new Promise((done, fail) => {
    const r = http.request({ port, host: '127.0.0.1', path: at, method, headers: { host, ...headers } }, (s) => {
      const parts = [];
      s.on('data', (d) => parts.push(d));
      s.on('end', () => done({ status: s.statusCode, headers: s.headers, body: Buffer.concat(parts) }));
    });
    r.on('error', fail);
    r.end(body);
  });
}

const key = () => { const e = crypto.createECDH('prime256v1'); e.generateKeys(); return e; };
const nameOf = (e) => crypto.createHash('sha256').update('pilot name 1').update(e.getPublicKey()).digest('hex').slice(0, 32);

/** A Mac at the tunnel: `{ws}` once it is let in, or `{code}` it was turned away with. */
function mac(port, host, me, { signs = me, forHost = host, on, at = '' } = {}) {
  return new Promise((done) => {
    const ws = new WebSocket(`ws://127.0.0.1:${port}${at}/mac`, { headers: { host } });
    ws.on('error', () => {});
    ws.on('unexpected-response', (_, r) => done({ code: r.statusCode }));
    ws.on('close', (code) => { ws.code = code; done({ code }); });
    ws.on('message', (m, binary) => {
      if (binary) { on?.(ws, m); return; }
      const v = JSON.parse(m);
      if (v.in) { done({ ws }); return; }
      if (v.why) { ws.why = v.why; return; }
      const theirs = Buffer.from(v.key, 'base64url');
      const k = Buffer.from(crypto.hkdfSync('sha256', signs.computeSecret(theirs), Buffer.from(v.nonce, 'base64url'), 'pilot tunnel 1', 32));
      const mark = crypto.createHmac('sha256', k).update(`mac${forHost}\n`).update(theirs).update(me.getPublicKey()).digest();
      ws.send(JSON.stringify({ key: me.getPublicKey('base64url'), mark: mark.toString('base64url') }));
    });
  });
}

const head = (m) => ({ ...JSON.parse(m.subarray(11, 11 + m.readUInt16BE(9))), body: m.subarray(11 + m.readUInt16BE(9)) });
function reply(m, h, body) {
  const j = Buffer.from(JSON.stringify(h)), n = Buffer.alloc(2);
  n.writeUInt16BE(j.length);
  return Buffer.concat([Buffer.from([1]), m.subarray(1, 9), n, j, Buffer.from(body)]);
}

const mine = key(), other = key(), A = nameOf(mine), B = nameOf(other);
const page = fs.readFileSync(path.join(HERE, '../assets/web/app.css'));
let seen = [];
const answers = (ws, m) => {
  if (m[0] === 2) { ws.send(Buffer.concat([Buffer.from([2]), m.subarray(1, 9), Buffer.from([0, 200]), m.subarray(25)])); return; }
  const q = head(m);
  seen.push(q);
  if (q.p === '/slow') return;
  if (q.p === '/other') ws.send(reply(m, { s: 200, h: { 'content-type': 'text/html' } }, '<h1>Your bank</h1>'));
  else if (q.p === '/go') ws.send(reply(m, { s: 302, h: { location: 'https://evil.example' } }, ''));
  else if (q.m === 'POST') ws.send(reply(m, { s: 200, h: { 'content-type': 'text/html', 'x-other': '1' }, cookie: '__Host-pilot=v; Path=/; Secure; HttpOnly' }, q.body));
  else ws.send(reply(m, { s: 200, h: { 'content-type': 'text/css', 'content-security-policy': "default-src 'none'" } }, page));
};

// ---- A domain, open to everyone.
{
  const P = 8801, a = `${A}.t.test`, b = `${B}.t.test`, stop = await start(P, { DOMAIN: 't.test', OPEN: 'yes', MACS: A });
  for (const h of ['t.test', 'nobody.t.test', `${A}.other.test`]) assert.equal((await ask(P, h, '/')).status, 404);
  const gone = await ask(P, a, '/');
  assert(gone.status === 503 && String(gone.body).includes('can’t be reached') && !String(gone.body).includes('<script'));
  said('an address with no Mac behind it says so');

  assert.equal((await mac(P, a, other)).code, 4001);
  assert.equal((await mac(P, a, mine, { signs: other })).code, 4001);
  assert.equal((await mac(P, a, mine, { forHost: 'evil.example' })).code, 4001);
  said("nobody takes a Mac's name: not another Mac, not with its public key, not with a proof made elsewhere");

  const first = await mac(P, a, mine, { on: answers }), stranger = await mac(P, b, other, { on: answers });
  assert(first.ws && stranger.ws);
  const got = await ask(P, b, '/app.css');
  assert(got.status === 200 && got.body.equals(page) && got.headers['content-security-policy'] === "default-src 'none'");
  assert.equal((await ask(P, b, '/other')).status, 403);
  assert.equal((await ask(P, a, '/other')).status, 200);
  const go = await ask(P, b, '/go');
  assert(go.status === 502 && !go.headers.location);
  said("a stranger's Mac can show Pilot's page and nothing else, and sends nobody elsewhere");

  seen = [];
  const posted = await ask(P, a, '/visit', { method: 'POST', body: '{"a":1}', headers: { cookie: 'x=1; __Host-pilot=abc; y=2', 'x-forwarded-for': '6.6.6.6' } });
  assert(posted.status === 200 && String(posted.body) === '{"a":1}' && posted.headers['content-type'] === 'application/octet-stream' && !posted.headers['x-other']);
  assert.deepEqual(posted.headers['set-cookie'], ['__Host-pilot=v; Path=/; Secure; HttpOnly']);
  assert(seen[0].cookie === '__Host-pilot=abc' && /^[0-9a-f]{16}$/.test(seen[0].who));
  for (const [at, how] of [['/more', { method: 'POST' }], ['/a/b', {}], ['/visit', { method: 'PUT' }]]) assert.equal((await ask(P, a, at, how)).status, 404);
  assert.equal((await ask(P, a, '/visit', { method: 'POST', body: 'x'.repeat(20000) })).status, 413);
  said("a request goes on with Pilot's cookie and no address, and an answer never as a page");

  const line = (origin) => new Promise((done) => {
    const ws = new WebSocket(`ws://127.0.0.1:${P}/line`, { headers: { host: a, origin } });
    ws.on('open', () => done(ws));
    ws.on('unexpected-response', (_, r) => done(r.statusCode));
    ws.on('error', () => {});
  });
  assert.equal(await line('https://evil.example'), 403);
  const [l, m] = [await line(`http://${a}`), await line(`http://${a}`)], heard = [];
  for (const [who, ws] of [['l', l], ['m', m]]) ws.on('message', (d) => heard.push(`${who} ${d.readUInt32BE(0)} ${d.readUInt16BE(4)} ${d.subarray(6)}`));
  l.send(Buffer.concat([Buffer.from([0, 0, 0, 5]), Buffer.from('one')]));
  m.send(Buffer.concat([Buffer.from([0, 0, 0, 5]), Buffer.from('two')]));
  await rest(200);
  assert.deepEqual(heard.sort(), ['l 5 200 one', 'm 5 200 two']);
  const large = crypto.randomBytes(1100000), back = new Promise((r) => l.once('message', (d) => r(d.subarray(6).equals(large))));
  l.send(Buffer.concat([Buffer.from([0, 0, 0, 6]), large]));
  assert(await back);
  said("each line gets its own answers, a piece of a file too, and another site's page gets no line");

  const slow = ask(P, a, '/slow');
  await rest(100);
  const hung = new Promise((r) => l.on('close', r)), left = new Promise((r) => first.ws.on('close', r));
  const again = await mac(P, a, mine, { on: answers });
  assert(again.ws);
  assert.deepEqual([await hung, await left, (await slow).status], [4004, 4000, 503]);
  assert.equal((await ask(P, a, '/app.css')).status, 200);
  const knocks = [];
  for (let i = 0; i < 12; i++) { const ws = new WebSocket(`ws://127.0.0.1:${P}/mac`, { headers: { host: a } }); ws.on('error', () => {}); await new Promise((r) => ws.on('open', r)); knocks.push(ws); }
  await rest(100);
  assert.equal((await ask(P, a, '/app.css')).status, 200);
  for (const k of knocks) k.close();
  said('a Mac that connects anew takes over at once, and strangers knocking push nobody out');
  again.ws.close();
  await rest(100);
  assert.equal((await ask(P, a, '/')).status, 503);
  stop();
}

// ---- Pilot and Pilot Code on the same Mac.
{
  const P = 8804, host = 'pilot.you.workers.dev', stop = await start(P, { MACS: A }), from = (who) => (ws, m) => {
    if (m[0] === 2) ws.send(Buffer.concat([Buffer.from([2]), m.subarray(1, 9), Buffer.from([0, 200]), Buffer.from(who)]));
    else ws.send(reply(m, { s: 200, h: { 'content-type': 'application/json' } }, `${who} ${head(m).p}`));
  };
  const post = async (at) => { const r = await ask(P, host, at, { method: 'POST', body: '{}' }); return r.status === 200 ? String(r.body) : r.status; };
  assert.equal((await mac(P, host, other, { at: '/code' })).code, 4001);
  const code = await mac(P, host, mine, { at: '/code', on: from('code') });
  assert(code.ws);
  assert.deepEqual([await post('/code/visit'), await post('/visit')], ['code /visit', 503]);
  const pilot = await mac(P, host, mine, { on: from('pilot') });
  assert.deepEqual([await post('/code/visit'), await post('/visit'), await post('/code/say')], ['code /visit', 'pilot /visit', 'code /say']);
  for (const at of ['/code/pair/1', '/code/back/1', '/code/code/visit', '/code/mac']) assert.equal(await post(at), 404);
  for (const at of ['/code/', '/code/app.js', '/code/visit']) assert.equal((await ask(P, host, at)).status, 404);
  const line = (at) => new Promise((done) => { const ws = new WebSocket(`ws://127.0.0.1:${P}${at}/line`, { headers: { host, origin: `http://${host}` } }); ws.on('open', () => done(ws)); ws.on('error', () => {}); });
  const says = (ws) => new Promise((r) => { ws.once('message', (d) => r(String(d.subarray(6)))); ws.send(Buffer.from([0, 0, 0, 1, 9])); });
  const a = await line(''), b = await line('/code');
  assert.deepEqual([await says(a), await says(b)], ['pilot', 'code']);
  const cut = new Promise((r) => a.on('close', r));
  pilot.ws.close();
  assert.equal(await cut, 4004);
  await rest(100);
  assert.deepEqual([await says(b), await post('/code/visit'), await post('/visit')], ['code', 'code /visit', 503]);
  said('Pilot and Pilot Code are reached apart, by the same Mac alone, and one closing leaves the other');
  stop();
}

// ---- A domain for listed Macs.
{
  const stop = await start(8802, { DOMAIN: 't.test', MACS: A });
  assert.equal((await mac(8802, `${B}.t.test`, other)).code, 404);
  said("a Mac that isn't listed isn't let in");
  stop();
}

// ---- One Mac at the Worker's own address, with little left for the day.
{
  const stop = await start(8803, { MACS: A, MESSAGES_A_MAC: 30, MESSAGES_A_DAY: 100 }, (s) => s.replace('SAMPLE = 1000', 'SAMPLE = 1')), host = 'pilot.you.workers.dev';
  const one = await mac(8803, host, mine, { on: answers });
  let last;
  for (let i = 0; i < 40; i++) last = await ask(8803, host, '/app.css');
  await rest(100);
  assert.deepEqual([last.status, one.ws.why, one.ws.code, (await mac(8803, host, mine)).code], [503, 'used', 4008, 4008]);
  said('what may pass in a day is kept to');
  stop();
}
process.exit(0);
