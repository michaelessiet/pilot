#!/usr/bin/env python3
"""A made-up model server for pilot/menubar.uni's tests: it answers each request, in the shape
of OpenAI's API, with the next of the answers it was given: port answer answer ..."""
import http.server
import json
import sys

answers = [a.replace("\\n", "\n") for a in sys.argv[2:]]


class Model(http.server.BaseHTTPRequestHandler):
    def log_message(self, *a):
        pass

    def give(self, kind, body):
        self.send_response(200)
        self.send_header("Content-Type", kind)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        self.give("application/json", json.dumps({"data": [{"id": "made-up"}]}).encode())

    def do_POST(self):
        self.rfile.read(int(self.headers.get("Content-Length", 0)))
        said = answers.pop(0) if answers else "done"
        parts = [{"choices": [{"index": 0, "delta": {"content": said}, "finish_reason": None}]}, {"choices": [{"index": 0, "delta": {}, "finish_reason": "stop"}]}]
        self.give("text/event-stream", "".join(f"data: {json.dumps(p)}\n\n" for p in parts).encode() + b"data: [DONE]\n\n")


http.server.ThreadingHTTPServer(("127.0.0.1", int(sys.argv[1])), Model).serve_forever()
