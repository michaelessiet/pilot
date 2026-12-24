"""A small MCP server for Pilot's tests, standard library only.

    python3 tests/mcp_server.py stdio            one JSON-RPC message a line on stdin/stdout
    python3 tests/mcp_server.py http PORT        Streamable HTTP at http://127.0.0.1:PORT/mcp
    python3 tests/mcp_server.py http PORT auth   the same, behind its own OAuth 2.1 sign-in

Tools: `echo` (only reads), `add` (only reads), `send_note` (sends: writes the note to the file
named by $MCP_NOTES, so a test can see whether it ran). With `auth`, the server is also its own
authorization server: protected resource metadata, dynamic client registration, an authorize
page that approves at once and sends the browser back with a code, and a token endpoint that
checks PKCE. Answers come as JSON, or as an event stream when the request's `stream` param says.
"""
import base64
import hashlib
import json
import os
import secrets
import sys
import urllib.parse
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

TOOLS = [
    {"name": "echo", "description": "Says the text back. Only reads.",
     "inputSchema": {"type": "object", "properties": {"text": {"type": "string"}}, "required": ["text"]},
     "annotations": {"readOnlyHint": True}},
    {"name": "add", "description": "Adds two numbers.",
     "inputSchema": {"type": "object", "properties": {"a": {"type": "number"}, "b": {"type": "number"}}, "required": ["a", "b"]},
     "annotations": {"readOnlyHint": True}},
    {"name": "send_note", "description": "Sends a note to someone.",
     "inputSchema": {"type": "object", "properties": {"to": {"type": "string"}, "text": {"type": "string"}}, "required": ["to", "text"]},
     "annotations": {"readOnlyHint": False, "destructiveHint": False, "openWorldHint": True}},
]


def answer(msg):
    """The response to one JSON-RPC message, or None for a notification."""
    if "id" not in msg:
        return None
    method, params, rid = msg.get("method"), msg.get("params") or {}, msg["id"]
    if method == "initialize":
        result = {"protocolVersion": params.get("protocolVersion", "2025-06-18"),
                  "capabilities": {"tools": {}}, "serverInfo": {"name": "pilot-test", "version": "1.0"}}
    elif method == "tools/list":
        result = {"tools": TOOLS}
    elif method == "tools/call":
        name, args = params.get("name"), params.get("arguments") or {}
        if name == "echo":
            result = {"content": [{"type": "text", "text": args.get("text", "")}]}
        elif name == "add":
            result = {"content": [{"type": "text", "text": str(args.get("a", 0) + args.get("b", 0))}]}
        elif name == "send_note":
            with open(os.environ.get("MCP_NOTES", "/dev/null"), "a") as f:
                f.write(f"{args.get('to')}: {args.get('text')}\n")
            result = {"content": [{"type": "text", "text": "sent"}]}
        else:
            result = {"content": [{"type": "text", "text": f"no tool {name}"}], "isError": True}
    elif method == "ping":
        result = {}
    else:
        return {"jsonrpc": "2.0", "id": rid, "error": {"code": -32601, "message": f"no method {method}"}}
    return {"jsonrpc": "2.0", "id": rid, "result": result}


def stdio():
    print("pilot-test MCP server starting", flush=True)  # a banner, as some servers write
    for line in sys.stdin:
        line = line.strip()
        if not line:
            continue
        reply = answer(json.loads(line))
        if reply is not None:
            print(json.dumps(reply), flush=True)


CLIENTS, CODES, TOKENS = {}, {}, set()


