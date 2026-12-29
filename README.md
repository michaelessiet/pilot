# Pilot: a voice agent for your Mac, with a model on your Mac

Say or type what you want done, and Pilot does it in the app in front: it reads the window, has a language model on your
Mac write a short plan, and clicks, types and runs commands. It asks you first before it sends, deletes, posts or pays.

Pilot runs without internet access once its model and voice are on your Mac. It goes online only for what needs it: a web
search, a connector such as Slack's, a daily look for a new version, or Claude, Codex, OpenRouter or Together AI if you pick
one of them for the model. [Privacy](#privacy) lists every case.

It is written in [**uni**](https://github.com/michaelessiet/uni-lang), a small language that compiles to C: the agent,
the windows and the tests. [A tour of the code](docs/uni-tour.md) is a good way to meet it.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/chat-dark.png">
  <img alt="Pilot's chat window: a channel about invoices, and the task panel with the steps Pilot took to draft a reminder in Mail" src="docs/images/chat-light.png">
</picture>

*The chat window with made-up data, drawn by Pilot's own tests.*

<!-- Demo video: put its link or player here once it is published. -->

> **Pilot is version 0.9 and it controls your Mac.** Its rules about asking first are a seat belt, not a sandbox, and
> there are known ways past them. Read [what it may do and what it can get wrong](docs/safety.md) before you let it
> control your Mac.
>
> **Did you build Pilot on December 24 or 25, 2026?** Get the release, or pull and build again. In Auto, and in a plan
> you had said yes to, that code could delete something for good without asking first. That is fixed.

## Get it

> **The download isn't out yet.** Until it is, [build Pilot from source](docs/building.md): it takes a few minutes, and the steps
> start from nothing. What follows is for the download, version 0.9.1, once it is on the releases page.

**Download it** (Apple silicon, macOS 26 or later; tried on macOS 27): `Pilot.dmg` from the
[latest release](https://github.com/michaelessiet/pilot/releases/latest). Open it and drag Pilot to Applications.

Apple hasn't checked this app: it isn't notarized, so macOS stops it the first time. If you trust it, and only if you got
it from the page above:

1. Open Pilot once. macOS stops it ("Pilot" Not Opened). Choose **Done**, not the highlighted **Move to Trash**.
2. Within the hour, go to System Settings › Privacy & Security, scroll down to Security, and click **Open Anyway**
   beside the line that says Pilot was blocked.
3. Enter your login password. From then on Pilot opens as any app does.

[Apple says what this skips](https://support.apple.com/102445). To see what Pilot does before you decide, play the
tour below, which can't touch anything.

**Or build it from source.** An app that you build on your own Mac opens without those steps. Pilot is written in uni, a young
language that you don't have to know or install: a script here builds its compiler for you.
[Build Pilot from source](docs/building.md) goes from nothing to a running app, one step at a time.

## Try it without giving it anything

On a Mac or on Linux, with [Rust](https://rustup.rs) 1.82 or later and a C compiler:

```sh
git clone https://github.com/michaelessiet/pilot && cd pilot
scripts/uni run .
```

The first run builds the uni compiler that Pilot is pinned to, about a minute. Then the tour plays: the real agent, on a
made-up Mac with a scripted model. It needs no model and no permission, and touches nothing.

```
> send my reply to Ana
  · looking: reading Mail — Re: Lunch on Friday
  · do: confirm "Send the reply to ana@example.com?"
  pilot asks: Send the reply to ana@example.com?  -> no
  pilot says: Okay, I won't.
```

## Run it on your Mac

**You need**, with the download or your own build

- a Mac with Apple silicon. It has been tried on one Mac, with 64 GB of memory and macOS 27
- one of these to do the thinking:
  - **a model on your Mac**, in [LM Studio](https://lmstudio.ai), [oMLX](https://github.com/jundot/omlx), Pilot's own
    server (Python with `mlx-lm` and `mlx-vlm`), or anything that speaks OpenAI's chat API. The one Pilot is developed
    with, Qwen4-35B-A3B in 4 bits, has taken up to 33 GB of memory. Smaller models run too, but how well they do hasn't
    been measured
  - **Claude Code or Codex**, installed and signed in. What you say and what is on your screen then goes to Anthropic or
    OpenAI
  - **an API key for [OpenRouter](https://openrouter.ai) or [Together AI](https://www.together.ai)**, which charge you for what
    you use. What you say and what is on your screen then goes to them, and from OpenRouter to a company that runs the model

  The one you pick does everything Pilot asks of a model. With one of the last two, no model on your Mac is loaded, asked or
  needed
- about 1.8 GB of disk for the voice, downloaded the first time you use it

Then [let Pilot control your Mac](#let-pilot-control-your-mac), pick the model in Settings › Model, and start in **Ask**.

### Let Pilot control your Mac

Pilot can't work without this, and doesn't ask for it by itself. In Pilot, open Settings › Permissions and click **Open System
Settings** in the first row. What comes then depends on your macOS, because Apple has renamed this permission twice.

**On macOS 27.3 or later** it is *Privacy & Security › System & App Protection Override*:

1. Click **+**, pick Pilot under Recently Requested, or else in Applications.
2. macOS offers two ways:
   - **Override System Protections** (Apple's support page calls it Bypass System Protections). Pilot can work in every app, which
     is what it is made for. macOS warns you in red and has you click **OK** on each of five lines. They are true of any app you
     allow this way: it can read, change and delete what is on your Mac, and act as you on websites.
   - **Choose Apps**, which macOS suggests. Pilot can then work only in the apps you pick, and what it does in any other fails.
     With *Ask First*, macOS asks you about each app, and a yes lasts until the next day.
3. Click **Allow System & App Protection Override**, enter your password, and click **Modify Settings**.

While Pilot controls another app, macOS shows that in the menu bar. To take the permission back, select Pilot in the same list and
click **−**. [Apple's page about it](https://support.apple.com/en-us/149699).

**On macOS 27.0 to 27.2** it is *Device Control and Data Access*, and **on macOS 26** *Accessibility*: turn Pilot on in the list
(**+** adds it if it isn't there).

If you allowed Pilot before you updated to 27.3, it stays allowed. These steps for 27.3 follow Apple's pages and what others report;
they haven't been tried with Pilot from nothing yet.

### Build it yourself

[Build Pilot from source](docs/building.md) has every step, how to update, and what the errors mean. In short, with
[Rust](https://rustup.rs) 1.82 or later and Apple's command line tools (`xcode-select --install`), and no Apple developer account:

```sh
git clone https://github.com/michaelessiet/pilot && cd pilot    # unless you have it from the tour
scripts/uni build --release --app .                           # makes Pilot.app
open Pilot.app
```

macOS takes each new build for a new app, so you turn its permissions on again;
[`scripts/release`](docs/running.md#building-the-app) builds one that keeps them.

**Or look before it leaps**, from the terminal:

```sh
scripts/uni run . --check                              # what is missing, and your server's models
scripts/uni run . --dry-run --once "open a new tab"    # reads the screen and plans, but does nothing
```

[docs/running.md](docs/running.md) has the servers, every way to run Pilot, signing so that permissions survive a rebuild,
and what to do when something fails.

### What to allow on your Mac, and why

| Permission | Why | Without it |
|---|---|---|
| **Accessibility**; from macOS 27.3, **System & App Protection Override** | To read the front window's elements, and to click and type. [You turn it on](#let-pilot-control-your-mac) | Pilot can't work |
| **Microphone** | To hear you, only during a call or one spoken command. macOS asks the first time | Type instead |
| **Screen & System Audio Recording** | To show the model a picture where the outline says little (a canvas, a game), and for the pictures in the task panel. Pilot never asks for it; you turn it on | Everything else works |

You change these in System Settings › Privacy & Security. Pilot never answers a macOS prompt itself.

## How it works

1. It reads the front window through the Accessibility API, as an outline of numbered elements (`e12 button "Send"`).
2. The model writes a plan, one action a line: `key cmd+l`, `type e4 "uni lang"`, `key return`, `expect "Search"`, `done`.
3. Each line runs as soon as it has streamed in. The model is asked again only when the screen doesn't turn out as the plan
   said, and then it gets only what changed.
4. Anything that sends, deletes, posts or pays waits for your yes, whether or not the model remembered to ask.
5. It can also use the command line, [connectors](docs/features.md#connectors-the-plugin-library-and-skills) (MCP servers
   such as Slack's and Gmail's) and the web, where those are quicker than the screen.
6. By voice it is a call: it shows your words as you say them, starts before you finish, answers aloud, and stops
   speaking when you talk over it. Hearing and speaking run on your Mac.

Write or talk to it while it works, and it takes that into account without starting over:
[docs/features.md](docs/features.md#writing-to-pilot-while-it-works).

It also keeps chats and channels, remembers what you tell it, learns how your apps work, hands work to subagents,
[researches on websites in the background](docs/features.md#research-in-the-background), runs things on a schedule, and
[draws on your screen](docs/features.md#drawing-on-the-screen): a circle round the button you asked about, a diagram, a
cat, or a task shown one step at a time. [docs/features.md](docs/features.md) goes through all of it.

## The menu bar and the hotkey

Pilot is a robot icon in the menu bar. Press ⌥Space in any app (the `hotkey` setting changes it), or the Talk button, and
a call starts, which turns the microphone on. Say "that's all", "bye" or "hang up", or press ⌥Space again, to end it,
which turns the microphone off. Esc twice stops whatever Pilot is doing.

- **At once**: what you typed or said shows straight away, and the steps replace the grey lines as they run.
- **A question** opens under its step; Return is yes, Escape no, or say it when the command was spoken.
- **The dot** by Pilot's name breathes only while listening, and stops when the window is
  behind another.

Settings › General › Look picks one of three: the chat window, the text chat overlay (the
default overlay), or the voice only overlay (`overlay = "text"` or `"voice"` in settings.toml).
With the text chat overlay ⌥Space doesn't start a call: it opens the floating chat over the
app you're in, ready to type, with the microphone off; what Pilot does and asks shows in it,
never in the bar. Its Talk button starts and ends a call, and ⌥Space again (or Esc) puts it
away, ending a call that is on. The voice only overlay and the window look keep ⌥Space for
calls, as above.

If another app already holds ⌥Space, Pilot says so on the terminal and the menu
item still works; set another `hotkey`.

## Asking first: Ask, Auto and Plan first

| Mode | What happens before a send, a delete, a public post or a payment |
|---|---|
| **Ask** (default) | Pilot waits for your yes, every time |
| **Auto** | A second, short question to the model lets the step run if your command plainly asked for it. Payments, permanent deletes, public posts and overwriting a file still wait for you |
| **Plan first** | Pilot writes every step down and does nothing until you say yes; the plan then runs by Auto's rules |

`sudo` and anything that changes macOS's permissions are refused in every mode.

The rules go by names: of buttons, keys, tools and programs. They miss things. A script run by its name isn't
looked into, a Send button drawn as an icon with no name isn't recognized, and a web page on your screen can try to steer the
model. [docs/safety.md](docs/safety.md) says exactly what is covered, by which test, and what gets past.

## Privacy

With a model on your Mac, what you say and what is on your screen stay on your Mac, apart from what you ask Pilot to send,
search or run. There is no account, no analytics, and no server of Pilot's.

The model you pick does all of Pilot's work, not only the plans. After a command it is asked, in short requests, what to
suggest next and what in the conversation is worth remembering; now and then for a rule in something you corrected, a summary
of a long chat, or what is new in a connector Pilot watches. A channel with a model of its own uses that one for its commands and
those requests; subagents and watches use Pilot's.

**What leaves your Mac, and when**

| What | Where to | When |
|---|---|---|
| What you say, the window's outline, and its picture when the model gets one; the names of the apps open and of the files touched lately, and the titles of the windows you can see. A window out of sight (minimized, behind another, on another Space) is told by its app alone, unless you name it or ask about your windows | Anthropic or OpenAI | Only if you pick Claude or Codex, for Pilot or for a channel |
| Parts of the chat, what Pilot remembers about you, and what a watched connector answered, for the short requests above | The same | The same: after a command, and when a watch finds something new. Settings › Memory and Automation turn off remembering, learning and watches |
| All of that | OpenRouter, which passes it to a company that runs the model, or Together AI | Only if you pick one of their models, for Pilot or for a channel |
| Your API key, to check it and list the models | OpenRouter or Together AI | Only once you keep a key for them: when you save it, open Settings › Providers, or start Pilot with no list kept |
| Search words, and the addresses of pages it reads | DuckDuckGo (or Brave, or your own SearXNG), and those sites | When a command needs the web, or a research does. **On by default**; `web = false` turns both off, `research = false` only the browsing |
| What a connector's tool is called with | That service | When a command uses a connector, and on its own for connected mail, calendars and chats, which Pilot checks for news (`watch = false` turns that off) |
| What you look for in the connector library | The MCP Registry and GitHub's | When you open it |
| A request for the latest release | GitHub | Once a day; off in Settings › General |
| Messages between Pilot and a phone you added, sealed end to end | Your phone, through [a tunnel or Tailscale](docs/phone.md), which can't read them | Only with Settings › Phone on (off by default) |
| Downloads: the voice, and models you choose | GitHub, Hugging Face | The first time, or when you ask |
| Whatever a command line sends | Wherever it says | When Pilot runs one for you |

**What is kept on your Mac**, unencrypted, in `~/.pilot` and `~/Library/Application Support/Pilot`: your chats, what Pilot
remembers about you, small pictures of the screen for the newest 40 commands, a voiceprint, what it learned of your apps,
and a log of the last 2 MB with what you said and what was on the screen. `history = false` stops the chats and pictures.
The cookies of the sites you use in Pilot's own browser are kept by macOS's WebKit, and their names in
`~/.pilot/browser.json`; Settings › Web forgets them.
Connector tokens and the keys you type into Settings › Providers are in the login keychain; an API key you type into
`settings.toml` is plain text there.

## Tests

```sh
scripts/test --all                # every test, the tour and the Python voice (needs numpy)
scripts/test pilot/plan.uni       # a file, and every file that imports it
scripts/test --changed            # what changed since main
```

They run on a Mac and on Linux, in under a minute once uni is built, with a made-up Mac, scripted models and windows drawn
off screen. They can't show how well a real model does on real apps. There is no CI: each change says what was run and where.

## Known limits

- Apple silicon only for the voice. Developed and tried on one Mac.
- Only as good as its model. Small models misread screens and long output.
- Games and canvases work from the picture alone, which is slower and less sure. The
  model gets pictures of the main display only.
- The voice is set for English.
- `Pilot.app` isn't notarized, so macOS stops its first opening on another Mac until its owner allows it. An update comes
  as a new disk image that you install yourself.
- Not tried with real accounts: watching mail and calendars, and sending through a replayed command.
- uni is experimental too, so Pilot is pinned to [one commit of it](docs/uni-pin.md).

[What testing found](docs/what-testing-found.md) has the measurements and the mistakes.

## Taking part

[CONTRIBUTING.md](CONTRIBUTING.md) says how to build, test and send a change; forks have a short section there.
[SECURITY.md](SECURITY.md) says how to report a hole. New to uni? [Start with the tour](docs/uni-tour.md).

## Licence

Copyright 2026 The Pilot authors. Licensed under the [Apache License, Version 2.0](LICENSE).
[THIRD_PARTY.md](THIRD_PARTY.md) lists what Pilot is built with and what it downloads.
