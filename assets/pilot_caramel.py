"""Pilot's Caramel-2 voice: a process that keeps Caramel-2 loaded and makes Pilot's sentences
into sound as they come, a piece at a time, for Pilot to play (pilot/caramel.uni).

    python pilot_caramel.py WEIGHTS_DIR

WEIGHTS_DIR holds Caramel-2's files and its caramel.py (as Settings, Models downloads them).
Pilot writes a JSON object a line on standard input:

    {"say": "Opened Safari.", "id": 7, "round": 2, "voice": "caramel-2-female"}
    {"hush": 3}       sentences of rounds before 3 are dropped, the one being made stops
    {"quit": true}

and reads one a line on standard output:

    {"ready": true, "load_ms": 2100, "rate": 48000}
    {"id": 7, "round": 2, "pcm": "<base64 16-bit little-endian mono>", "end": false}
    {"id": 7, "round": 2, "pcm": "", "end": true, "first_ms": 230, "ms": 900}
    {"error": "..."}
"""

import base64
import json
import queue
import sys
import threading
import time
from pathlib import Path

import numpy as np


def send(obj):
    sys.stdout.write(json.dumps(obj) + "\n")
    sys.stdout.flush()


def main():
    if len(sys.argv) < 2:
        send({"error": "usage: pilot_caramel.py WEIGHTS_DIR"})
        return 2
    weights = Path(sys.argv[1])
    sys.path.insert(0, str(weights))
    try:
        from caramel import CaramelEngine, SAMPLE_RATE, VOICES
        began = time.perf_counter()
        engine = CaramelEngine(weights)
        # A first sentence warms it, so the first reply isn't slower than the rest.
        for _ in engine.stream("Ready.", VOICES[0]):
            pass
    except Exception as e:  # noqa: BLE001 - told to Pilot, which falls back to Kokoro
        send({"error": f"Caramel-2 didn't load: {e}"})
        return 1
    send({"ready": True, "load_ms": round((time.perf_counter() - began) * 1000), "rate": SAMPLE_RATE})

    todo = queue.Queue()
    state = {"round": 0}

    def read_input():
        for line in sys.stdin:
            try:
                msg = json.loads(line)
            except ValueError:
                continue
            if "hush" in msg:
                state["round"] = max(state["round"], int(msg["hush"]))
            elif msg.get("quit"):
                todo.put(None)
                return
            elif "say" in msg:
                todo.put(msg)
        todo.put(None)

    threading.Thread(target=read_input, daemon=True).start()
    while True:
        msg = todo.get()
        if msg is None:
            return 0
        rid, rnd = msg.get("id", -1), int(msg.get("round", 0))
        flags = {"first": bool(msg.get("first", True)), "last": bool(msg.get("last", True))}
        text = str(msg.get("say", "")).strip()
        voice = msg.get("voice") if msg.get("voice") in VOICES else VOICES[0]
        began = time.perf_counter()
        first_ms = -1
        if text and rnd >= state["round"]:
            try:
                for chunk in engine.stream(text, voice):
                    if rnd < state["round"]:
                        break
                    if first_ms < 0:
                        first_ms = round((time.perf_counter() - began) * 1000)
                    pcm = (np.clip(chunk, -1.0, 1.0) * 32767.0).astype("<i2").tobytes()
                    send({"id": rid, "round": rnd, "pcm": base64.b64encode(pcm).decode(), "end": False, **flags})
            except Exception as e:  # noqa: BLE001 - one sentence is skipped, not fatal
                send({"error": f"Caramel-2 couldn't say a sentence: {e}"})
        # Every sentence ends, said or not, so Pilot's say ends too.
        send({"id": rid, "round": rnd, "pcm": "", "end": True, "first_ms": first_ms,
              "ms": round((time.perf_counter() - began) * 1000), **flags})


if __name__ == "__main__":
    sys.exit(main())
