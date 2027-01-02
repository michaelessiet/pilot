# Security

Pilot controls a Mac with the rights of the person who runs it, so holes in it matter. Read
[docs/safety.md](docs/safety.md) first: it lists what Pilot asks before doing, and the ways past those rules that
are already known.

## Reporting a problem

Please don't open a public issue for something that could hurt people who use Pilot. On this repository's
**Security** tab, choose **Report a vulnerability**. It opens a private thread with the maintainer.

Say what an attacker controls, what they get, the commit (or version), and the shortest way to see it. The made-up
Mac in `pilot/demo.uni` is often enough to show a hole in the rules without a real Mac or a model.

**Take private things out of logs and screenshots.** `~/.pilot/pilot.log` holds what you said and what was on
your screen.

Pilot is one person's project at version 0.9. There is no promised response time and no bounty. Fixes go to
`main`; older builds aren't patched.

## What counts

Most useful:

- a page, mail, file or connector that makes Pilot send, delete, post or pay without a yes
- a way to make Pilot answer a macOS prompt, run as root or change permissions
- a secret that ends up in a file, the log, a prompt or on the screen
- a way to see the Mac's screen from a phone without the menu bar saying so, or to click or type through it
- a way for a page Pilot wrote (Preview on the phone page) to reach the phone page, its keys or the network
- a way into the phone page for a device that wasn't added, a way to add one without Touch ID on the Mac and the QR
  code, to read, change or repeat what is said through it, or to have a yes count for another
  question than the one it was given to
- a way for someone else's Mac to take a Mac's name at the tunnel's end ([`relay/`](relay)), to show a page there that
  isn't Pilot's, or to have it pass on what the owner of that end doesn't allow
- a way for another program or user on the Mac to drive Pilot that it doesn't have already

Already known, and welcome as ordinary issues or pull requests: another command line that `pilot/guard.uni` misses.

## Things to know

- `api_key` and `brave_key` in `settings.toml` are kept as plain text. Connector tokens and a Claude
  API key are kept in the login keychain.
- The phone page (off by default) can be reached from outside your home, through a tunnel Pilot opens or through
  Tailscale, by the devices you added. What is said through it is sealed end to end, apart from the https connection.
  Whoever controls the tunnel's end can't read it, but could hand a phone another page than Pilot's, and such a page
  could read and answer. Pilot looks at its page from outside and closes the way when it differs, which catches a page
  changed for everyone and not one changed for a single phone. Protect the Cloudflare account it runs on with
  two-factor sign-in. An added phone can answer
  Pilot's questions with a yes and watch this Mac's screen live, with everything on it, so whoever holds it unlocked
  can too. While a phone watches, Pilot's item in the menu bar says so and can stop it; a switch in Settings › Phone
  turns it off for good. [docs/phone.md](docs/phone.md) says how it works and what it can't promise.
- The voice kit and the models are downloaded over HTTPS. The kit's version is pinned, but its files aren't checked
  against a hash.
- The hardened runtime is off, because Pilot loads a library that it downloads. That also means macOS doesn't stop
  other code from being loaded into Pilot, which holds Accessibility. A build notarized by Apple would have it on, with
  exceptions for that library, the microphone and AppleScript (`assets/pilot.entitlements`).
- With `PILOT_TEST_INJECT=1` in its environment, Pilot takes test speech and a pressed hotkey from files in `/tmp`.
  Don't set it outside tests.
- The OpenRouter, Together AI, Fireworks Nexus and OpenCode Go keys typed into Settings are in the login keychain too. Any program you
  run as yourself can ask macOS's `security` tool for them, as Pilot does.
