#!/usr/bin/env python3
"""A stand-in for Together AI, on this computer only, for testing Pilot without a key or any cost.

    python3 -I tests/together_stand_in.py            listens on 127.0.0.1:9913

In a test copy's settings.toml:   together_url = "http://127.0.0.1:9913/v1"
The key that works is test-key-together; any other gets 401. What was asked is printed, never the key.
It answers any command with:  say "Together stand-in heard: <command>"  then done, and a fast version four times as fast.
Written from docs.together.ai as read on 1 January 2027: a fast version is a model of its own, its id ending in -fast.
"""
import json, re, sys, time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

PORT = int(sys.argv[1]) if len(sys.argv) > 1 else 9913
DEEP = "deepseek-ai/DeepSeek-V4.1-Flash"
MODELS = [(DEEP, 0.3, 1.2), (DEEP + "-1017", 0.3, 1.2), (DEEP + "-1017-fast", 0.6, 2.4), (DEEP + "-1017-spot", 0.2, 0.8),
          (DEEP + "-1214", 0.24, 0.96), (DEEP + "-1214-fast", 0.48, 1.92), (DEEP + "-1214-spot", 0.075, 0.3), ("zai-org/GLM-5.3", 1.26, 3.96)]
LIST = [{"id": i, "object": "model", "type": "chat", "display_name": re.sub("-(fast|spot)$", "", i.split("/")[1]).replace("-", " "),
         "context_length": 1000000, "pricing": {"input": a, "output": b}} for i, a, b in MODELS]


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
        print(f"  -> {status}", flush=True)

    def key_ok(self):
        if self.headers.get("authorization") == "Bearer test-key-together":
            return True
        self.answer(401, {"error": {"message": "Invalid API key provided"}})
        return False

    def do_GET(self):
        print("GET", self.path, flush=True)
        path = self.path.split("?")[0]
        if self.key_ok():
            if path == "/v1/models":
                self.answer(200, LIST)
            elif path == "/v2/supported-models":
                self.answer(200, {"object": "list", "next_cursor": None, "data": [
                    {"id": f"ml_{k}", "name": m["id"], "inputModalities": ["MODALITY_TEXT"], "features": ["FEATURE_REASONING"]} for k, m in enumerate(LIST)]})
            else:
                self.answer(404, {"error": {"message": "Not found"}})

    def do_POST(self):
        body = json.loads(self.rfile.read(int(self.headers.get("content-length", 0))))
        msgs = body.get("messages", [])
        last = msgs[-1]["content"] if msgs else ""
        text = last if isinstance(last, str) else " ".join(p.get("text", "") for p in last)
        print("POST", self.path, json.dumps({k: v for k, v in body.items() if k != "messages"}), f"{len(msgs)} messages", flush=True)
        if not self.key_ok():
            return
        name = body.get("model", "")
        if name not in [m[0] for m in MODELS]:
            return self.answer(404, {"error": {"message": f"Unable to access model {name}"}})
        said = (re.findall(r"Command: (.*)", text) or ["(no command)"])[-1].strip()[:80].replace('"', "")
        plan = f'say "Together stand-in heard: {said}"\ndone\n'
        self.send_response(200)
        self.send_header("content-type", "text/event-stream")
        self.send_header("connection", "close")
        self.end_headers()
        self.close_connection = True

        def out(delta, **more):
            c = {"model": name, "choices": [{"index": 0, "delta": delta, "finish_reason": more.pop("finish_reason", None)}], **more}
            self.wfile.write(f"data: {json.dumps(c)}\n\n".encode())
            self.wfile.flush()

        try:
            for i in range(0, len(plan), 4):
                out({"content": plan[i:i + 4]})
                time.sleep(0.01 if name.endswith("-fast") else 0.04)
            out({}, finish_reason="stop", usage={"prompt_tokens": len(text) // 4, "completion_tokens": len(plan) // 4})
            self.wfile.write(b"data: [DONE]\n\n")
            print(f"  -> 200, a plan, by {name}", flush=True)
        except (BrokenPipeError, ConnectionResetError):
            print("  -> Pilot stopped reading", flush=True)


print(f"The Together AI stand-in listens on http://127.0.0.1:{PORT}", flush=True)
ThreadingHTTPServer(("127.0.0.1", PORT), H).serve_forever()
