# Releasing Pilot

For whoever publishes a release. **M** marks a step that needs the Mac that builds it.

1. Merge what goes in. `uni.rev` must name a commit on uni-lang's `main`, so a fix in uni is merged there first.
2. Raise `VERSION` in `pilot/update.uni` and `version` in `uni.toml`, and write `docs/releases/VERSION.md`. The first line
   of those notes shows inside Pilot when it offers the update, so make it one plain sentence of 200 characters at most.
3. **M** `scripts/test --all`.
4. **M** `scripts/release --public`. It checks steps 1 and 2, builds for macOS 26 and later (only 27 has been tried), leaves the voice kit out, puts the
   licences in, and prints the disk image's SHA-256.
5. **M** Try that `Pilot.dmg`, and not another build, the way a stranger would: download it in a browser on another Mac or in
   a new user account, open it as the README says, and give it a typed command, a spoken one, an AppleScript one ("list
   my browser's tabs") and a delete in Auto, which must ask.
6. Tag and publish. This is public, and every Pilot that is installed hears of it within a day:

   ```sh
   gh release create v0.9.1 Pilot.dmg --title "Pilot 0.9.1" --notes-file docs/releases/0.9.1.md --draft
   gh release edit v0.9.1 --draft=false      # after a look at the draft on GitHub
   ```

   Keep the file's name ending in `.dmg`, which is how Pilot finds it. Don't mark it a pre-release: GitHub leaves those out of
   the latest release, and Pilot then never sees it.
7. Open the release page signed out, download the disk image and compare its SHA-256.
8. **M** Check for updates in an older Pilot (Settings › General): it offers the new version.

## With an Apple Developer ID

Notarizing takes away the README's Open Anyway steps. It needs a paid membership of the Apple Developer Program and:

- a **Developer ID Application** certificate in the login keychain. An Apple Development one can't be notarized
- notarytool's credentials in the keychain, stored once, with an app-specific password that you type yourself:
  `xcrun notarytool store-credentials pilot-notary --apple-id … --team-id …`

Then `PILOT_NOTARY=pilot-notary scripts/release --public` signs with the certificate and the hardened runtime, has Apple
notarize the disk image and staples the ticket to it. Neither the certificate nor the password goes in the repository. The
certificate's name, which is its owner's, can be read from the app by anyone.

The hardened runtime needs its exceptions tried on a Mac (step 5): the voice, which loads a library that Apple hasn't signed;
the microphone; and a command that uses AppleScript. Then take the Open Anyway steps and the "isn't notarized" lines out of
the README, docs/running.md and the release's notes.

Someone who moves from a build with one certificate to a build with another gives Pilot its permissions again, once.
