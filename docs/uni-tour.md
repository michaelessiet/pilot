# A tour of Pilot, for people new to uni

Pilot is written in [uni](https://github.com/michaelessiet/uni-lang), a small language that compiles to C. The agent,
the plan reader, the windows, the MCP client and the tests are all uni, about 50,000 lines of it; C and Objective-C are
used only for the microphone, the speech models and pictures of the screen. If you know TypeScript, Python, Go or Rust you
can read most of it now. This tour goes through real files in the order that teaches the most.

Useful beside it: uni's [first program](https://github.com/michaelessiet/uni-lang/blob/main/website/src/content/docs/start/first-program.md),
the [language, a page a topic](https://github.com/michaelessiet/uni-lang/tree/main/website/src/content/docs/learn),
the [standard library](https://github.com/michaelessiet/uni-lang/blob/main/docs/std/README.md) and the
[specification](https://github.com/michaelessiet/uni-lang/blob/main/SPEC.md).

## Run it first

You need Rust 1.82 or later and a C compiler. No Mac, model or permission is needed for this part:

```sh
scripts/uni run .                             # the tour, on a made-up Mac
scripts/test --only pilot/plan.uni            # one file's tests
scripts/uni explain E0001                     # what a compiler error means
```

The first command builds the pinned compiler once, about a minute. The tour prints everything the agent does: the
outline it reads, the plan a scripted model writes, each step, and the question before it sends a mail.

## 1. An enum, and reading it: `pilot/plan.uni`

The model doesn't answer in JSON. It writes one action a line, so that the first can run while the rest is still being
written. [`pilot/plan.uni`](../pilot/plan.uni) turns those lines into values of one enum:

```uni
pub enum Act {
    Click(target: String)
    Type(target: String, text: String)
    Key(keys: String)
    Open(app: String)
    Run(command: String)
    // …
}
```

`write` turns an action back into its line, and `match` has to cover every case, so a new action that isn't handled
somewhere doesn't compile:

```uni
pub fn write(a: Act): String {
    return match a {
        Click(t) => "click {target(t)}"
        Key(k) => "key {k}"
        // …
    }
}
```

Look for: enums that carry data, `match` as an expression, `{…}` inside strings, and `Reader.feed`, which reads a plan as
it streams in. → [Enums](https://github.com/michaelessiet/uni-lang/blob/main/website/src/content/docs/learn/enums.md)

## 2. Optionals, views and rules: `pilot/guard.uni`

[`pilot/guard.uni`](../pilot/guard.uni) decides what needs your yes. `why` gives a reason, or `None` when the step can go
ahead:

```uni
Run(c) => {
    const does = command_risk(c)?
    return "run “{short(c)}”, which {does}"
}
```

`?` leaves the function with `None` when there is no risk, and `const does` is the reason otherwise. `str` is a view of
text that someone else owns, and `String` is text you own; most functions take the first and return the second.
→ [Optionals](https://github.com/michaelessiet/uni-lang/blob/main/website/src/content/docs/learn/optionals.md),
[Ownership](https://github.com/michaelessiet/uni-lang/blob/main/website/src/content/docs/learn/ownership.md)

## 3. Interfaces, and a Mac that isn't there: `pilot/agent.uni` and `pilot/demo.uni`

The agent never talks to macOS, a model or a person directly. [`pilot/agent.uni`](../pilot/agent.uni) names what it needs
as interfaces:

```uni
pub struct Agent {
    pub desktop: Box<any Desktop>
    pub brain: Box<any Brain>
    pub person: Box<any Person>
    // …
}
```

In the app those are the Accessibility API ([`pilot/mac.uni`](../pilot/mac.uni)), a model server
([`pilot/llm.uni`](../pilot/llm.uni)) and you. In [`pilot/demo.uni`](../pilot/demo.uni) they are a made-up desktop, a script
of plans and a list of answers. That is why the whole agent is tested on any machine, and why a hole in the safety rules
can be shown in a few lines. `@blocking` marks what may wait, so that it can't be called from the window's thread by
mistake. → [Structs](https://github.com/michaelessiet/uni-lang/blob/main/website/src/content/docs/learn/structs.md)

## 4. Tests beside the code

A `test` block sits under what it tests, in the same file. This one is from `guard.uni`:

```uni
test "in Auto, payments, deleting for good, public posts and overwrites still ask" {
    assert always_asks("press \"Buy now\", which may buy", "") == Some("Payments always ask.".copy())
    assert always_asks("run “trash old.txt”, which deletes", "trash old.txt") == None
}
```

→ [Tests](https://github.com/michaelessiet/uni-lang/blob/main/website/src/content/docs/learn/tests.md)

## 5. Threads and channels: `pilot/menubar.uni`

The windows never wait for the model. The agent runs on a worker thread, and they talk through channels: commands go in on
one, what happens comes back on another, and your yes or no goes back on a third. The comment at the top of
[`pilot/menubar.uni`](../pilot/menubar.uni) draws the map, and `spawn(() => serve(…))` near its end starts it.
→ [Async and threads](https://github.com/michaelessiet/uni-lang/blob/main/website/src/content/docs/learn/async.md),
[Shared data](https://github.com/michaelessiet/uni-lang/blob/main/website/src/content/docs/learn/shared.md)

## 6. A window: `std/ui`

The chat window and Settings are uni too, drawn on the GPU by [`std/ui`](https://github.com/michaelessiet/uni-lang/blob/main/docs/std/ui.md),
with no web view and no Xcode project. A view is a function of state. This is a piece of the Permissions page:

```uni
Row(gap: 0) {
    Button("Check Again", on_click: (mut me) => me.check_permissions(), size: Small, height: 28, key: 8920)
}
```

Fields marked `@state` redraw what reads them. `ui.testing` clicks, types and measures without a screen, which is how the
89 tests in the file run on Linux. `menubar.uni` is far too long at 16,000 lines; splitting it is welcome work.

## 7. Talking to C and Objective-C: `pilot/native.uni` and `pilot/overlay.uni`

[`pilot/native.uni`](../pilot/native.uni) declares C functions and calls them:

```uni
extern fn pv_mic_open(): i32
```

The other side is [`native/pilot_voice.c`](../native/pilot_voice.c); [`uni.toml`](../uni.toml) says which C files and
frameworks to build in, for each system. [`pilot/overlay.uni`](../pilot/overlay.uni) does both: what Pilot draws over other
apps is worked out in uni ([`drawing.uni`](../pilot/drawing.uni)) and put on the screen by
[`native/pilot_draw.m`](../native/pilot_draw.m), while its bar needs no C at all: it calls AppKit through [`std/apple`](https://github.com/michaelessiet/uni-lang/blob/main/docs/std/apple.md).
→ [Native code](https://github.com/michaelessiet/uni-lang/blob/main/docs/guide/native-code.md)

## A first change

Pilot doesn't yet ask before `networksetup -removepreferredwirelessnetwork`, which forgets a Wi-Fi network. Teach it:

1. Add this at the end of `pilot/guard.uni`, and run `scripts/test --only pilot/guard.uni`. It fails.

   ```uni
   test "forgetting a Wi-Fi network waits for a yes" {
       assert command_risk("networksetup -removepreferredwirelessnetwork en0 Cafe") != None
       assert command_risk("networksetup -getairportnetwork en0") == None
   }
   ```

2. In `tool_risks`, beside `"dropdb"`, add a case:

   ```uni
   "networksetup" => {
       if all.contains("-remove") {
           risk(mut out, "deletes network settings", good: true)
       }
       return true
   }
   ```

3. Run it again, then `scripts/test pilot/guard.uni`, which also tests every file that imports it.

[docs/safety.md](safety.md#what-gets-past-the-rules) lists more gaps like this one.

## Where things are

| | |
|---|---|
| [`main.uni`](../main.uni) | The options, and the tour |
| **The agent** | |
| [`agent.uni`](../pilot/agent.uni) | The loop: plan, run, check, plan again; what is asked; saved commands |
| [`closing.uni`](../pilot/closing.uni) | One tab asked for is one tab closed |
| [`finish.uni`](../pilot/finish.uni) | Which parts of a request no step shows, when the model writes done |
| [`plan.uni`](../pilot/plan.uni), [`guard.uni`](../pilot/guard.uni), [`shell.uni`](../pilot/shell.uni) | The plan language; what needs a yes; how a command line is split |
| [`screen.uni`](../pilot/screen.uni), [`mac.uni`](../pilot/mac.uni), [`front.uni`](../pilot/front.uni) | The outline the model reads; this Mac; which app to read |
| [`stream.uni`](../pilot/stream.uni), [`look.uni`](../pilot/look.uni), [`overlay.uni`](../pilot/overlay.uni) | Pictures of the screen, and what changed since the last; pictures; what is drawn over it |
| [`drawing.uni`](../pilot/drawing.uni), [`sketch.uni`](../pilot/sketch.uni), [`canvas.uni`](../pilot/canvas.uni) | Where the lines, labels and boxes of a drawing go; a picture's shapes, read from an SVG; the agent's way to draw |
| [`context.uni`](../pilot/context.uni), [`apps.uni`](../pilot/apps.uni) | What the model is told of the Mac; app names, misheard ones too |
| [`subagents.uni`](../pilot/subagents.uni) | Work handed off, and turns at the one screen |
| [`browser.uni`](../pilot/browser.uni) | Research on websites: Pilot's own browser, and what may be pressed in it |
| **Models** | |
| [`llm.uni`](../pilot/llm.uni), [`servers.uni`](../pilot/servers.uni), [`models.uni`](../pilot/models.uni) | The model server, streamed; which servers there are; the model library |
| [`providers.uni`](../pilot/providers.uni), [`frontier.uni`](../pilot/frontier.uni) | Claude Code and Codex as the planner |
| [`grok.uni`](../pilot/grok.uni) | Grok as the planner, through its own program |
| [`hosted.uni`](../pilot/hosted.uni) | OpenRouter, Together AI, Fireworks Nexus and OpenCode Go as the planner, with the user's key |
| [`fast.uni`](../pilot/fast.uni) | Which of their models are also run faster, and what that costs |
| [`steer.uni`](../pilot/steer.uni) | What you send while it works: where it waits, and how the model is told |
| **What it remembers** | |
| [`history.uni`](../pilot/history.uni), [`memory.uni`](../pilot/memory.uni), [`notice.uni`](../pilot/notice.uni) | Chats and channels; facts about you; noticing them |
| [`window.uni`](../pilot/window.uni) | The context window: how much of a chat the model is given, and never more than it takes |
| [`learn.uni`](../pilot/learn.uni), [`appskills.uni`](../pilot/appskills.uni), [`macros.uni`](../pilot/macros.uni) | What went well, and corrections; each app's map; saved commands |
| **Reaching out** | |
| [`mcp.uni`](../pilot/mcp.uni), [`connectors.uni`](../pilot/connectors.uni), [`registry.uni`](../pilot/registry.uni), [`oauth.uni`](../pilot/oauth.uni), [`secrets.uni`](../pilot/secrets.uni) | Connectors: the protocol, what is installed, the library, signing in, the keychain |
| [`web.uni`](../pilot/web.uni), [`skills.uni`](../pilot/skills.uni) | Search and reading pages; skills |
| [`watch.uni`](../pilot/watch.uni), [`auto.uni`](../pilot/auto.uni), [`login.uni`](../pilot/login.uni), [`update.uni`](../pilot/update.uni) | Watches; schedules and hooks; opening at login; the update check |
| [`remote.uni`](../pilot/remote.uni), [`devices.uni`](../pilot/devices.uni), [`seal.uni`](../pilot/seal.uni), [`passkey.uni`](../pilot/passkey.uni), [`relay.uni`](../pilot/relay.uni), [`tunnel.uni`](../pilot/tunnel.uni), [`qr.uni`](../pilot/qr.uni), [`phone.uni`](../pilot/phone.uni), [`inbox.uni`](../pilot/inbox.uni), [`view.uni`](../pilot/view.uni) | [Pilot on a phone](phone.md): its server; who may come in; the encryption; Face ID's proof; the tunnel it opens (its other end is [`relay/`](../relay)); Tailscale; the QR code; what the page is told; the files it sends; the screen as live video |
| **The voice** | |
| [`voice.uni`](../pilot/voice.uni), [`speech.uni`](../pilot/speech.uni), [`engine.uni`](../pilot/engine.uni) | Which voice is used; the Python one; turns and talking over Pilot |
| [`spoken.uni`](../pilot/spoken.uni) | A reply's words, without its Markdown |
| [`native.uni`](../pilot/native.uni), [`kit.uni`](../pilot/kit.uni), [`caramel.uni`](../pilot/caramel.uni) | The C side; the voice's downloads; the Caramel-2 voice |
| **The window** | |
| [`menubar.uni`](../pilot/menubar.uni) | The menu bar item, the hotkey, the chat window, Settings, and the worker threads |
| [`md.uni`](../pilot/md.uni), [`mathtext.uni`](../pilot/mathtext.uni), [`syntax.uni`](../pilot/syntax.uni), [`artifact.uni`](../pilot/artifact.uni) | Markdown; maths; the colours of code; previews |
| [`attach.uni`](../pilot/attach.uni), [`extras.uni`](../pilot/extras.uni), [`slash.uni`](../pilot/slash.uni), [`suggest.uni`](../pilot/suggest.uni), [`work.uni`](../pilot/work.uni) | Attachments; what is gathered for the model; `/` commands; suggestions; the workspace |
| [`setup.uni`](../pilot/setup.uni), [`session.uni`](../pilot/session.uni), [`log.uni`](../pilot/log.uni) | Settings and `--check`; what a restart brings back; the log |
| **For tests** | |
| [`demo.uni`](../pilot/demo.uni), [`talk.uni`](../pilot/talk.uni), [`speedtest.uni`](../pilot/speedtest.uni) | The made-up Mac; the person at the terminal; `--bench` |
