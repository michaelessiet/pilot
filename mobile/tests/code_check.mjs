// The phone app's Code section against Pilot Code, on this computer: the tunnel's end in wrangler, Pilot (which
// lets the phone in, and is closed then), Pilot Code with agents on written replies, and the app by touch.
//
//   cd "$(mktemp -d)" && npm init -y && npm install wrangler@4 && node …/mobile/tests/code_check.mjs
//
// (Run from a folder that has the package; nothing is sent to Cloudflare, and no model is asked.)
// With --hold it prints the link that lets a phone in and waits, for an app on a simulator: Return closes Pilot,
// and Return again ends it all. A line `cut` cuts the next answer on Pilot Code's line, as a bad connection.
import fs from 'node:fs';
import net from 'node:net';
import os from 'node:os';
import path from 'node:path';
import { spawn, spawnSync } from 'node:child_process';

const MOBILE = path.resolve(path.dirname(new URL(import.meta.url).pathname), '..'), ROOT = path.dirname(MOBILE);
const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'pilot-code-phone-')), PORT = 8797, RELAY = 8795, at = `http://localhost:${PORT}`;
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
const hold = process.argv.includes('--hold');
if (!hold) build(MOBILE, 'uni', 'tests/code_whole.uni', 'phone');

const dir = path.join(tmp, 'mac');
fs.mkdirSync(dir);
// A bad connection, when the phone asks for one: what it says arrives, and the answer doesn't.
let bad = false;
const way = net.createServer((phone) => {
  const on = net.connect(RELAY, '127.0.0.1');
  let lined = null;
  phone.on('data', (d) => { lined ??= d.toString('latin1').startsWith('GET /code/line'); on.write(d); });
  on.on('data', (d) => { if (lined && bad) { bad = false; console.log('(cut)'); phone.destroy(); on.destroy(); } else phone.write(d); });
  for (const [a, b] of [[phone, on], [on, phone]]) { a.on('end', () => b.end()); a.on('error', () => b.destroy()); }
}).listen(PORT, '127.0.0.1');
const pilot = run(path.join(tmp, 'pilot'), [dir, '8796', 'tunnel', at], { cwd: ROOT });
const name = (await until(() => pilot.out.match(/name\t(\w+)/), 'the Mac’s name'))[1];
const worker = path.join(tmp, 'relay');
fs.mkdirSync(worker);
for (const f of ['relay.js', 'pages.json', 'wrangler.toml']) fs.copyFileSync(path.join(ROOT, 'relay', f), path.join(worker, f));
const relay = run(path.resolve('node_modules/.bin/wrangler'), ['dev', '--port', RELAY, '--ip', '127.0.0.1', '--inspector-port', RELAY + 1000, '--var', `MACS:${name}`].map(String), { cwd: worker, env: { ...process.env, WRANGLER_SEND_METRICS: 'false', CI: '1' } });
await until(() => relay.out.includes('Ready on'), 'the tunnel’s end');
run(path.join(tmp, 'code'), [dir, at], { cwd: ROOT });
const link = (await until(() => pilot.out.match(/#pair=([\w-]+)/), 'the code'))[1];
if (hold) {
  // Each line read: `cut` arms a bad connection, anything else is a Return.
  const lines = [];
  let waiting = null;
  process.stdin.on('data', (d) => {
    for (const l of String(d).split('\n').slice(0, -1)) {
      if (l.trim() === 'cut') { bad = true; console.log('(armed)'); } else if (waiting) { const w = waiting; waiting = null; w(); } else lines.push(l);
    }
  });
  const entered = () => new Promise((done) => { if (lines.length) { lines.shift(); done(); } else waiting = done; });
  console.log(`link	${at}/#pair=${link}`);
  await entered();
  process.kill(-pilot.pid);
  console.log('Pilot is closed');
  await entered();
  over(0);
}
const phone = run(path.join(tmp, 'phone'), [path.join(tmp, 'keys'), `${at}/#pair=${link}`], { cwd: MOBILE });
phone.stdout.pipe(process.stdout);
phone.stdout.on('data', (d) => { if (String(d).includes('a bad connection')) bad = true; });
await until(() => phone.out.includes('let in') || phone.exitCode !== null, 'the phone is let in');
process.kill(-pilot.pid);
await rest(300);
phone.stdin.write('\n');
const code = await new Promise((done) => (phone.exitCode !== null ? done(phone.exitCode) : phone.on('exit', done)));
if (code) for (const k of kids) console.log(k.out.slice(-800));
over(code ?? 1);
