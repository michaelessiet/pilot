#!/usr/bin/env python3
"""A made-up hosted model that reads a great deal, on this computer only, for testing long chats.

    python3 -I tests/long_chat_server.py PORT MODEL=WINDOW[:SAID] ... [LOG]

Each model takes WINDOW tokens, the reply's included, and refuses more in the words a real service uses;
its list says SAID, when that is given. In a test copy's settings.toml:
together_url = "http://127.0.0.1:PORT/v1"; the key is test-key-together.
Asked "what is the code in message 7?" it answers with what message 7 of the conversation it was sent says,
or that it isn't there. LOG gets a line of JSON a request: its tokens, whether it was refused, and how much
of it is the same from the start as the request before, which a real service reads from its cache.
It counts tokens in its own way, apart from Pilot's: a piece of a word up to six letters, a digit, a sign.

    python3 -I tests/long_chat_server.py --home DIR [MESSAGES]

writes a HOME for a test copy of Pilot, in a new folder: a chat of 700 made-up messages (2.9 million characters),
and settings for made/up=1048576 and made/small=131072 on port 9914, with a context window of 1M.
"""
import json, os, re, sys, time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer


def home(folder, n):
    """A made-up HOME; never one that is there already."""
    chats, lists = f"{folder}/.pilot/conversations", f"{folder}/.pilot/providers"
    os.makedirs(folder)
    os.makedirs(chats)
    os.makedirs(lists)
    settings = f"{folder}/Library/Application Support/Pilot"
    os.makedirs(settings)
    at = 1766070000000
    body = "The ferry to Setubal leaves at noon, and the market by the river is open until two. " * 48
    with open(f"{chats}/main.jsonl", "w") as f:
        for i in range(n):
            f.write(json.dumps({"at": at + i * 60000, "said": f"read message {i} of the letters", "did": [], "answer": f"{body}Its code is K{i}Q.", "ok": True}) + "\n")
    with open(f"{chats}/conversations.json", "w") as f:
        json.dump({"current": "Main", "conversations": [{"name": "Main", "file": "main.jsonl", "last": at + n * 60000, "count": n, "said": f"read message {n - 1} of the letters"}]}, f)
    with open(f"{lists}/together.json", "w") as f:
        json.dump([{"id": i, "label": label, "images": False, "context": takes, "thinks": False, "price": "$0.30 in, $1.20 out per million tokens"}
                   for i, label, takes in (("made/up", "Made up", 1048576), ("made/small", "Made small", 131072))], f)
    with open(f"{settings}/settings.toml", "w") as f:
        f.write("""together_url = "http://127.0.0.1:9914/v1"
provider = "together"
provider_model = "made/up"
together_models = ["made/up", "made/small"]
compact_at_away = 1000000
hotkey = "ctrl-alt-p"
look = "window"
speak = false
live_voice = false
watch = false
auto_update = false
auto_memory = false
see_screen = false
""")
    print(f"{folder}: {n} messages, {os.path.getsize(chats + '/main.jsonl')} bytes")


if sys.argv[1] == "--home":
    home(sys.argv[2], int(sys.argv[3]) if len(sys.argv) > 3 else 700)
    sys.exit(0)

PORT = int(sys.argv[1])
MODELS = {}
for a in sys.argv[2:]:
    if "=" in a:
        name, sizes = a.split("=")
        takes, _, said = sizes.partition(":")
        MODELS[name] = (int(takes), int(said or takes))
LOG = next((a for a in sys.argv[2:] if "=" not in a), None)
TOKEN = re.compile(r"[A-Za-z]{1,6}|\d|[^\sA-Za-z\d]|\n+| {2,}")
last = ""


def text_of(body):
    out = []
    for m in body.get("messages", []):
        c = m["content"]
        out.append(c if isinstance(c, str) else " ".join(p.get("text", "") for p in c))
    return "\n".join(out)


class H(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def log_message(self, *a):
        pass

    def answer(self, status, body):
        data = json.dumps(body).encode()
        self.send_response(status)
        self.send_header("content-type", "application/json")
        self.send_header("content-length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def do_GET(self):
        path = self.path.split("?")[0]
        if self.headers.get("authorization") != "Bearer test-key-together":
            return self.answer(401, {"error": {"message": "Invalid API key provided"}})
        if path == "/v1/models":
            return self.answer(200, [{"id": n, "object": "model", "type": "chat", "display_name": n.split("/")[-1].replace("-", " "),
                                      "context_length": said, "pricing": {"input": 0.3, "output": 1.2}} for n, (_, said) in MODELS.items()])
        self.answer(404, {"error": {"message": "Not found"}})

    def do_POST(self):
        global last
        body = json.loads(self.rfile.read(int(self.headers.get("content-length", 0))))
        name, text = body.get("model", ""), text_of(body)
        takes = MODELS.get(name, (0, 0))[0]
        n, reply = len(TOKEN.findall(text)), body.get("max_tokens", 0)
        same = len(os.path.commonprefix([text, last]))
        last = text
        refused = n + reply > takes
        line = json.dumps({"model": name, "tokens": n, "reply": reply, "takes": takes, "refused": refused, "characters": len(text), "same": same})
        print(line, flush=True)
        if LOG:
            with open(LOG, "a") as f:
                f.write(line + "\n")
        if refused:
            return self.answer(400, {"error": {"message": f"This model's maximum context length is {takes} tokens. However, you requested {n + reply} tokens ({n} in the messages, {reply} in the completion).", "type": "invalid_request_error"}})
        asked = (re.findall(r"Command: .*?message (\d+)", text) or [""])[-1]
        found = re.search(rf"read message {asked} of.*?code is (K\d+Q)", text, re.S) if asked else None
        plan = f'say "It is {found.group(1)}."\ndone\n' if found else 'say "I can\'t see that message."\ndone\n'
        self.send_response(200)
        self.send_header("content-type", "text/event-stream")
        self.send_header("connection", "close")
        self.end_headers()
        self.close_connection = True
        try:
            for i in range(0, len(plan), 6):
                c = {"model": name, "choices": [{"index": 0, "delta": {"content": plan[i:i + 6]}, "finish_reason": None}]}
                self.wfile.write(f"data: {json.dumps(c)}\n\n".encode())
                self.wfile.flush()
                time.sleep(0.005)
            self.wfile.write(b'data: {"choices":[{"index":0,"delta":{},"finish_reason":"stop"}]}\n\ndata: [DONE]\n\n')
        except (BrokenPipeError, ConnectionResetError):
            pass


print(f"The long chat's made-up model listens on http://127.0.0.1:{PORT}", flush=True)
ThreadingHTTPServer(("127.0.0.1", PORT), H).serve_forever()
