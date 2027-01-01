#!/usr/bin/env python3
"""A stand-in for Fireworks Nexus, on this computer only, for testing Pilot without a key or a plan.

    python3 -I tests/nexus_stand_in.py            listens on 127.0.0.1:9912

In a test copy's settings.toml:   nexus_url = "http://127.0.0.1:9912/inference/v1"
The key that works is fw_test-key-nexus; any other gets 401. What was asked is printed, never the key.
It answers any command with:  say "Nexus stand-in heard: <command>"  then done.
Written from docs.fireworks.ai as read on 31 December 2026. The real service may differ: the fields of its list and the
words of its refusals aren't documented. Fast versions (docs as read on 1 January 2027) are in the list as `serverlessModes`, as Fireworks'
reference for a model has them, and are asked by their short ids; that Nexus's list fills them in isn't documented.
`auto` is answered by glm-5p3 and deepseek-v4p1-flash in turn. Models with a trick:
  oak-limit        429, the plan's limit
  oak-plan         403, not on this plan
  oak-billing      402
  oak-no-pictures  its list doesn't say so, and it refuses a picture
  oak-thinks       refuses reasoning_effort "none"
  oak-gone         its fast version is refused, 404
"""
import json, re, sys, time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

PORT = int(sys.argv[1]) if len(sys.argv) > 1 else 9912
OWN = "accounts/fireworks/models/"
LIST = [{"name": OWN + "glm-5p3", "displayName": "GLM-5.3", "contextLength": 1048576, "supportsImageInput": False},
        {"name": OWN + "kimi-k3", "displayName": "Kimi K3", "contextLength": 1048576, "supportsImageInput": True},
        {"name": OWN + "deepseek-v4p1-flash", "displayName": "DeepSeek V4.1 Flash", "contextLength": 1048576, "supportsImageInput": True}]
LIST += [{"name": OWN + f"oak-{n}", "displayName": f"Oak {n.replace('-', ' ')}"} for n in ("limit", "plan", "billing", "no-pictures", "thinks")]
LIST += [{"name": OWN + "deepseek-v4p1-flash-1214", "displayName": "DeepSeek V4.1 Flash 1214", "contextLength": 1048576, "supportsImageInput": True},
         {"name": OWN + "kimi-k3p1-pro", "displayName": "Kimi K3.1 Pro", "contextLength": 1048576, "supportsImageInput": True},
         {"name": OWN + "oak-gone", "displayName": "Oak gone"}]


def mode(model, name, use="", times=1.0):
    """A way to run a model, with its prices: as the API has money, whole dollars as text and the rest in billionths."""
    prices = [int(p * times * 1_000_000_000) for p in (0.15, 0.003, 0.6)]
    return {"name": f"{OWN}{model}/serverlessModes/{name}", "usageIdentifier": use, "serviceTier": "priority" if name == "priority" else "",
            "skuInfos": [{"sku": f"{name}-{i}", "amount": {"currencyCode": "USD", "units": str(p // 1_000_000_000), "nanos": p % 1_000_000_000}, "unit": "1M tokens"} for i, p in enumerate(prices)]}


FAST = {f"{n}-ultrafast": n for n in ("deepseek-v4p1-flash-1214", "kimi-k3p1-pro", "oak-gone")}
for fast, n in FAST.items():
    next(m for m in LIST if m["name"] == OWN + n)["serverlessModes"] = [
        mode(n, "default"), mode(n, "priority", times=1.5), mode(n, "fast", f"accounts/fireworks/routers/{fast}", 2.5)]
REFUSES = {"oak-gone-ultrafast": (404, "Model id not found"), "oak-limit": (429, "Session usage limit reached"), "oak-plan": (403, "This model is not on your plan"), "oak-billing": (402, "Payment required")}
turns = 0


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

    def no(self, status, message):
        self.answer(status, {"error": {"message": message, "code": status}})

    def key_ok(self):
        if self.headers.get("authorization") == "Bearer fw_test-key-nexus":
            return True
        self.no(401, "The API key you provided is invalid.")
        return False

    def do_GET(self):
        print("GET", self.path, flush=True)
        if self.key_ok():
            if self.path == "/v1/serverless/models?use_cases=coding":
                self.answer(200, {"models": LIST})
            else:
                self.no(404, "Not found")

    def do_POST(self):
        global turns
        body = json.loads(self.rfile.read(int(self.headers.get("content-length", 0))))
        msgs = body.get("messages", [])
        parts = [m["content"] if isinstance(m["content"], list) else [{"type": "text", "text": m["content"]}] for m in msgs]
        pictures = sum(p["type"] == "image_url" for m in parts for p in m)
        size = sum(len(p.get("text", "")) for m in parts for p in m)
        print("POST", self.path, json.dumps({k: v for k, v in body.items() if k != "messages"}), f"{len(msgs)} messages, {size} characters, {pictures} pictures, session {'yes' if self.headers.get('x-session-affinity') else 'no'}", flush=True)
        if not self.key_ok():
            return
        name = body.get("model", "")
        if self.path != "/inference/v1/chat/completions" or not body.get("stream") or "tools" in body or "reasoning" in body or "chat_template_kwargs" in body:
            return self.no(400, "The stand-in takes streamed chat completions, no tools, and thinking as reasoning_effort only")
        if name in REFUSES:
            return self.no(*REFUSES[name])
        if name != "auto" and name not in FAST and OWN + name not in [m["name"] for m in LIST]:
            return self.no(404, "Model id not found")
        if name == "oak-no-pictures" and pictures:
            return self.no(400, "This model does not support image input")
        if name == "oak-thinks" and body.get("reasoning_effort") == "none":
            return self.no(400, "reasoning_effort none is not supported by this model")
        turns += 1
        by = OWN + (("glm-5p3", "deepseek-v4p1-flash")[turns % 2] if name == "auto" else name)
        said = re.findall(r"Command: (.*)", " ".join(p.get("text", "") for p in parts[-1])) if parts else []
        plan = 'say "Nexus stand-in heard: %s"\ndone\n' % (said or ["(no command)"])[-1].strip()[:80].replace('"', "")
        self.send_response(200)
        self.send_header("content-type", "text/event-stream")
        self.send_header("connection", "close")
        self.end_headers()
        self.close_connection = True

        def out(delta, **more):
            c = {"object": "chat.completion.chunk", "model": by, "choices": [{"index": 0, "delta": delta, "finish_reason": more.pop("finish_reason", None)}], **more}
            self.wfile.write(f"data: {json.dumps(c)}\n\n".encode())
            self.wfile.flush()

        try:
            if body.get("reasoning_effort", "none") != "none":
                for w in ("The user ", "asked ", "something."):
                    out({"reasoning_content": w})
                    time.sleep(0.05)
            for i in range(0, len(plan), 4):
                out({"content": plan[i:i + 4]})
                time.sleep(0.02)
            out({}, finish_reason="stop", usage={"prompt_tokens": size // 4, "completion_tokens": len(plan) // 4})
            self.wfile.write(b"data: [DONE]\n\n")
            print(f"  -> 200, a plan, by {by}", flush=True)
        except (BrokenPipeError, ConnectionResetError):
            print("  -> Pilot stopped reading", flush=True)


print(f"The Nexus stand-in listens on http://127.0.0.1:{PORT}", flush=True)
ThreadingHTTPServer(("127.0.0.1", PORT), H).serve_forever()
