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

`uni.rev` is `2355bdca` (December 28, 2026): uni-lang's `main` of December 26, and on it the one
commit of its [pull request 150](https://github.com/michaelessiet/uni-lang/pull/150), which isn't
merged yet. Research needs it: the browser it uses is another process, whose output one of Pilot's
threads reads all along, and uni didn't count such a thread among those that wait, so that later
work never started (test: *a research from start to end…*). `scripts/release --public` refuses a
commit that isn't on uni-lang's `main`, so when 150 is merged, `uni.rev` moves to `main`; until then
the branch of 150 has to stay.

`main` there has pull requests 143, 146, 147 and 148. Pilot needs 148: the views that are swiped, with a trackpad or a finger, which its gestures
are made of. Before, Pilot's gestures were pinned to that pull request's own commit, which no fork
could rely on once it was merged or rebased.

## Moving the pin

1. A change Pilot needs in uni goes to uni-lang first, as a pull request of its own. Pilot's code
   never goes into uni-lang.
2. When it is on uni-lang's `main`, put its commit in `uni.rev`.
3. If uni's vendored libraries or their licences changed (`compiler/third_party`), bring
   `licences/in-the-app.txt` up to date.
4. Run `scripts/test --all`, and build and try the app on a Mac.

Once uni publishes a release with everything Pilot uses, `uni.rev` can give way to a version number and
uni's own installer.
