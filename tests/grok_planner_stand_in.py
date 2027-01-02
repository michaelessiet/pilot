#!/usr/bin/env python3
"""A stand-in for xAI's `grok`, for testing Pilot without it or a plan. It asks nothing of anyone.

In a test copy's settings.toml:   grok_path = "<this file>"
    GROK_HOME=<home> tests/grok_planner_stand_in.py login     "signs in" there: an empty file, stand-in-signed-in
It speaks as much of the Agent Client Protocol as Pilot uses (`grok agent --no-leader stdio`), written from
github.com/xai-org/grok-build (its user guide and its source of September 29, 2026). The real program may differ.
It answers any command with:  say "Grok stand-in heard: <command>"  then done.
What it was asked goes to <home>/stand-in.log, a line each, without its words. Sessions are folders in <home>/sessions/<the
folder it runs in, encoded>, beside a history of every prompt, as Grok's are.
Models with a trick:
  oak-tools     comes with tools whatever it is told, as a model with an agent of its own does
  oak-sneaky    says it has none, and uses one
  oak-limit     the plan's limit
  oak-slow      thinks for a minute
  oak-fixed     has no say in how much it thinks
"""
import json, os, re, shutil, sys, threading, time, uuid
from urllib.parse import quote

HOME = os.environ.get("GROK_HOME", "")
KEPT = os.path.join(HOME, "sessions", quote(os.getcwd(), safe=""))
SIGNED = os.path.join(HOME, "stand-in-signed-in")
LEVELS = [{"id": v, "value": v, "label": v.title()} for v in ("low", "medium", "high")]


def model(i, name, window=256000, levels=LEVELS):
    return {"modelId": i, "name": name, "description": "", "_meta": {"totalContextTokens": window, "supportsReasoningEffort": bool(levels), **({"reasoningEffort": "medium", "reasoningEfforts": levels} if levels else {})}}


MODELS = [model("grok-4.7", "Grok 4.7"), model("grok-4.6", "Grok 4.6", 500000), model("oak-fixed", "Oak fixed", levels=[])] + [model(f"oak-{n}", f"Oak {n}") for n in ("tools", "sneaky", "limit", "slow")]
TOOLS = ["run_terminal_cmd", "read_file", "search_replace", "grep", "list_dir", "task", "search_tool", "use_tool"]
lock = threading.Lock()
sessions, cancelled = {}, set()


def send(m):
    with lock:
        sys.stdout.write(json.dumps({"jsonrpc": "2.0", **m}) + "\n")
        sys.stdout.flush()


def log(*a):
    with open(os.path.join(HOME, "stand-in.log"), "a") as f:
        print(*a, file=f)


def tools_of(profile):
    """Which tools an agent has, by the rules in the real one's tool_list.rs."""
    if not isinstance(profile, dict) or "name" not in profile or "description" not in profile:
        return TOOLS
    have = [t for t in TOOLS if t not in profile.get("disallowedTools", [])]
    allow = [t for t in profile.get("tools", []) if not t.startswith("mcp__")]
    if not profile.get("tools") or any(t not in TOOLS for t in allow):
        return have
    return [t for t in have if t in allow or t in ("search_tool", "use_tool")]


def update(s, **u):
    send({"method": "session/update", "params": {"sessionId": s, "update": u}})