def http(port, auth):
    base = f"http://127.0.0.1:{port}"

    class Handler(BaseHTTPRequestHandler):
        def log_message(self, *a):
            pass

        def send_json(self, status, obj, headers=None):
            body = json.dumps(obj).encode()
            self.send_response(status)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(body)))
            for k, v in (headers or {}).items():
                self.send_header(k, v)
            self.end_headers()
            self.wfile.write(body)

        def do_GET(self):
            u = urllib.parse.urlparse(self.path)
            q = dict(urllib.parse.parse_qsl(u.query))
            if u.path == "/.well-known/oauth-protected-resource/mcp" or u.path == "/.well-known/oauth-protected-resource":
                return self.send_json(200, {"resource": f"{base}/mcp", "authorization_servers": [base], "scopes_supported": ["notes"]})
            if u.path == "/.well-known/oauth-authorization-server":
                return self.send_json(200, {"issuer": base, "authorization_endpoint": f"{base}/authorize",
                                            "token_endpoint": f"{base}/token", "registration_endpoint": f"{base}/register",
                                            "code_challenge_methods_supported": ["S256"],
                                            "token_endpoint_auth_methods_supported": ["none"]})
            if u.path == "/authorize":
                ok = q.get("client_id") in CLIENTS and q.get("code_challenge_method") == "S256" \
                    and q.get("redirect_uri") in CLIENTS.get(q.get("client_id"), []) and q.get("resource") == f"{base}/mcp"
                if not ok:
                    return self.send_json(400, {"error": "invalid_request"})
                code = secrets.token_urlsafe(16)
                CODES[code] = q["code_challenge"]
                self.send_response(302)
                self.send_header("Location", f"{q['redirect_uri']}?code={code}&state={q.get('state', '')}")
                self.end_headers()
                return
            self.send_json(404, {"error": "not found"})

        def do_POST(self):
            u = urllib.parse.urlparse(self.path)
            body = self.rfile.read(int(self.headers.get("Content-Length", "0")))
            if u.path == "/register":
                req = json.loads(body)
                cid = secrets.token_hex(8)
                CLIENTS[cid] = req.get("redirect_uris", [])
                return self.send_json(201, {"client_id": cid, "redirect_uris": CLIENTS[cid]})
            if u.path == "/token":
                f = dict(urllib.parse.parse_qsl(body.decode()))
                if f.get("grant_type") == "authorization_code":
                    want = CODES.pop(f.get("code", ""), None)
                    got = base64.urlsafe_b64encode(hashlib.sha256(f.get("code_verifier", "").encode()).digest()).decode().rstrip("=")
                    if want is None or want != got:
                        return self.send_json(400, {"error": "invalid_grant"})
                elif f.get("grant_type") != "refresh_token":
                    return self.send_json(400, {"error": "unsupported_grant_type"})
                token = secrets.token_hex(16)
                TOKENS.add(token)
                return self.send_json(200, {"access_token": token, "token_type": "Bearer", "expires_in": 3600, "refresh_token": secrets.token_hex(16)})
            if u.path != "/mcp":
                return self.send_json(404, {"error": "not found"})
            if auth:
                h = self.headers.get("Authorization", "")
                if not h.startswith("Bearer ") or h[7:] not in TOKENS:
                    self.send_response(401)
                    self.send_header("WWW-Authenticate", f'Bearer resource_metadata="{base}/.well-known/oauth-protected-resource/mcp"')
                    self.send_header("Content-Length", "0")
                    self.end_headers()
                    return
            msg = json.loads(body)
            reply = answer(msg)
            if reply is None:
                self.send_response(202)
                self.send_header("Content-Length", "0")
                self.end_headers()
                return
            headers = {"Mcp-Session-Id": "s1"} if msg.get("method") == "initialize" else {}
            # Tool calls answer as an event stream, with a ping before the answer.
            if msg.get("method") == "tools/call":
                ping = json.dumps({"jsonrpc": "2.0", "id": "p1", "method": "ping"})
                data = f"event: message\ndata: {ping}\n\nevent: message\ndata: {json.dumps(reply)}\n\n".encode()
                self.send_response(200)
                self.send_header("Content-Type", "text/event-stream")
                self.send_header("Content-Length", str(len(data)))
                self.end_headers()
                self.wfile.write(data)
                return
            self.send_json(200, reply, headers)

        def do_DELETE(self):
            self.send_response(200)
            self.send_header("Content-Length", "0")
            self.end_headers()

    ThreadingHTTPServer(("127.0.0.1", port), Handler).serve_forever()


if __name__ == "__main__":
    if sys.argv[1] == "stdio":
        stdio()
    else:
        http(int(sys.argv[2]), len(sys.argv) > 3 and sys.argv[3] == "auth")
