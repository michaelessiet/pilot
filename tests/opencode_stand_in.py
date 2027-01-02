#!/usr/bin/env python3
"""A stand-in for OpenCode Go, on this computer only, for testing Pilot without a key or a plan.

    python3 -I tests/opencode_stand_in.py            listens on 127.0.0.1:9913

In a test copy's settings.toml:   opencode_url = "http://127.0.0.1:9913/inference/go/openai/v1"
The key that works is oc_sk_test-go; oc_sk_test-none has no Go plan; any other gets 401. What was asked is printed, never
the key. It answers any command with:  say "OpenCode stand-in heard: <command>"  then done.
Written from opencode.ai/docs/console (go, harnesses, api/models) as read on 2 January 2027. The real service may differ: how
it words its refusals of a model isn't documented. It turns away what its documentation asks an app not to do: a request
with no x-opencode-session, or under a library's name rather than the app's own.
Models with a trick:
  oak-limit        429, the plan's limit
  oak-region       403, left out by the workspace's privacy settings
  oak-switch       has a switch for thinking, no levels, and refuses reasoning_effort
  oak-contributor  its maker trains on what it is sent
"""
import json, re, sys, time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

PORT = int(sys.argv[1]) if len(sys.argv) > 1 else 9913


def model(i, name, window=1000000, pictures=True, reasoning=None, price=(0.5, 2), training=False, kind="chat"):
    return {"id": i, "object": "model", "created": 1795006281, "owned_by": "opencode", "name": name, "type": kind,
            "limit": {"context": window, "output": 65536}, "modalities": {"input": ["text"] + (["image/png", "image/jpeg"] if pictures else []), "output": ["text"]},
            "capabilities": {"tools": {"supported": True}, "reasoning": reasoning or {"supported": False}},
            "cost": {"text": {"input": {"price": price[0]}, "output": {"price": price[1]}}},
            "go": {"monthly_usage": {"go": 60}, "training": training, "zdr": not training}}


def levels(*names):
    return {"supported": True, "effort": list(names)}


LIST = [model("kimi-k3", "Kimi K3", 262144, reasoning=levels("max"), price=(0.95, 4)),
        model("glm-5.3", "GLM-5.3", pictures=False, reasoning=levels("none", "low", "medium", "high"), price=(1, 3.2)),
        model("deepseek-v4.1-flash", "DeepSeek V4.1 Flash", reasoning=levels("low", "high", "max"), price=(0.14, 0.28)),
        model("oak-limit", "Oak limit"), model("oak-region", "Oak region"),
        model("oak-switch", "Oak switch", reasoning={"supported": True, "toggle": True}),
        model("oak-contributor", "Oak Contributor", training=True, price=(0, 0)),
        model("oak-contributor-free", "Oak Contributor Free", training=True, price=(0, 0)),
        model("jev-1.16", "Jev 1.16", kind="decision"), model("qwen3-embedding-8b", "Qwen3 Embedding 8B", kind="embedding")]
REFUSES = {"oak-limit": (429, "RateLimitError", "Go usage limit reached."), "oak-region": (403, "ModelError", "This model is not available in your workspace's regions."),
           "oak-contributor-free": (403, "ModelError", "This model is only available in OpenCode.")}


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

    def no(self, status, kind, message):
        self.answer(status, {"type": "error", "error": {"type": kind, "message": message}})

    def key_ok(self):
        key = self.headers.get("authorization")
        if key == "Bearer oc_sk_test-go":
            return True
        if key == "Bearer oc_sk_test-none":
            self.no(403, "EntitlementError", "OpenCode Go subscription required.")
        else:
            self.no(401, "AuthError", "Invalid API key.")
        return False

    def who(self):
        return self.headers.get("user-agent", "")

    def do_GET(self):
        print("GET", self.path, "as", self.who(), flush=True)
        if self.path == "/inference/go/v1/models":
            return self.answer(200, {"object": "list", "data": LIST})
        if self.path == "/inference/go/v1/usage":
            if self.key_ok():
                self.answer(200, {"usage": {"rolling": {"status": "ok", "percent": 30, "resetsAt": "2027-01-02T15:00:00.000Z"}, "weekly": {"status": "ok", "percent": 12, "resetsAt": "2027-01-04T00:00:00.000Z"}, "monthly": {"status": "ok", "percent": 5, "resetsAt": "2027-02-01T00:00:00.000Z"}}})
            return
        self.no(404, "NotFoundError", "Not found")

    def do_POST(self):
        body = json.loads(self.rfile.read(int(self.headers.get("content-length", 0))))
        msgs = body.get("messages", [])
        parts = [m["content"] if isinstance(m["content"], list) else [{"type": "text", "text": m["content"]}] for m in msgs]
        pictures = sum(p["type"] == "image_url" for m in parts for p in m)
        size = sum(len(p.get("text", "")) for m in parts for p in m)
        session = self.headers.get("x-opencode-session", "")
        print("POST", self.path, json.dumps({k: v for k, v in body.items() if k != "messages"}), f"{len(msgs)} messages, {size} characters, {pictures} pictures, as {self.who()}, session {session[:6] or 'none'}", flush=True)
        if not self.key_ok():
            return
        name = body.get("model", "")
        if self.path != "/inference/go/openai/v1/chat/completions" or not body.get("stream") or "tools" in body or "reasoning" in body or "chat_template_kwargs" in body:
            return self.no(400, "InvalidRequestError", "The stand-in takes streamed chat completions, no tools, and thinking as reasoning_effort only")
        if not session or not self.who().startswith("Pilot/"):
            return self.no(400, "InvalidRequestError", "The stand-in wants a session and the app's own name")
        if name in REFUSES:
            return self.no(*REFUSES[name])
        known = {m["id"]: m for m in LIST if m["type"] == "chat"}
        if name not in known:
            return self.no(404, "ModelError", f"Model {name} not found")
        effort = body.get("reasoning_effort")
        if effort and effort not in known[name]["capabilities"]["reasoning"].get("effort", []):
            return self.no(400, "InvalidRequestError", f"reasoning_effort {effort} is not supported by this model")
        said = re.findall(r"Command: (.*)", " ".join(p.get("text", "") for p in parts[-1])) if parts else []
        plan = 'say "OpenCode stand-in heard: %s"\ndone\n' % (said or ["(no command)"])[-1].strip()[:80].replace('"', "")
        self.send_response(200)
        self.send_header("content-type", "text/event-stream")
        self.send_header("connection", "close")
        self.end_headers()
        self.close_connection = True

        def out(delta, **more):
            c = {"object": "chat.completion.chunk", "model": name, "choices": [{"index": 0, "delta": delta, "finish_reason": more.pop("finish_reason", None)}], **more}
            self.wfile.write(f"data: {json.dumps(c)}\n\n".encode())
            self.wfile.flush()

        try:
            if effort and effort != "none":
                for w in ("The user ", "asked ", "something."):
                    out({"reasoning_content": w})
                    time.sleep(0.05)
            for i in range(0, len(plan), 4):
                out({"content": plan[i:i + 4]})
                time.sleep(0.02)
            out({}, finish_reason="stop", usage={"prompt_tokens": size // 4, "completion_tokens": len(plan) // 4})
            self.wfile.write(b"data: [DONE]\n\n")
            print("  -> 200, a plan", flush=True)
        except (BrokenPipeError, ConnectionResetError):
            print("  -> Pilot stopped reading", flush=True)


print(f"The OpenCode Go stand-in listens on http://127.0.0.1:{PORT}", flush=True)
ThreadingHTTPServer(("127.0.0.1", PORT), H).serve_forever()
