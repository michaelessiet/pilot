# Build Pilot from source

From nothing to a running Pilot.app, on a Mac with Apple silicon. An app that you build on your own Mac opens without the Open
Anyway step that [the download](../README.md#get-it) needs, and you need no Apple developer account.

**Pilot is written in uni**, a young programming language that compiles to C
([uni-lang](https://github.com/michaelessiet/uni-lang)). You don't install uni or need to know it: a script in this repository
fetches the exact version of its compiler that Pilot needs, builds it, and keeps it in the project's folder.

## 1. Install two things

Open Terminal. Each line says whether you have it already.

| You need | To see if you have it | To install it |
|---|---|---|
| **Apple's command line tools**, for `git` and the C compiler. All of Xcode works too | `xcode-select -p` prints a folder | `xcode-select --install`, then click Install |
| **Rust 1.82 or later**, which builds the uni compiler | `cargo --version` prints 1.82 or higher | the command on [rustup.rs](https://rustup.rs), then open a new Terminal window |

If you have Rust from rustup and it is too old, `rustup update` brings it up to date.

## 2. Get the code

```sh
git clone https://github.com/michaelessiet/pilot
cd pilot
```

Use `git clone` rather than GitHub's Download ZIP, so that you can update later. This is the newest code. For exactly what a
release has, once it is out, name it: `git checkout v0.9.1`.

## 3. Look before you build the app

```sh
scripts/uni run .
```

The first run downloads and builds the uni compiler, which takes a minute or two (34 seconds on an M5 Max). With some
versions of Rust it prints warnings about uni's own code; they are harmless. Then a tour plays: the real agent on a made-up Mac. It needs no model and no permission, and touches nothing.
If you see it, everything you installed works.

## 4. Build Pilot.app

```sh
scripts/uni build --release --app .
```

It takes a minute or more (44 seconds on an M5 Max) and makes `Pilot.app` in this folder. Open the folder with `open .`, drag Pilot to
Applications, and open it there. It lives in the menu bar, at the top right of the screen.

## 5. Turn on its permissions, and pick a model

1. In Pilot, open Settings › Permissions, click **Open System Settings** next to Accessibility, and allow Pilot there. On macOS 27.3
   and later that takes a few more clicks, and one choice:
   [the README has each of them](../README.md#let-pilot-control-your-mac). Pilot can't work without it and doesn't ask for it by itself.
2. In Settings › Model, pick the model that does the thinking. [The README](../README.md#run-it-on-your-mac) says which ones work.
3. Start in **Ask**, and read [what Pilot may do and what it can get wrong](safety.md).

macOS asks for the microphone the first time you talk to Pilot. The voice, about 1.8 GB, downloads then too.

## Update it

```sh
cd pilot
git pull
scripts/uni build --release --app .
```

After `git checkout v0.9.1`, use `git checkout main` before `git pull`. Quit Pilot, drag the new `Pilot.app` to Applications and
choose Replace. Your chats and settings stay, because they aren't in the app. When Pilot needs a newer uni compiler, the script
builds that one by itself.

**You then turn the permissions on again**, because macOS takes each build for a new app. If Pilot is on in the list and still
says it isn't allowed, remove it with **−** and add it again. To have them stay, build with this instead, from the start:

```sh
scripts/release
```

It makes the same app, signed with a certificate that stays the same: your Apple Development one if you have one, and otherwise
one it makes and keeps in your keychain. macOS may ask for your keychain's password, which is your login password unless you
changed it. It also makes `Pilot.dmg`, which you can ignore. [More on signing](running.md#building-the-app).

Pilot also offers new releases by itself. That is the ready-made download, so say no to it if you build your own. *Check for
updates* in Settings › General turns it off.

## When a step fails

| What you see | What to do |
|---|---|
| A window asks to install the command line developer tools, or `xcrun: error: invalid active developer path` | Click Install, or run `xcode-select --install`. It can come back after a big macOS update |
| `cargo is needed to build uni` | Install Rust (step 1). If you just did, open a new Terminal window |
| `linker 'cc' not found`, or `the C++ compiler 'c++' cannot compile` | The command line tools are missing: `xcode-select --install` |
| `it requires rustc 1.82 or newer` | `rustup update` |
| `failed to compile 'uni'` with `network failure` or `Could not connect` below it | The compiler comes from GitHub. Check your connection, and run the same command again |
| `the program will compile its GPU shaders each time it starts` | A warning, not an error, and normal without Xcode: Apple's Metal tools aren't there. Pilot works without them, so you needn't run the command it suggests, which needs Xcode |
| `'--app' packages for macOS … not yet for linux` | On Linux only the tour and the tests run. The app needs a Mac |
| `Pilot isn't allowed to use Accessibility yet`, in Pilot | The permission is off for this build: step 5. macOS 27.3 and later call it System & App Protection Override |
| Pilot says it is allowed, but nothing happens in some apps | On macOS 27.3 and later, it was allowed with **Choose Apps**. Remove it from the list with **−** and add it again with **Override System Protections**, or add the app |

To build the compiler again from nothing, delete the `.uni` folder here. To remove everything this page made, delete the `pilot`
folder, Pilot in Applications, and `~/.uni`, where uni keeps its build cache. Cargo also keeps a copy of uni's source, about 60 MB,
in `~/.cargo/git`, a folder that other Rust projects may use too. Pilot's own data is in `~/.pilot` and
`~/Library/Application Support/Pilot`.

Still stuck? [Open an issue](https://github.com/michaelessiet/pilot/issues) with the command and what it printed. Don't paste
`~/.pilot/pilot.log`: it holds what you said and what was on your screen.

To change the code, [CONTRIBUTING.md](../CONTRIBUTING.md) has the tests, and [a tour of the code](uni-tour.md) is written for
people new to uni.
