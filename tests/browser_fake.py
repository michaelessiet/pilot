#!/usr/bin/env python3
"""A made-up browser for pilot/browser.uni's tests: three small sites, and the lines
native/pilot_browser.m takes and gives. No page is loaded and nothing is reached.

The first line it is sent after `start` may be `{"do": "act_out", ...}`: an event as your own hand
would make it (`hand`, `touched`, `answer`, `stop`), for the tests to send."""
import json
import sys

E = lambda i, r, n, **m: {"i": i, "r": r, "n": n, "v": m.pop("v", ""), "d": m.pop("d", 1), "x": 10, "y": 30 * i, "w": 300, "h": 24, **m}

SITES = {
    "https://shop.example/": ("Shop", [
        E(1, "heading", "Shop"),
        E(2, "field", "Search products", f={"type": "text", "search": True, "form": "get", "sends": "Go"}),
        E(3, "link", "Kettles", u="https://shop.example/kettles", f={}),
        E(4, "button", "Add to cart", f={}),
        E(5, "button", "Subscribe", f={"form": "post", "submits": True, "sends": "Subscribe"}),
        E(6, "popup", "Sort", v="Newest", o=["Newest", "Cheapest first"], f={}),
    ]),
    "https://shop.example/kettles": ("Kettles", [
        E(11, "heading", "Kettles"),
        E(12, "row", "Copper kettle | $42"),
        E(13, "row", "Steel kettle | $29"),
        E(14, "link", "Kettles", u="https://shop.example/kettles", f={}),
    ]),
    "https://bank.example/": ("Your account", [
        E(21, "text", "Balance for Ana Ruiz: 4,120.55"),
        E(22, "link", "Log out", u="https://bank.example/out", f={}),
    ]),
    # Its page draws its choices again after each press, so that every number is a new one.
    "https://list.example/": ("Bikes", [
        E(41, "checkbox", "Under $2,000", v="off", f={}),
        E(42, "checkbox", "Belt drive", v="off", f={}),
        E(43, "checkbox", "Subscribe", v="off", f={"form": "post"}),
    ]),
    "https://shop.example/kettle": ("Steel kettle", [
        E(61, "button", "In den Warenkorb", f={"form": "get", "submits": True}),
        E(62, "button", "Accept all", f={}),
        E(63, "button", "Alle akzeptieren", f={}),
        E(64, "button", "Reject all", f={}),
        E(65, "button", "Subscribe", f={}),
        E(66, "button", "Buy filter", f={}),
    ]),
    # Asks whether a person is there, in place of its page.
    "https://check.example/": ("", [E(51, "text", "Select any 3 tiles"), E(52, "button", "Continue", f={})]),
    "https://other.example/": ("Other", [E(31, "field", "Search", f={"type": "search", "search": True, "form": "get"})]),
}
at, typed, closed = {}, {}, []
drawn, chosen = 0, []


def tell(**m):
    print(json.dumps(m), flush=True)


def page(n):
    url = at[n]
    title, nodes = SITES.get(url, ("Not found", [E(99, "text", "Nothing is here")]))
    if url == "https://list.example/":
        nodes = [dict(x, i=x["i"] + 100 * drawn, v="on" if x["n"] in chosen else "off") for x in nodes if drawn == 0 or x["n"] != "Subscribe"]
    nodes = [dict(x, v=typed.get((n, x["i"]), x["v"])) for x in nodes]
    return json.dumps({"url": url, "title": title, "busy": False, "turned": url == "https://check.example/", "signed": any(x["n"] == "Log out" for x in nodes), "nodes": nodes, "width": 1180, "height": 780, "top": 0, "tall": 900})


for line in sys.stdin:
    m = json.loads(line)
    n, do, p = m.get("n", 0), m["do"], m.get("page", 0)
    if do == "open":
        at[p] = m["url"]
        tell(n=n, ok=True, text="")
    elif do == "act_out":
        tell(event=m["event"], page=p, on=m.get("on", False), host=m.get("host", ""), ask=m.get("ask", 0))
        tell(n=n, ok=True, text="")
    elif do in ("start", "forget"):
        tell(n=n, ok=True, text="")
    elif do == "card":
        pass
    elif do == "close":
        at.pop(p, None)
    elif p not in at:
        tell(n=n, ok=False, why="there is no page open")
    elif do == "look":
        tell(n=n, ok=True, text=page(p), loading=False, note="")
    elif do == "act" and at[p] == "https://list.example/":
        found = next((x for x in SITES[at[p]][1] if x["i"] + 100 * drawn == m.get("i")), None)
        if found:
            chosen.append(found["n"])
            drawn += 1
        tell(n=n, ok=True, text="" if found else "it is no longer on the page")
    elif do == "act":
        found = next((x for x in SITES.get(at[p], ("", []))[1] if x["i"] == m.get("i")), None)
        if m["op"] == "press" and found and found.get("u"):
            at[p] = found["u"]
        elif m["op"] == "type" and found:
            typed[(p, m["i"])] = m["text"]
        elif m["op"] == "key" and m["text"] == "return":
            at[p] = "https://shop.example/kettles"
        tell(n=n, ok=True, text="")
    elif do == "shot":
        tell(n=n, ok=True, text="data:image/jpeg;base64,/9j/", w=1180, h=780)
    elif do == "quit":
        break
    else:
        tell(n=n, ok=True, text="")
