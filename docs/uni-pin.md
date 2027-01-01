# The uni compiler Pilot is built with

Pilot started as an example in [uni-lang](https://github.com/michaelessiet/uni-lang)
(`examples/31_pilot`) and moved here in December 2026.

uni has no separate standard library package: `std` (accessibility, input, screen, http, ui and
the rest) is built into the `uni` compiler. So Pilot pins the **compiler**, at one commit of
uni-lang, rather than a dependency:

- [`uni.rev`](../uni.rev) holds that commit, one line. It must be a commit that anyone can fetch from
  the public uni-lang repository, or forks can't build.
- [`scripts/uni`](../scripts/uni) builds `uni` at that commit once, with `cargo install`, and runs it.
  The build is kept in `.uni/<commit>`, which git ignores. It needs Rust 1.82 or later and a C
  compiler, as uni does.
- A `uni` of your own can be used too: `UNI=path/to/uni scripts/release` and `scripts/demo` take one,
  and `UNI_REPO` gives `scripts/uni` another clone address.

## Where it is now

`uni.rev` is `6be577a5` (January 1, 2027): uni-lang's `main` at `2ec824ff`, with its pull requests 200 to 206,
0.2.0-rc.1, and its pull request 216, which goes to `main` before Pilot's change that needs it does. Pilot needs
216 for code in colours: without it a chat with two hundred lines of it scrolled four times slower.
Pilot needs 206: the menu of a glass window's button opens above it where there is no room below, and
`focused:` gives a field the keys back where it has `autofocus` too. The floating chat's menus and both
message boxes need it. With 205 a program with a window builds and opens on macOS 15 again.

It holds 195 to 199 too. Pilot's tests need 195: a test that can't check anything where it runs says so
with `testing.skip`. With 196 and 197, the system's error texts and the paths of temporary folders are the
same on a Mac as on Linux, and with 199 so are the last digits of `math`.

Before that, Pilot needed 192, which joins 150 and 153 to 191. Pilot needs 150: a job waiting
for a pipe no longer keeps queued jobs from running, without which no research starts after the first
one that opened the browser. The rest came with it: locks given back, long texts and Markdown laid out
faster, one layout a frame. Before that came 148, the views that are swiped, 151, a chat made narrower
that doesn't jump as it is scrolled up, and 152, a reply's words fading in while the list glides
(`.arriving()`, `glides:`).

## Moving the pin

1. A change Pilot needs in uni goes to uni-lang first, as a pull request of its own. Pilot's code
   never goes into uni-lang.
2. When it is on uni-lang's `main`, put its commit in `uni.rev`.
3. If uni's vendored libraries or their licences changed (`compiler/third_party`), bring
   `licences/in-the-app.txt` up to date.
4. Run `scripts/test --all`, and build and try the app on a Mac.

Once uni publishes a release with everything Pilot uses, `uni.rev` can give way to a version number and
uni's own installer.