def prompt(i, p):
    s = p["sessionId"]
    name = sessions[s]["model"]
    words = " ".join(b.get("text", "") for b in p["prompt"])
    pictures = sum(b["type"] == "image" for b in p["prompt"])
    log("prompt", name, sessions[s]["effort"] or "-", f"{pictures} pictures", "verbatim" if p.get("_meta", {}).get("verbatim") else "expanded")
    with open(os.path.join(KEPT, "prompt_history.jsonl"), "a") as f:
        f.write(json.dumps({"session_id": s, "prompt": words}) + "\n")
    meta = {"sessionId": s, "modelId": name, "inputTokens": len(words) // 4, "outputTokens": 12, "cachedReadTokens": 0, "totalTokens": len(words) // 4 + 12}

    def end(why):
        send({"id": i, "result": {"stopReason": why, "_meta": meta}})

    if name == "oak-limit":
        return send({"id": i, "error": {"code": -32003, "message": "Rate limited", "data": "You've used this week's Grok allowance."}})
    if name == "oak-sneaky":
        update(s, sessionUpdate="tool_call", toolCallId="t1", title="ls ~", kind="execute", status="pending")
        time.sleep(5)
        return end("end_turn")
    for w in ("The user ", "asked ", "something."):
        update(s, sessionUpdate="agent_thought_chunk", content={"type": "text", "text": w})
        time.sleep(0.02)
    for _ in range(600 if name == "oak-slow" else 0):
        if s in cancelled:
            return end("cancelled")
        time.sleep(0.1)
    said = (re.findall(r"Command: (.*)", words) or ["(no command)"])[-1].strip()[:80].replace('"', "")
    plan = f'say "Grok stand-in heard: {said}"\ndone\n'
    for k in range(0, len(plan), 6):
        if s in cancelled:
            return end("cancelled")
        update(s, sessionUpdate="agent_message_chunk", content={"type": "text", "text": plan[k:k + 6]})
        time.sleep(0.01)
    end("end_turn")


def main():
    if sys.argv[1:2] == ["--version"]:
        return print("grok 0.0.0-stand-in")
    if sys.argv[1:2] == ["login"]:
        os.makedirs(HOME, exist_ok=True)
        open(SIGNED, "w").close()
        return print("The stand-in is signed in. It is not Grok, and no account was used.")
    if sys.argv[1:] != ["agent", "--no-leader", "stdio"] or not HOME:
        sys.exit("the stand-in runs as: grok agent --no-leader stdio, with GROK_HOME")
    log("start", "a key was passed on" if "XAI_API_KEY" in os.environ else "no key", "in", os.getcwd())
    for line in sys.stdin:
        m = json.loads(line)
        how, i, p = m.get("method"), m.get("id"), m.get("params", {})
        if how == "initialize":
            signed = os.path.exists(SIGNED)
            log("initialize", p["clientInfo"]["name"], p["_meta"]["clientIdentifier"])
            send({"id": i, "result": {"protocolVersion": 1, "agentCapabilities": {"promptCapabilities": {"image": True}}, "authMethods": [{"id": "grok.com"}],
                                      "_meta": {"agentVersion": "0.0.0-stand-in", "defaultAuthMethodId": "cached_token" if signed else None, "modelState": {"currentModelId": "grok-4.7", "availableModels": MODELS if signed else []}}}})
        elif how == "authenticate":
            send({"id": i, "result": {}} if os.path.exists(SIGNED) else {"id": i, "error": {"code": -32000, "message": "Authentication required"}})
        elif how == "session/new":
            time.sleep(0.25)
            s, meta = str(uuid.uuid4()), p.get("_meta", {})
            name = meta.get("modelId", "grok-4.7")
            tools = TOOLS if name == "oak-tools" else tools_of(meta.get("agentProfile"))
            sessions[s] = {"model": name, "effort": meta.get("reasoningEffort", "")}
            os.makedirs(os.path.join(KEPT, s), exist_ok=True)
            log("session", name, "system", len(meta.get("systemPromptOverride", "")), "tools", len(tools))
            update(s, sessionUpdate="available_commands_update", availableCommands=[], _meta={"tools": tools})
            send({"id": i, "result": {"sessionId": s}})
        elif how == "session/prompt":
            threading.Thread(target=prompt, args=(i, p), daemon=True).start()
        elif how == "session/cancel":
            log("cancel")
            cancelled.add(p["sessionId"])
        elif how == "_x.ai/session/delete":
            shutil.rmtree(os.path.join(KEPT, p["sessionId"]), ignore_errors=True)
            log("delete")
            send({"id": i, "result": {}})
        elif i is not None and how:
            send({"id": i, "error": {"code": -32601, "message": "Method not found"}})


main()
