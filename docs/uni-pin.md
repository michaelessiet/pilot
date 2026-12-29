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

`uni.rev` is `c1047b6d` (December 26, 2026), uni-lang's `main` with its pull requests 143, 146, 147
and 148. Pilot needs 148: the views that are swiped, with a trackpad or a finger, which its gestures
are made of. Before, Pilot's gestures were pinned to that pull request's own commit, which no fork
could rely on once it was merged or rebased.

For now it is moved on to `2d235cfb` (December 29, 2026), which is that commit and uni-lang's pull
requests 151 and 152: a chat made narrower no longer jumps as it is scrolled up, and a reply's words
fade in while the list glides (`.arriving()`, `glides:`). Both are unmerged; once they are on uni-lang's
`main`, the pin goes to a commit there.

## Moving the pin

1. A change Pilot needs in uni goes to uni-lang first, as a pull request of its own. Pilot's code
   never goes into uni-lang.
2. When it is on uni-lang's `main`, put its commit in `uni.rev`.
3. If uni's vendored libraries or their licences changed (`compiler/third_party`), bring
   `licences/in-the-app.txt` up to date.
4. Run `scripts/test --all`, and build and try the app on a Mac.

Once uni publishes a release with everything Pilot uses, `uni.rev` can give way to a version number and
uni's own installer.
