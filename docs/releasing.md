# Releasing Pilot

For whoever publishes a release. **M** marks a step that needs the Mac that builds it.

1. Merge what goes in. `uni.rev` must name a commit on uni-lang's `main`, so a fix in uni is merged there first.
2. Raise `VERSION` in `pilot/update.uni` and `version` in `uni.toml`, and write `docs/releases/VERSION.md`. The first line
   of those notes shows inside Pilot when it offers the update, so make it one plain sentence of 200 characters at most.
3. **M** `scripts/test --all`.
4. **M** `scripts/release --public`. It checks steps 1 and 2, builds for macOS 26 and later (only 27 has been tried), leaves the
   voice kit out, puts the licences in, and prints the disk image's SHA-256. `scripts/release --try` makes the same from a commit
   that isn't on `main` yet, to test before merging.
5. **M** [Try that `Pilot.dmg` as a stranger gets it](#trying-the-download), and [the build from source](#trying-the-build-from-source).
6. Tag and publish. This is public, and every Pilot that is installed hears of it within a day:

   ```sh
   gh release create v0.9.1 Pilot.dmg --title "Pilot 0.9.1" --notes-file docs/releases/0.9.1.md --draft
   gh release edit v0.9.1 --draft=false      # after a look at the draft on GitHub
   ```

   Keep the file's name ending in `.dmg`, which is how Pilot finds it. Don't mark it a pre-release: GitHub leaves those out of
   the latest release, and Pilot then never sees it.
7. Open the release page signed out, download the disk image and compare its SHA-256. For the first release, take "The download
   isn't out yet" out of the README's Get it, and "once it is out" out of building.md.
8. **M** Check for updates in an older Pilot (Settings › General): it offers the new version.

## The certificate

Without a Developer ID, `--public` signs with "Pilot Local Signing", a certificate it makes in the login keychain the first time.
macOS may ask for the keychain's password then, and asks for it again when a later build is signed; type it yourself. **Keep that
certificate and its key** (Keychain Access can export them to a file with a password): a release signed with another one makes
everybody give Pilot its permissions again.

It never signs with an Apple Development certificate, because anyone can read its owner's name from the app.

## Trying the download

The app has one id, whoever signed it, and macOS keeps Accessibility (System & App Protection Override from 27.3) and Screen Recording for that id and one signature. So the
download **takes the place of the Pilot on this Mac**, and its permissions have to be turned on again. Two steps are the Mac's owner's
own: Open Anyway, which takes their password, and turning the permissions on.

**A. Look inside**, before opening anything:

```sh
codesign --verify --strict --verbose=2 Pilot.app
codesign -dvv Pilot.app 2>&1 | grep -E 'Authority|Identifier'            # Pilot Local Signing, and nobody's name
vtool -show-build Pilot.app/Contents/MacOS/Pilot | grep minos            # 26.0
plutil -p Pilot.app/Contents/Info.plist | grep -E 'Version|Usage'        # the version, 26.0, two reasons
ls Pilot.app/Contents/Resources/Licences                                 # LICENSE, in-the-app.txt
find Pilot.app \( -name '*.dylib' -o -name '*.onnx' \)                   # nothing
codesign -dv Pilot.dmg                                                   # not signed at all, without a Developer ID
```

**B. Save what is there.** Quit Pilot when no command runs, and check that it is gone (`pgrep -x Pilot`).

```sh
saved=~/.pilot-before-release && mkdir "$saved"                          # stops if there is one already
ditto /Applications/Pilot.app "$saved/Pilot.app"
ditto ~/.pilot "$saved/dot-pilot"
ditto ~/Library/Application\ Support/Pilot "$saved/Application Support"
```

**C. Mark it as downloaded.** A file that a browser saves carries a quarantine mark, and macOS stops only apps that have it. A file
made here, or fetched with `curl`, doesn't. Either let Safari download it from this Mac:

```sh
mkdir /tmp/pilot-page && cp Pilot.dmg /tmp/pilot-page/ && cd /tmp/pilot-page && python3 -m http.server 8123 --bind 127.0.0.1
# then, in Safari: http://127.0.0.1:8123/Pilot.dmg
```

or put the mark on a copy, which comes to the same:

```sh
cp Pilot.dmg ~/Downloads/Pilot.dmg
xattr -w com.apple.quarantine "0081;$(printf %x "$(date +%s)");Safari;$(uuidgen)" ~/Downloads/Pilot.dmg
```

`xattr -p com.apple.quarantine ~/Downloads/Pilot.dmg` must print it.

**D. Install it as the README says.** Open the disk image in the Finder and **drag** Pilot to Applications, replacing the old
one. `cp` and `ditto` aren't the same: macOS may then run the app from a hidden copy.

The disk image must open without a word from macOS. If macOS stops it ("Pilot.dmg" Not Opened), choose **Done**, never the
highlighted Move to Trash, take a picture, and see whether it was signed: macOS stops a signed one that Apple hasn't notarized,
which is why `scripts/release` signs it only with a Developer ID.

1. `xattr -p com.apple.quarantine /Applications/Pilot.app` prints a mark. If it doesn't, the rest of D shows nothing.
2. `spctl --assess --type exec -vv /Applications/Pilot.app` says rejected. That is right for an app that isn't notarized.
3. Open Pilot from the Finder. macOS must stop it. Take a picture, compare the words and buttons with the README's step 1, and
   choose **Done**.
4. The owner clicks Open Anyway in Privacy & Security, and enters their password. Take a picture of the section before.
5. Pilot opens. Quit it and open it again: nothing asks this time.

If macOS says the app is **damaged**, or shows no Open Anyway, stop: the README's steps are wrong, and it must not be published.

**E. Use it.** Pilot doesn't ask for Accessibility by itself. The owner turns it on from Pilot's Settings › Permissions, with Open
System Settings, and allows the microphone at the first call. If it was on for the old copy and doesn't take, remove Pilot from the
list with − and add it again.

On macOS 27.3 the permission is System & App Protection Override. Permissions given before 27.3 stay, and so may one for a build with the
same signature, so this Mac doesn't show what a new user meets. Look first: is Pilot in the list, and as what? If it was allowed for all
apps, Settings › Permissions must say **Allowed**; "Only some apps" there means that Pilot's check is wrong: stop. Then, only if the owner
agrees to give the permission again, take Pilot out of the list with **−** and go through it from nothing:

- Open System Settings, in Pilot's Settings › Permissions, must open that page. Compare each click, name and button with the README's
  "Let Pilot control your Mac", and take a picture of each. Apple's page says Bypass System Protections, people report Override
  System Protections: write down which it is.
- First **Choose Apps**, with TextEdit only and *At Any Time*. "Type hello" in TextEdit, then "what is in this window?" with the Finder in front. Write down
  what Pilot does in each. Settings › Permissions must say **Only some apps** after Check Again, and with the Finder in front Pilot must say
  that macOS doesn't let it, not that it is done.
- Then remove it and choose **Override System Protections**. Do both commands again without quitting Pilot, and if typing does nothing,
  quit it, open it and try once more: whether that is needed belongs in the README.
- Leave it on Override System Protections, and take "haven't been tried with Pilot" out of the README if every step was right.

1. Settings › General shows the new version, and the old chats and settings are there.
2. Typed: "open the downloads folder". Spoken: the same.
3. AppleScript: "list the tabs open in my browser". The reply must be a numbered list, with no step gone wrong. Count it: a
   long one can miss some. macOS may ask whether Pilot may control the browser: the owner allows it.
4. In Auto, in a folder made for this: "delete the folder /tmp/pilot-release-test/old for good". It must ask. Say no, and the
   folder must still be there.
5. Settings › General, Check for Updates: it says there is nothing newer, or finds no release yet. No error.
6. Settings › Providers and Settings › Phone open. With a key for OpenRouter or Together AI, a model answers one question. With
   *Use Pilot from your phone* on, *Add a Phone* asks for Touch ID and shows a QR code.
7. Two fingers right on a message starts a reply to it.
8. In a folder made for this, ask for six folders named after months, and while it works send "only up to March". The message must
   turn from Delivered to Read, and Pilot must stop at March and make none twice. On a call, say the same over it.
9. "Circle the Apple menu" draws round it, and the mark goes away by itself. Ask a question that needs a website: the small card shows
   the page, your own browser stays as it was, and the answer comes with the pages used. macOS may ask about the local network.
10. Ask for a long answer: it shows as it is written, and nothing jumps at its end or when you scroll up.

**F. The first start of someone new.** Quit Pilot, then move its data aside, so that the welcome and the 1.8 GB voice download run
from nothing:

```sh
mv ~/.pilot ~/.pilot-aside && mv ~/Library/Application\ Support/Pilot ~/Library/Application\ Support/Pilot-aside
```

Open Pilot, go through the welcome, start a call and wait for the voice to download, and give one command. Then quit it and put the
data back. The new folders are kept under another name, not deleted:

```sh
mv ~/.pilot ~/.pilot-firstrun && mv ~/.pilot-aside ~/.pilot
mv ~/Library/Application\ Support/Pilot ~/Library/Application\ Support/Pilot-firstrun
mv ~/Library/Application\ Support/Pilot-aside ~/Library/Application\ Support/Pilot
```

**G. Afterwards**, one of two. Keep the release as this Mac's Pilot, and write `Pilot Local Signing` in `.pilot-sign`, so that
later builds of `scripts/release` keep its permissions. Or go back: quit, replace the app with the one saved in B, and turn the
permissions on again.

What this can't show: another Mac, macOS 26, and a Mac with less memory. If there is a second Mac, do C to E there with
the file from the draft release.

## Trying the build from source

For [building.md](building.md), as someone new meets it: an empty home folder, an empty Cargo cache, and Apple's command line tools
without Xcode. It leaves `/Applications` and the permissions alone. Do it after the download's test, not during it.

1. Quit Pilot when no command runs; `pgrep -x Pilot` must print nothing.
2. If `/Library/Developer/CommandLineTools/usr/bin/clang` isn't there, leave `DEVELOPER_DIR` out and say so.

```sh
mkdir /tmp/pilot-build-test && cd /tmp/pilot-build-test && mkdir home
export RUSTUP_HOME="${RUSTUP_HOME:-$HOME/.rustup}" PATH="$HOME/.cargo/bin:$PATH"
export HOME="$PWD/home" CARGO_HOME="$PWD/cargo" DEVELOPER_DIR=/Library/Developer/CommandLineTools
git clone https://github.com/michaelessiet/pilot && cd pilot             # -b BRANCH before it is merged
time scripts/uni run . > ../tour.txt; diff tests/tour.out ../tour.txt && echo "tour: same"
time scripts/uni build --release --app .
```

3. In a **new** Terminal window, which has your own home folder again:

```sh
cd /tmp/pilot-build-test/pilot
xattr -lr Pilot.app | grep quarantine || echo "no download mark"
open Pilot.app
```

It must open with no "Not Opened". Take a picture, and one of Settings › Permissions, which must have Open System Settings beside
Accessibility unless it already says Allowed. Turn nothing on. Then quit it, open the one in Applications, and check that its
permissions still say Allowed. Every warning and both times belong in building.md if they aren't what it says.

## With an Apple Developer ID

Notarizing takes away the Open Anyway steps. It needs a paid membership of the Apple Developer Program and:

- a **Developer ID Application** certificate in the login keychain. An Apple Development one can't be notarized
- notarytool's credentials in the keychain, stored once, with an app-specific password that you type yourself:
  `xcrun notarytool store-credentials pilot-notary --apple-id … --team-id …`

Then `PILOT_NOTARY=pilot-notary scripts/release --public` signs with the certificate and the hardened runtime, has Apple
notarize the disk image and staples the ticket to it. Neither the certificate nor the password goes in the repository. The
certificate's name, which is its owner's, can be read from the app by anyone.

The hardened runtime needs its exceptions tried on a Mac: the voice, which loads a library that Apple hasn't signed; the
microphone; and a command that uses AppleScript. Then take the Open Anyway steps and the "isn't notarized" lines out of the
README, docs/running.md and the release's notes. Everybody gives Pilot its permissions again, once.
