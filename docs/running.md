# Running Pilot

What the [README](../README.md)'s quick start leaves out: the model servers, each way to run Pilot, the
voice, and what to look at when something goes wrong.

## The model's server

This is for a model on your Mac. With Claude, Codex, Grok, OpenRouter, Together AI, Fireworks Nexus or OpenCode Go picked in Settings › Providers,
Pilot starts none of these servers and sends them nothing, and `--check` doesn't ask for one.

Pilot asks a model on your Mac over OpenAI's chat API. Pick the server and the model in
Settings › Model. Pilot lists the server's models and loads the one you pick.

| Server | Address | Notes |
|---|---|---|
| Built-in | `127.0.0.1:8090` | Pilot's own MLX server ([`assets/pilot_mlx_server.py`](../assets/pilot_mlx_server.py)), started by Pilot. It needs a Python with `mlx-lm` and `mlx-vlm`; see below |
| LM Studio | `127.0.0.1:1234` | The default in a new settings file. Open LM Studio once by hand and start its server (Developer tab) |
| oMLX | `127.0.0.1:8000` | What Pilot is mostly tested with. Pilot reads its key from `~/.omlx/settings.json` |
| Splash | `127.0.0.1:8001` | Pilot starts it (`splash serve`) with the model you pick |
| Any other | your choice | `server_kind = "openai"` and `server = "http://…/v1"` in the settings file |

A Python for the built-in server:

```sh
python3 -m venv ~/.pilot/mlx-venv
~/.pilot/mlx-venv/bin/pip install -U mlx-lm mlx-vlm
```

What that server says while it loads is in `~/.pilot/mlx-server.log`.

Pilot is developed with Qwen4-35B-A3B in 4 bits, on a Mac with 64 GB of memory. That model has taken up to
33 GB there. A smaller model speaks the same plan language, but how well one plans has not been measured;
Settings › Model library says whether a model fits your Mac's memory.

