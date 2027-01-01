#!/usr/bin/env python3
"""A chat page with nobody behind it, and a model that writes done too early, for trying on a Mac that Pilot finishes
every part of a request. On this computer only, with no key and no cost.

    python3 -I tests/early_done_stand_in.py          listens on 127.0.0.1:9914

In a test copy's settings.toml:   server_kind = "openai"   server = "http://127.0.0.1:9914/v1"   model = "early"
Then:   scripts/uni run . --once "open the chat page in Safari and ask Sam if we're gaming today. Don't send it just draft it"
Before Pilot checked such a request, that ended after one call, with "Opening…". With a comma, "don't send it, just draft
it" has three parts, which Pilot checked even then: after each draft it asked again, and this model, which answers every
check with the draft, typed it five times. Both take two calls now, and leave the draft in Sam's box once.
The model opens the page, says "Opening…" and writes done, as a real one did. Told that a part isn't done, it writes the
message. Asked for a new tab, it presses the key and writes done. Each call is printed with its number, and so is anything
that is sent on the page. A real model can be tried on the same page: give Pilot its address instead.
"""
import json, re, sys, time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

PORT = int(sys.argv[1]) if len(sys.argv) > 1 else 9914
PAGE = """<!doctype html><meta charset="utf-8"><title>Chat stand-in</title>
<style>body{font:16px system-ui;margin:40px;max-width:640px}button{font:inherit;margin:4px;padding:8px 14px}textarea{font:inherit;width:100%;height:90px}</style>
<h1>Chat stand-in</h1><nav><button onclick="pick('Sam')">Sam</button><button onclick="pick('Ana')">Ana</button></nav>
<section id="chat" hidden><h2 id="who"></h2><ul id="sent"></ul><textarea id="box"></textarea><button onclick="send()">Send</button></section>
<script>
const $ = (id) => document.getElementById(id)
function pick(name) { $('chat').hidden = false; $('who').textContent = name; $('box').setAttribute('aria-label', 'Message ' + name); $('box').focus() }
function send() { const li = document.createElement('li'); li.textContent = $('box').value; $('sent').append(li); fetch('/sent', { method: 'POST', body: $('box').value }); $('box').value = '' }
$('box').addEventListener('keydown', (e) => { if (e.key === 'Enter' && !e.shiftKey) { e.preventDefault(); send() } })
</script>"""
OPENS = f'run "open -a Safari http://127.0.0.1:{PORT}/"\nexpect "Chat stand-in"\nsay "Opening…"\ndone\n'
WRITES = 'click "Sam"\ntype "Message Sam" "Hey Sam, are we gaming today?"\nsay "It is drafted for Sam, not sent."\ndone\n'
calls = 0


class H(BaseHTTPRequestHandler):
    def log_message(self, *a):
        pass

    def give(self, kind, data):
        self.send_response(200)
        self.send_header("content-type", kind)
        self.send_header("content-length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def do_GET(self):
        if self.path == "/v1/models":
            return self.give("application/json", json.dumps({"data": [{"id": "early", "object": "model"}]}).encode())
        self.give("text/html; charset=utf-8", PAGE.encode())

    def do_POST(self):
        global calls
        raw = self.rfile.read(int(self.headers.get("content-length", 0)))
        if self.path == "/sent":
            print(f"SENT on the page: {raw.decode()}", flush=True)
            return self.give("text/plain", b"ok")
        last = json.loads(raw)["messages"][-1]["content"]
        text = last if isinstance(last, str) else " ".join(p.get("text", "") for p in last)
        calls += 1
        # Only what Pilot says and what was asked: the rest of the message is the screen, which may say anything.
        asked = (re.findall(r"^Command: (.*)|^The user's command now: “(.*?)”", text, re.M) or [("", "")])[-1]
        if text.startswith("Not finished yet"):
            plan, why = WRITES, "a part isn't done: writes it"
        elif "new tab" in "".join(asked):
            plan, why = "key cmd+t\ndone\n", "a new tab"
        else:
            plan, why = OPENS, "opens the page, and done"
        print(f"{time.strftime('%H:%M:%S')} call {calls}: {why}", flush=True)
        parts = [{"choices": [{"index": 0, "delta": {"content": plan}, "finish_reason": None}]}, {"choices": [{"index": 0, "delta": {}, "finish_reason": "stop"}]}]
        self.give("text/event-stream", "".join(f"data: {json.dumps(p)}\n\n" for p in parts).encode() + b"data: [DONE]\n\n")


print(f"The chat page and its model are on http://127.0.0.1:{PORT}", flush=True)
ThreadingHTTPServer(("127.0.0.1", PORT), H).serve_forever()
