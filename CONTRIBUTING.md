# Contributing to Pilot

Thank you for looking. Pilot is young (0.9) and mostly one person's work, so expect rough edges. The most useful things
right now are holes in the safety rules, apps Pilot reads badly, and code that is hard to follow. If you are new to uni,
[docs/uni-tour.md](docs/uni-tour.md) ends with a small first change.

## Build and test

You need Rust 1.82 or later, a C compiler (clang is best; on a Mac, `xcode-select --install`) and Python 3 with `numpy`
for the Python voice's tests, which are skipped without it. The uni compiler is built for you, at the commit in `uni.rev`.

```sh
git clone https://github.com/michaelessiet/pilot && cd pilot
scripts/uni run .                 # the tour, on a made-up Mac
scripts/test --all                # every test, the tour and the Python voice
scripts/test pilot/plan.uni       # one file, and every file that imports it
scripts/test --changed            # what you changed since main, and what it could break
```

All of these run on a Mac and on Linux. A test that can't check anything where it runs, for want of the Mac's keychain, zsh or a
tool, calls `testing.skip("why")` and shows as skipped, not passed; it never just returns. Tests never
drive real apps, listen, or use the network beyond your own machine.

**There is no CI**, on purpose. Run the tests for what you changed, and say in the pull request which ones and where.

A change to what people see or what Pilot does on a Mac also needs trying on one: build the app
(`scripts/uni build --release --app .`), try the commands it affects, and add a picture of any window that changed. Say
plainly what you couldn't try.

A copy you try with a made-up service (`tests/nexus_stand_in.py`, `tests/together_stand_in.py`, `tests/opencode_stand_in.py`) needs `PILOT_KEYCHAIN=trial` beside
a `HOME` of its own. The keychain is your real one whatever `HOME` is, and with that word the copy keeps its keys under
other names, so that it neither sends yours to the stand-in nor writes over them. `tests/grok_planner_stand_in.py` stands in for the `grok`
program (`grok_path`), and keeps its made-up sign-in in the folder it is given.

## Changes

- Keep a pull request to one thing. Say what it was like before, and what it is like after.
- A bug fix comes with a test that fails without it. The made-up Mac in `pilot/demo.uni` can play most situations.
- **Anything that changes when Pilot asks first** (`pilot/guard.uni`, `ask_first` in `pilot/agent.uni`) needs tests for both
  sides: what now asks, and what still doesn't. Update [docs/safety.md](docs/safety.md) with it.
- Comments say why, in plain words. Run `scripts/uni fmt` on the files you touch.
- If what a test prints on the tour changes on purpose, update `tests/tour.out`:
  `scripts/uni run . > tests/tour.out`.
- Something Pilot needs from uni itself goes to [uni-lang](https://github.com/michaelessiet/uni-lang) first; see
  [docs/uni-pin.md](docs/uni-pin.md).

**Keep people out of it.** Tests, pictures and issues use made-up names, files and messages. Never paste a raw
`~/.pilot/pilot.log`: it holds what you said and what was on your screen.

## Forks

If you hand out your own build, change `id` in `uni.toml`, so that macOS tells the two apps apart, and `REPO` in
`pilot/update.uni`, or your users will be offered this repository's updates. [THIRD_PARTY.md](THIRD_PARTY.md) lists the notices
a built app has to carry.

## Licence

Pilot is under the [Apache License 2.0](LICENSE). As its section 5 says, what you send in is under the same licence unless you
say otherwise. Send only what you may.

Security problems go through [SECURITY.md](SECURITY.md), not a public issue.