Planning with Claude, Codex or Grok instead is described in
[features.md](features.md#frontier-models-claude-codex-and-grok), and with a model from OpenRouter, Together AI,
Fireworks Nexus or OpenCode Go [after it](features.md#hosted-models-openrouter-together-ai-fireworks-nexus-and-opencode-go).

## Settings and permissions

```sh
scripts/uni run . --check
```

`--check` says what is missing, lists the server's models, and ends with `Ready.` or what to fix. The first
run writes `~/Library/Application Support/Pilot/settings.toml`, with a comment on every setting; Settings in
the app changes the same file.

Run from a terminal, macOS gives the permissions to the terminal, so Accessibility is turned on for
Terminal, iTerm or Ghostty, which then has to be quit and opened again. Pilot.app has permissions of its own: turn
them on from its Settings › Permissions.

## Ways to run it

| Command | What it does |
|---|---|
| `scripts/uni run .` | A tour on a made-up Mac with a scripted model. Needs no permission and no model, and runs on Linux |
| `scripts/uni run . --menu-bar` | Pilot in the menu bar, as Pilot.app runs |
| `scripts/uni run . --once "open the downloads folder"` | One typed command |
| `scripts/uni run . --dry-run --once "open a new tab"` | Reads the screen and asks the model, but only prints what it would do |
| `scripts/uni run . --listen` | Talk at the terminal |
| `scripts/uni run tests/cursor_check.uni` | Counts which of Pilot's clicks land, and whether your pointer comes back, on a page and a folder of its own; with `--hand`, while you use the mouse |
| `scripts/uni run tests/agents_check.uni` | Quits and force-quits Pilot's always-on agents in the middle of a job and looks that nothing was done twice, with a made-up model and a folder of its own; `--idle` counts what one that rests costs, `--freeze` holds the process still for two and a half minutes, as sleep does; `--hang` has the model never answer the first time; `--two` opens two with one home; `--model` is only the made-up model, to try the app itself with. Runs on Linux too |
| `python3 -I tests/plan_server.py` | A made-up online model that does what the message says (`do: type "ls" ;; key return`) and writes down what it was sent: to try what Pilot asks about, and what it keeps on the Mac. `--home DIR` writes the HOME for a test copy |
| `scripts/uni run . --providers` | Whether Claude Code, Codex and Grok are installed and signed in, and whether your keys for OpenRouter, Together AI, Fireworks Nexus and OpenCode Go work, and which of their models have a fast version |
| `scripts/uni run . --bench` | Times each model server with Pilot's prompts (`--bench pilot,omlx` for only those) |
| `scripts/uni run . --look-check 5` | Reads the screen five times, times each read, and counts the tiles and icon buttons it found names for, and the buttons left without one |
| `scripts/uni run . --picture-check 25` | Takes 25 pictures of the screen, five a second, times each, and leaves the last in `picture.png`: what a command that needs one waits, and whether an animation elsewhere keeps its frame rate meanwhile |
| `scripts/uni run . --click-check 4` | Asks your model to click four things in each of eight made-up windows, and counts the hits and the time: the way it was, and the way it is. Nothing on your screen is looked at or clicked. A model paid for by use is asked only with `--paid` |
| `scripts/uni run . --auto-check` | How often Auto would ask you: your model judges the steps of 37 everyday requests and 15 risky ones, as it does in a task. Nothing on your screen is used, nothing is sent, and only made-up files in a temporary folder are touched. A model paid for by use is asked only with `--paid` |
| `scripts/uni run . --page-check` | With `tests/pages/dashboard.html` in front in a browser: asks for eleven clicks on it, and counts those that the page itself says were right |
| `MallocLargeCache=0 scripts/uni run . --leak-check` | Runs a command with pictures of the screen, opens the task panel and changes chats, 20 times (or as many as you say), and fails when Pilot's memory doesn't come back near where it began. The Mac, the model and the chats are made up, so nothing of yours is read or changed. About a minute; runs on Linux too. On a Mac it still fails: it ended 19 and 21 MB up where 15 is allowed, and why isn't known yet |
| `scripts/uni run . --voice-check command.wav` | Plays a recording to the voice and says what it heard |

Start with `--dry-run`. It is the safest way to see what a model makes of your screen.

## The voice

The first time it starts, the voice downloads
[sherpa-onnx](https://github.com/k2-fsa/sherpa-onnx)'s library and its models from that project's GitHub
releases, about 1.8 GB, into `~/.pilot/voice` (`voice_dir` changes where). Nothing needs installing. Pilot.app
and the voice kit are for Apple silicon: the kit has no library for Intel Macs.

A recording makes a repeatable check, without a call:

```sh
say -o /tmp/command.wav --data-format=LEI16@16000 "Open Slack and go to my messages"
scripts/uni run . --voice-check /tmp/command.wav
```

`--voice-check` takes a folder too: recordings, each with its words beside it (`command.wav` and
`command.txt`), and it counts how many were heard right.

Over the first commands of a call Pilot learns your voice, and then leaves other voices alone
(`know_my_voice`). If it learned the wrong one, use Settings › Voice › Forget my voice.

## Building the app

[Build Pilot from source](building.md) goes through it from the start. This is about how the app is signed.

```sh
scripts/uni build --release --app .   # Pilot.app, signed ad hoc
scripts/release                       # Pilot.app and Pilot.dmg, signed with one identity
```

An ad hoc signature is a hash of the build, so macOS takes each new build for a new app, and you grant
Accessibility and Screen Recording again. `scripts/release` signs with an identity that stays the same: your
own (`PILOT_SIGN` or a `.pilot-sign` file), the one Apple Development identity in your keychain, or, when you
have none, a self-signed certificate that it makes in your login keychain. No paid Apple account is needed.
macOS may ask for the keychain's password while it does this; that is yours to type.

Neither build is notarized, so macOS stops its first opening on another Mac. `scripts/release --public` makes the one
that is published, and notarizes it when there is a Developer ID to sign with: see [releasing.md](releasing.md).

## When something goes wrong

`~/.pilot/pilot.log` has each command as heard, the model's whole answer, each step, what failed and why, and
the timing. It keeps about 2 MB. **It holds what you said and what was on your screen**, so read it before
you paste any of it into an issue.

To start clean, quit Pilot and move `~/.pilot` and `~/Library/Application Support/Pilot` out of the way. The
voice models are in `~/.pilot/voice`; keep that folder to avoid downloading them again.
