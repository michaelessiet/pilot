#!/usr/bin/python3
"""Pilot's own browser for a machine that isn't a Mac: WebKitGTK in place of the Mac's WebKit, with
the same lines in and out as native/pilot_browser.m, and none of its card or window. It is for
trying pilot/browser.uni and assets/browser/page.js on real pages, never part of the app:

    PILOT_BROWSER="python3 tests/browser_gtk.py" xvfb-run scripts/uni test pilot/browser.uni

It needs GTK 4 and WebKitGTK 6 with their Python bindings (python3-gi, gir1.2-webkit-6.0). `hand`,
`answer` and `stop` lines, which the Mac's window makes, can be sent to it to act them out.
"""
import base64
import json
import sys
import threading

import gi

gi.require_version("Gtk", "4.0")
gi.require_version("WebKit", "6.0")
from gi.repository import GLib, Gtk, WebKit  # noqa: E402

WORLD = "pilot"
WIDTH, HEIGHT = 1180, 780
script = ""
pages = {}


def tell(**line):
    sys.stdout.write(json.dumps(line) + "\n")
    sys.stdout.flush()


class Page:
    def __init__(self, number):
        self.number, self.note, self.window = number, "", Gtk.Window(default_width=WIDTH, default_height=HEIGHT)
        content = WebKit.UserContentManager()
        content.add_script(WebKit.UserScript.new_for_world(script, WebKit.UserContentInjectedFrames.TOP_FRAME, WebKit.UserScriptInjectionTime.START, WORLD, None, None))
        self.view = WebKit.WebView(user_content_manager=content)
        self.view.connect("decide-policy", self.decide)
        self.view.connect("create", self.create)
        self.view.connect("script-dialog", lambda v, d: True)
        self.window.set_child(self.view)
        self.window.present()

    def create(self, view, action):
        view.load_request(action.get_request())
        return None

    def decide(self, view, decision, kind):
        if kind == WebKit.PolicyDecisionType.NAVIGATION_ACTION:
            request = decision.get_navigation_action().get_request()
            if (request.get_http_method() or "GET").upper() == "POST" and not self.may_send:
                self.note = "The page wanted to send a form, which was stopped."
                decision.ignore()
                return True
        if kind == WebKit.PolicyDecisionType.RESPONSE and not decision.is_mime_type_supported():
            self.note = "That address is a file, not a page: it wasn't downloaded."
            decision.ignore()
            return True
        return False

    may_send = False

    def run(self, n, code, arguments=None):
        done = []

        def finish(view, result):
            if done:
                return
            done.append(1)
            try:
                tell(n=n, ok=True, text=view.call_async_javascript_function_finish(result).to_string(), loading=view.is_loading(), note=self.take_note())
            except GLib.Error as e:
                tell(n=n, ok=False, why=e.message)

        def late():
            if not done:
                done.append(1)
                tell(n=n, ok=False, why="the page didn't answer")
            return False

        GLib.timeout_add(5000, late)
        given = GLib.Variant("a{sv}", arguments or {})
        self.view.call_async_javascript_function(code, -1, given, WORLD, None, None, finish)

    def take_note(self):
        note, self.note = self.note, ""
        return note


LOOK = "return globalThis.pilotPage ? pilotPage.look() : JSON.stringify({ url: location.href, title: document.title, busy: true, nodes: [] })"


def handle(line):
    m = json.loads(line)
    n, do, page = m.get("n", 0), m.get("do"), pages.get(m.get("page", 0))
    if do == "start":
        global script
        script = m["script"]
        tell(n=n, ok=True, text="")
    elif do == "open":
        if page is None:
            page = pages[m["page"]] = Page(m["page"])
        page.may_send = False
        page.view.load_uri(m["url"])
        tell(n=n, ok=True, text="")
    elif do in ("card", "forget"):
        tell(n=n, ok=True, text="")
    elif do in ("hand", "answer", "stop"):
        m.pop("do"), m.pop("n", 0)
        tell(event=do, **m)
    elif page is None:
        tell(n=n, ok=False, why="there is no page open")
    elif do == "look":
        page.run(n, LOOK)
    elif do == "act":
        page.may_send = bool(m.get("sends"))
        page.run(n, "return pilotPage.act(i, op, text)", {"i": GLib.Variant("d", m.get("i", 0)), "op": GLib.Variant("s", m["op"]), "text": GLib.Variant("s", m.get("text", ""))})
    elif do == "at":
        page.run(n, "return pilotPage.at(x, y)", {"x": GLib.Variant("d", m["x"]), "y": GLib.Variant("d", m["y"])})
    elif do in ("back", "forward", "reload"):
        {"back": page.view.go_back, "forward": page.view.go_forward, "reload": page.view.reload}[do]()
        tell(n=n, ok=True, text="")
    elif do == "shot":
        def shown(view, result):
            try:
                png = view.get_snapshot_finish(result).save_to_png_bytes().get_data()
                tell(n=n, ok=True, text="data:image/png;base64," + base64.b64encode(png).decode(), w=view.get_width(), h=view.get_height())
            except GLib.Error as e:
                tell(n=n, ok=False, why=e.message)

        page.view.get_snapshot(WebKit.SnapshotRegion.VISIBLE, WebKit.SnapshotOptions.NONE, None, shown)
    elif do == "close":
        page.window.destroy()
        pages.pop(m["page"])
        tell(n=n, ok=True, text="")
    else:
        tell(n=n, ok=False, why=f"nothing does “{do}”")
    return False


def read(loop):
    for line in sys.stdin:
        if line.strip():
            GLib.idle_add(handle, line)
    GLib.idle_add(loop.quit)


Gtk.init()
main = GLib.MainLoop()
threading.Thread(target=read, args=(main,), daemon=True).start()
main.run()
