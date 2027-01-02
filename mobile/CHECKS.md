# Checking the app on a Mac and an iPhone

The whole run for both sections, Pilot's and Pilot Code's: the simulator, then an iPhone with a made-up Pilot, then, with
the owner's yes to each, the real relay, Pilot and Pilot Code. One worktree, one install. The app has only run on Linux. Get it
running, fix what stops it, measure it, take pictures, and say whether uni can carry the full app. [README.md](README.md)
says how the app is made.

## After the run of 2 January that began at fb1a239

Start from `claude/code-phone-app-next`: it is `claude/code-phone-app` with a newer uni (`claude/pilot-mobile-code-uni-next`)
and what only a simulator can show:

Steps for both: `tests/ui/steps/keyboard.steps`.

- **The keyboard over the list:** tap *Message*, type, press the button for *Your chats*: the keyboard goes as the list comes, and stays
  away when it closes. The same with the sheets, and in Pilot Code's section. In the list, *Search* still brings it up.
- **The first capital:** in an empty *Message*, ten times each, with the keyboard's own keys (`keys hi`, not `type`): after opening the app and
  tapping the box, after Send, after changing to another empty chat, and from *Search* to *Message*. Each begins with `H`.
- **The last crash:** with the app open, `kill -SEGV` its process, which `xcrun simctl spawn booted launchctl list | grep pilot`
  numbers. Open it again: under *This phone*, *Pilot closed by itself*
  shows when and where, *Copy* copies it, *Remove* takes it away for good.
- **A file from the Mac** opens under its own name, and a second channel of the same name opens as the numbered one.

## Look at these first

Written on Linux and checked there only for their types. They have never run, and Apple's compiler has seen only some of them
(`phone_pick.m` since af1305c), so expect small fixes here before anything else:

| File | What is new in it | Checked in part 2 by |
|---|---|---|
| `native/phone_pick.m` | All of it: choosing photos and files, small pictures, the system's pages to look and to share | 5, 6 |
| `native/phone_feel.m` | `ph_cover` (the app switcher), `ph_networks` (another network), `ph_say` (VoiceOver), `ph_twelve` (the clock), `ph_stays` (no backup of what is written), `ph_exceptions` (an Objective-C crash, kept with the others) | 3, 7, 8, 10, 13 |
| `native/phone_crash.c` | The last crash, kept on the phone. It runs on Linux in `tests/crash.uni`; on iOS never | the last crash, above |
| `native/phone_pick.m` on `-next` | `PilotShown`: a file's own name on the system's page | above |
| `native/phone_keys.m` | `ph_owner`: Face ID on coming back | 8 |
| uni's `std/ui/host.ios.uni` | Selection, handles and the edit menu; what VoiceOver reads; the text size | 1, 9, 10 |
| uni's `--app` for iOS | The icon through Xcode's `actool`, and `PrivacyInfo.xcprivacy` in the bundle | 14 |

A fix in the first three is this branch's. One in uni goes on a clean branch of uni-lang, as the rules below say.

## Rules

- **Parts 1 to 4 use made-up chats and agents only**, beside the owner's own.
- **Four things need the owner's own yes, each asked by itself and waited for:** installing on the iPhone (part 4), updating
  the relay (5), using the real Pilot (6), and using the real Pilot Code (7). A yes to one is no yes to the next.
- No hosted model in parts 1 to 4. The made-up Pilot and agents answer from written replies.
- Merge, release, pay, deploy or install nothing that isn't named here. Leave the installed Pilot and the files in the owner's own
  checkout alone.
- **Another session may be testing Pilot Code on this Mac.** Leave its windows, simulators and processes alone, and stop only
  what you started. Take speed numbers only while the Mac is otherwise quiet. With a second simulator booted, give `simctl`
  yours by its id in place of `booted`.
- No name, address, real chat, project or screen, relay address, link to a code or device id in a commit, a pull request
  or a picture.
