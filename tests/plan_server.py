#!/usr/bin/env python3
"""A made-up online model that does what the message says, for trying Pilot's rules on a Mac. On this computer
only, with no key and no cost.

    python3 -I tests/plan_server.py --home DIR      writes a HOME for a test copy of Pilot, in a new folder
    python3 -I tests/plan_server.py [PORT] [LOG]    listens on 127.0.0.1:9915

Write "do: " and lines of a plan with ";;" between them, and the model answers with that plan, then with done:

    do: type "ls -la" ;; key return
    do: click "Reply"

Any other message is answered with "Lima." and done; one that begins with "long" with 9,000 characters that end in
"the very end". To Pilot it is a model of Together AI, so an online one: what Pilot sends goes to LOG, a line of JSON a
request with the whole text, to look in for what should have stayed on the Mac.
"""
import json, os, re, sys, time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer


def home(folder):
    """A made-up HOME; never one that is there already."""
    settings = f"{folder}/Library/Application Support/Pilot"
    os.makedirs(folder)
    os.makedirs(settings)
    os.makedirs(f"{folder}/.pilot/providers")
    with open(f"{folder}/.pilot/providers/together.json", "w") as f:
        json.dump([{"id": "made/plan", "label": "Made plan", "images": False, "context": 131072, "thinks": False, "price": "$0.30 in, $1.20 out per million tokens"}], f)
    with open(f"{settings}/settings.toml", "w") as f:
        f.write("""together_url = "http://127.0.0.1:9915/v1"
provider = "together"
provider_model = "made/plan"
together_models = ["made/plan"]
hotkey = "ctrl-alt-p"
look = "overlay"
speak = false
live_voice = false
watch = false
auto_update = false
auto_memory = false
learn = false
app_skills = false
see_screen = false
""")
    print(f"{folder}: ready. The key for Together AI is test-key-together")


if len(sys.argv) > 2 and sys.argv[1] == "--home":
    home(sys.argv[2])
    sys.exit(0)

PORT = int(sys.argv[1]) if len(sys.argv) > 1 else 9915
LOG = sys.argv[2] if len(sys.argv) > 2 else None
LONG = "".join(f"Line {i} of a long answer about the garden.\\n" for i in range(1, 201))


def text_of(message):
    c = message["content"]
    return c if isinstance(c, str) else " ".join(p.get("text", "") for p in c)


def plan_for(messages):
    """The plan: what the command says when it is new, and done after it."""
    last = text_of(messages[-1])
    new = re.search(r"(?:^|\n)Command: (.*)\Z", last, re.S)
    if not new:
        return 'say "Done."\ndone\n' if "do: " in last else 'say "Lima."\ndone\n'
    command = new.group(1).strip()
    if "do: " in command:
        steps = command.split("do: ", 1)[1].split("\n")[0]
        return "\n".join(s.strip() for s in steps.split(";;")) + "\n"
    if command.lower().startswith("long"):
        return f'say "{LONG}the very end"\ndone\n'
    return 'say "Lima."\ndone\n'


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
        if self.path.split("?")[0] == "/v1/models":
            return self.answer(200, [{"id": "made/plan", "object": "model", "type": "chat", "display_name": "Made plan", "context_length": 131072, "pricing": {"input": 0.3, "output": 1.2}}])
        self.answer(404, {"error": {"message": "Not found"}})

    def do_POST(self):
        body = json.loads(self.rfile.read(int(self.headers.get("content-length", 0))))
        messages = body.get("messages", [])
        plan = plan_for(messages)
        # The instructions are the same each time, and name apps of their own.
        told = "\n".join(text_of(m) for m in messages if m.get("role") != "system")
        print(json.dumps({"plan": plan[:200]}), flush=True)
        if LOG:
            with open(LOG, "a") as f:
                f.write(json.dumps({"told": told, "plan": plan[:200]}) + "\n")
        self.send_response(200)
        self.send_header("content-type", "text/event-stream")
        self.send_header("connection", "close")
        self.end_headers()
        self.close_connection = True
        try:
            for i in range(0, len(plan), 24):
                c = {"model": "made/plan", "choices": [{"index": 0, "delta": {"content": plan[i:i + 24]}, "finish_reason": None}]}
                self.wfile.write(f"data: {json.dumps(c)}\n\n".encode())
                self.wfile.flush()
                time.sleep(0.005)
            self.wfile.write(b'data: {"choices":[{"index":0,"delta":{},"finish_reason":"stop"}]}\n\ndata: [DONE]\n\n')
        except (BrokenPipeError, ConnectionResetError):
            pass


print(f"The plan model listens on http://127.0.0.1:{PORT}", flush=True)
ThreadingHTTPServer(("127.0.0.1", PORT), H).serve_forever()