- Commit small, as the owner's GitHub noreply address, on this branch, and never force a push. Keep apart the fixes to
  Pilot's section, the line and `native/` (also picked onto `claude/pilot-mobile`, #68), and those to `code/`, `pilot/` and
  `relay/` (also onto `claude/code-phone`, #69). A fix in uni goes on a clean branch of uni-lang's own.
- **Build the app and the Mac's two programs from the same commit.** Since 2 January they make their keys another way, and an app
  from before doesn't connect to a Mac from after, or the other way round. Add the phone anew if it was added before.
- Report what you saw, with numbers, and what you couldn't try.

## 1. Get ready

In the owner's checkout of this repo, or a new clone:

```sh
git fetch origin
git worktree add -B claude/code-phone-app ../pilot-phone origin/claude/code-phone-app
cd ../pilot-phone && export P=$PWD
xcodebuild -version && xcrun simctl list runtimes | grep iOS
scripts/uni --version && mobile/uni --version   # two pins, each built once; needs cargo
sh mobile/tests/check.sh                        # five lines of ok
for f in code/phone_test.uni code/crew_test.uni pilot/devices.uni; do scripts/uni test $f; done   # 3, 6 and 5 passed

export T=$(mktemp -d) && cd "$T" && npm init -y && npm install wrangler@4 ws
node "$P/relay/test.mjs"                        # the relay on this Mac: lines of ok
node "$P/mobile/tests/code_check.mjs"           # Pilot Code's section by touch, 15 lines
node "$P/mobile/tests/attack.mjs"               # a thief between the phone and the Mac, 56 lines that say ok
```

Nothing of this reaches Cloudflare. No Xcode or iOS runtime: stop and say so, since installing one is the owner's to decide. If the
app's uni doesn't build, or typing is broken, `export UNI_REV_FILE=$P/mobile/uni-plain.rev` for `mobile/uni` alone gives
the same uni without the new typing.

## 2. Pilot's section, on the simulator

Terminal 1, left running (prints `code` and a link, a new one after each use):

```sh
cd $P && mobile/uni run tests/phone_stand_in.uni /tmp/pilot-stand-in --port 8811 --line
```

Terminal 2:

```sh
cd $P/mobile && ./uni devices --ios             # choose a simulator by its whole name, not the iPhone
SIMCTL_CHILD_UNI_UI_FPS=1 ./uni run:ios --release --device "iPhone 17 Pro" main.uni --pair "LINK" --measure --tour
```

`--tour` adds the phone, types, sends, reads and shows the screen by itself, in about a minute.

Lines to read: `BENCH fps= p99_ms=` (frames drawn while something moves), `PHONE memory mb=`, `PHONE screen fps= late_ms=
kbps=` (`late_ms` is how old a picture is when shown), `PHONE way ms=` (to the Mac and back).

Pictures with `xcrun simctl io booted screenshot X.png`, light and dark (`xcrun simctl ui booted appearance dark`): adding a
phone (run without `--pair`), chat, list of chats, question, screen in the panel, screen filling the phone, keyboard up,
phone on its side.

By touch, with Xcode's UI tests: [`tests/ui/`](tests/ui/README.md) has steps for much of this list. `typing`, `chat` and `screen` go by
places and are older than the new pages, so a place may have moved; `around`, `sheets` and `away` go by name. Once that works, a step by
name is the better one to write for the rest. `sh tests/steps.sh` tries the names on any computer first.

By those, by hand or with computer use:

1. **Typing**, hardware keyboard off: `teh weather is niec` gets corrected, and predictions show. Delete, move the caret by a
   tap and by holding space, write five lines. Send, then type again: no letters of the sent message come back. Compose a
   Japanese word. Press Send: the keyboard stays up, and the box is empty at once.
   **Paste and selection:** hold on a word for the loupe and the menu, drag both handles, Cut, Paste, Select All. The menu sits by
   the words, above the keyboard. In an answer the same with Copy, with the keyboard down. The caret blinks.
2. **Chat:** scroll Garden to its oldest and back with the arrow. A half-written message waits in its chat. Words that make the
   made-up Pilot act: `long` writes, `delete` asks, `fail` fails, `wait` works ten seconds (press Stop).
3. **Away:** home for 30 seconds and back, with news within 2 seconds. Stop and restart the made-up Pilot with the same folder:
   not reachable, then found.
   Press **Try Again** while it is stopped: nothing changes. Start it, press again: it is there at once. Without pressing, within
   about 5 seconds. Switch the Mac's Wi-Fi off and on: it is found again by itself.
4. **While Pilot works** (`wait`): write another message. Send shows beside Stop, which keeps its place; the message says
   *Delivered*, then *Read*.
5. **Photos and files:** **+**, *Photos and videos*, two pictures and a video (`xcrun simctl addmedia booted FILE…`), then *Files*.
   Small pictures and how far each is show over the box. Take one off. Swipe the system's page away: nothing is added. Send,
   then press a picture in the message: it opens large, and Done returns to the chat at its place.
6. **Under an answer:** copy, reply, the steps, and **…** with every item of its sheet; *Share the reply* opens the system's page.
   *Plan first* under **+**, then **Run This Plan**.
7. **Chats:** the name at the top, or a finger held on a chat in the list, opens what can be done with it: rename, colour, pin, folder,
   archive, delete and *Undo*. **+** over the list makes one. Write in a sheet's field: the sheet stays over the keyboard and under
   the top of the screen. *Search* `day 12:` and press what it finds: the chat opens at that message.
   **+** by the box: *Model* and *When Pilot asks*. Type half a message, end the app from the switcher, open it: it is still there.
8. **This phone**, the button beside *Pilot* and *Pilot Code* in the list: *Ask for Face ID* (`Features › Face ID › Enrolled` on the simulator). Away for
   over 5 minutes, it asks. The app switcher never shows the chat.
9. **Text size:** `xcrun simctl ui booted content_size accessibility-large`, and `large` to go back: every page grows at once, and
   nothing is cut but the one-line names. Pictures of the chat, the list and a sheet.
10. **VoiceOver** can't run on the simulator. Xcode's Accessibility Inspector, or a UI test, reads the same elements: each page's are
   named, *Message* is a text field, a sheet hides what is behind it, and `app.buttons["Send"].tap()` presses it.
11. **Forget** on the same sheet asks and returns to the first page.
12. **Look Around Without a Mac** on the first page, with the made-up Pilot stopped: a yellow line on every page says *Made-up Mac.
   Nothing here is real.* Write something, answer its question, open the screen and fill the phone with it, make a channel,
   search. Home and back: no Face ID, and it is still there. **Leave** returns to the first page, and adding a real one works after.
13. **Clock:** Settings › General › Language & Region, 24-hour time off and on: the times in the app follow when it opens.
14. **The bundle:** in the app under `~/.uni/cache/run`, `plutil -lint PrivacyInfo.xcprivacy Info.plist` says OK twice, `xcrun assetutil --info
   Assets.car` names `AppIcon`, and the build printed no warning about the icon. On the Home Screen the icon fills its shape to the edge,
   with no black corners.

That a test finds things by name is new in uni too, and has never run: print the step `tree` once first.

## 3. Pilot Code's section, on the simulator

Stop terminal 1's made-up Pilot. There instead, in `$T` (it prints a `link` good for five minutes, and waits):

```sh
node "$P/mobile/tests/code_check.mjs" --hold
```

Terminal 2, as before without the tour: `… main.uni --pair "LINK" --measure`. The app opens in Pilot's section. Now press
Return once in terminal 1: **Pilot is closed from here on.**

1. Menu at the top left, **Pilot Code**: one project, and an agent, *Digits*, that wants to run `git push origin main`.
2. **Don't**. It goes on without, and is then ready to review.
3. **Review**, open `a.txt`, back, **Merge into main**, **Merge**. It ends on the project's page.
4. The team button at the top right, **New agent**, write anything, *Ask first*, **Start**. Its conversation opens and it answers.
5. Write to it, and to the Orchestrator.
6. Home for 30 seconds and back, with news within 2 seconds.
7. Return again in terminal 1: the app says that Pilot Code can't be reached, and nothing hangs.

Look at the edges by the notch and the home indicator, the box over the keyboard, the list and the merge sheet moving smoothly, and
a diff going sideways under a finger while its numbers stay. Numbers: `BENCH` while you scroll a conversation and open the
list, and `PHONE memory`.

Pictures, light and dark: what needs you, a conversation, a question, a review, one file, the merge sheet, a new agent, the
list. Then Pilot Code on the Mac with its made-up team, `cd $P && scripts/uni run pilot_code.uni`, the gear: the row **On your
phone**, with its switch off.

## 4. The iPhone, with the made-up Pilot (ask first)

On 1 January 2027 the owner said to use the simulator and not his phone. Skip this until he says otherwise.

Ask once, in one message: the iPhone on a cable, unlocked, Developer Mode on, a free Apple account in Xcode › Settings ›
Accounts, and **a yes to installing "Pilot Trial"**, which opens for 7 days. Trusting the developer, the camera and
local network prompts, Face ID and any firewall prompt on the Mac are the owner's to answer.

Start part 2's made-up Pilot again with `--at "http://$(ipconfig getifaddr en0):8811"` added (same Wi-Fi). Then:

```sh
cd $P/mobile && DEVICECTL_CHILD_UNI_UI_FPS=1 ./uni run:ios --release --device "ITS NAME" main.uni --measure
open /tmp/pilot-stand-in/code.png               # Scan the Code in the app, then Face ID
```

| Measure | Good |
|---|---|
| `BENCH` while Garden is scrolled hard, and during `long` | 120 on a Pro, 60 on others; p99 under 17 ms |
| `BENCH` while the owner types, and how it feels beside Messages | No lag, nothing lost, corrections work |
| Memory at rest, and after 2 minutes of screen | Under 150 MB, not growing |
| The screen for a minute, panel and full | 60 fps, `late_ms` under 60 on Wi-Fi |
| Icon press to chat | Under 1 second |
| App size (`~/.uni/cache/run`); heat and battery after 10 minutes of screen | Write down |

Also dictation, pinching the screen nearer, turning the phone, and swiping the list away. The owner takes the pictures on the phone.
The made-up Pilot has no Pilot Code: that section says so here, and its turn on the iPhone is part 7.

## 5. Update the relay (ask first)

Done on 1 January 2027: skip this, unless `relay/` changed since.

The relay is live on the owner's own Cloudflare account, from `main`. It has no way in for Pilot Code yet. Unless the owner already said
yes to this in this session, ask:

> Shall I update your relay on Cloudflare so that Pilot Code can use it too? The address and your phones stay as they are, it
> stays on the free plan, and Pilot reconnects by itself after a few seconds.

```sh
cd $P/relay
git diff origin/main -- relay.js wrangler.toml pages.json   # what changes: read it
npx wrangler@4 whoami                                       # the account the relay is on
npx wrangler@4 deployments list                             # note the version that runs now
npx wrangler@4 deploy
```

Keep any settings that relay has and this `wrangler.toml` hasn't, and leave the `MACS` secret alone. Then Pilot's Settings › Phone
says *Ready* again, and the phone page still opens. To go back: `npx wrangler@4 rollback`. On a no, go on with part 6 and
leave out part 7.

## 6. The real Pilot, over the relay (ask first)

> Shall I use the trial with your real Pilot for five minutes, to measure the relay? It will show your real chats and screen on
> your phone. I'll read numbers and take no pictures.

1. The owner presses **Forget** in the app, then in Pilot Settings › Phone › **Add a Phone**, and scans the code.
2. Run as in part 4. The screen for a minute on **Wi-Fi**, then on **mobile data** (Wi-Fi off, the phone on its cable so that the
   lines still come; or a tap on "Live" shows the numbers).
3. For each: `way ms`, `late_ms`, fps, kbps (the screen waits a little longer, 14 to 100 ms, when pictures come unevenly: no
   stutter, and no faster or slower stretches), and how long an answer takes to start. From the Mac alone the relay took about 290
   ms there and back.

## 7. The real Pilot Code (ask first, and only after part 5)

> Shall I open this version of Pilot Code with your real projects, so that your phone can work with them? Your agents stay as they
> are, and I do nothing in them without asking.

1. No other Pilot Code may be open: if one is, ask the owner to quit it. Then `cd $P && scripts/uni run pilot_code.uni --agents`. macOS
   may ask whether it may use Pilot's keys in the keychain, which is the owner's to answer.
2. The owner switches on **Models and keys › On your phone**. The row goes from *Connecting* to *Ready*.
3. **Pilot Code** in the app's list: the real projects are there. Then quit Pilot on the Mac: this section goes on working, and
   Pilot's says that the Mac can't be reached. Open Pilot again after.
4. On mobile data: open an agent and read. One short message, to an agent the owner picks, after asking: it uses the model set there.
   Write down the time from Send to the message showing as taken, and from an answer's start on the Mac to its first words on
   the phone. Under a second is good.
5. The owner answers a real question if one waits, and merges only what they want merged.
6. Quit Pilot Code and open it again; leave the phone asleep for ten minutes. Both times it finds its way back.
7. Write to a made-up project's agent, and turn on aeroplane mode the moment you send. Turn it off after half a minute: the words
   arrive once, or are back in the box. Then the same on mobile data in place of Wi-Fi.
8. In Pilot, Settings › Phone, **Remove** the phone: both sections are out at once. Add it again if it is to stay.

## 8. Clean up, and what to say

Ask whether the app and **On your phone** stay. `xcrun simctl uninstall booted dev.uni.examples.pilot.phone`, stop what you started,
remove `/tmp/pilot-stand-in` and `$T`, and the worktree once everything is pushed. Leave the pull requests as drafts.

Say in this order: can uni carry the full iPhone app, yes or no, with the numbers that decided it; what doesn't work, for each
section; what you fixed, by commit; what you couldn't try; where the pictures with made-up chats are; and how it felt to the owner.
