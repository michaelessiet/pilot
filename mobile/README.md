# Pilot for phones: the trial

A small app in uni for an iPhone: the chat with Pilot on your Mac, its questions, and the Mac's screen live.
It answers one question, whether uni can carry the whole app. It's a program of its own beside Pilot and isn't
part of Pilot's releases. It has a second section for Pilot Code, which it reaches by itself, with Pilot open or closed.

It's let in and speaks as [the phone page](../docs/phone.md) does, through Pilot's tunnel or on your own network.

**State:** tried on Linux against a made-up Pilot and a real Pilot Code with written replies, as a whole and page by page, and
both sections on the iPhone simulator. What came since, and an iPhone itself, are still to be tried: [CHECKS.md](CHECKS.md) is the run for that.

## Try it

`./uni` is the compiler this app needs, built once (`uni.rev`; some of it isn't in uni's main branch yet).
Before this goes to Pilot's main branch these go to uni's: what [Pilot Code needs](https://github.com/michaelessiet/pilot/pull/63), and
uni-lang's pull requests 217 (icon and Info.plist), 218 (headers of a WebSocket), 219 (typing), 221 (selecting text), 222 (VoiceOver),
223 (larger text), 225 (the App Store's files), 226 (the keyboard goes as a sheet comes), 227
(the first capital) and 228 (a row that scrolls across), with the two commits `6995a6fe` (the
simulator's Keychain) and `61b1707d` (VoiceOver's crash). Then `uni.rev` names a commit of uni's main branch.

```sh
cd mobile
sh tests/check.sh                       # the whole app by touch against a made-up Pilot, on this computer
sh tests/gap.sh                         # how soon it finds a Pilot again that went away
python3 tests/picture.py /tmp/pages && ./uni run tests/pages.uni /tmp/pages      # a picture of every page (PILOT_PICK=assets/icon.png in front for one with a file)
(cd .. && scripts/uni run tests/code_for_phone.uni) > /tmp/pages/team.json && ./uni run tests/code_pages.uni /tmp/pages   # Pilot Code's pages
./uni run:ios --release                 # on a simulator or an iPhone, on a Mac with Xcode: it asks which
```

The made-up Pilot (`../tests/phone_stand_in.uni`) has real keys and real pairing, and made-up chats and a
made-up screen: `cd .. && mobile/uni run tests/phone_stand_in.uni /tmp/stand-in`.

[`tests/code_check.mjs`](tests/code_check.mjs) tries the Pilot Code section whole: a real tunnel end and Pilot Code on this
computer, its agents on written replies, and the app by touch with Pilot closed. It says how to run it.

What the app takes after it: `--pair LINK`, for a simulator, which has no camera, and `--measure`, which prints
the memory it takes and how the screen goes. `--tour` has the app write, read and watch by itself for that.
It sends a message to the chat that is open, so give it the made-up Pilot.

## How it's made

| File | What it does |
|---|---|
| `app/app.uni` | The window, the pages before the phone is let in, and the sections. Another section is a case of `Section` |
| `app/chat.uni`, `app/talk.uni` | The Pilot section: what it draws, and what it knows |
| `app/composer.uni` | The box at the foot of a chat, with the files and the message that go with what is written |
| `app/files.uni`, `app/thumb.uni`, `app/pick*.uni` | Files to the Mac and from it in pieces, small pictures of them, and the system's pages to choose and look |
| `app/code/page.uni`, `app/code/state.uni`, `app/code/line.uni` | The Pilot Code section: what it draws, what it knows, and its own line to the Mac |
| `code/*.uni`, `pilot/work.uni` | Links to Pilot Code's own looks, diffs, code colours and names for things, so that both draw alike |
| `app/screen.uni`, `app/video.uni`, `app/decode*.uni` | The Mac's screen: the panel, the asking and the order, the decoder |
| `app/gate.uni`, `app/scan.uni`, `app/camera*.uni` | Adding the phone |
| `app/around.uni` | A Mac made up in the app, for a look around without one: no line, no keys and nothing kept |
| `app/crash.uni`, `native/phone_crash.c` | The last time the app ended by itself, kept on the phone and read under This phone. Nothing sends it |
| `app/guard.uni`, `app/lock.uni` | Whether the app asks who you are when it was away for 5 minutes, and the page that does |
| `app/sheet.uni`, `app/manage.uni` | The sheet that comes up from the foot, and what it holds for a chat, for how Pilot works and for tasks |
| `app/session.uni` | What is going on with the Mac while the app is open: news, asks and answers, by name |
| `app/line.uni` | What is said to the Mac, sealed, and being let in |
| `app/way.uni` | How a sealed message gets there, and nothing else: a way straight to the Mac would go here |
| `app/door.uni`, `app/keys*.uni` | The code, the pairing's proofs, and this phone's own keys |
| `app/feed.uni` | What the Mac sends, read |
| `app/look.uni`, `app/parts.uni`, `app/drawer.uni` | Colours and drawings, buttons, the list from the left |
| `native/phone_android.c`, `native/android/` | The same for Android, below |
| `native/*.m` | The Secure Enclave, VideoToolbox, the camera, a tap in the hand, and the system's pages for photos and files |
| `PrivacyInfo.xcprivacy`, `icon.png`, `icon.py` | What the App Store asks of the build: the privacy manifest, and the icon, square to its corners, with what draws it |

A file named `x.ios.uni` stands in for `x.uni` on an iPhone. The others are what a computer has in its place,
so that everything but the native code runs and is tested on one.

### Android

**State: written and type-checked. The app has never run on Android**, on an emulator or a phone. What it stands on in uni has run
on an emulator: a window, touch, typing, connections, moving pictures and what TalkBack reads (uni-lang's pull requests 229 to 234).

A file named `x.android.uni` stands in for `x.uni` there. Four of them are links to the iPhone's (`keys`, `phone`, `pick`, `decode`): both
phones' native code has the same functions. On Android `native/phone_android.c` passes each on to Java in `native/android/pilot/phone`,
which the app carries compiled (`native/android/classes.dex`, written by `native/android/make_dex.sh`; `--check` says whether it is
up to date).

| | On Android |
|---|---|
| The phone's keys | In the Keystore, in the phone's secure hardware where it has some. Before Android 12 the Keystore can't agree on a key with the Mac, so that one key is in a file that only the Keystore opens |
| Who you are | The system's own page: a fingerprint, a face or the screen lock |
| Adding the phone | The camera (`Eyes.java`), and a reader of the code of Pilot's own (`app/qr_read.uni`), as Android has none for an app. Reading is tried on a computer, in pictures turned, leaning, soft and dim: `tests/qr_read.py` |
| A file from the Mac | You choose where it is kept, and it opens from there |
| The list of recent apps | Shows no picture of the app |
| The Mac's screen | The phone's own decoder (`native/phone_android_video.c`); the processor turns each picture into colours (`native/phone_rgba.h`, tried by `tests/rgba.c`), where an iPhone's decoder does that itself |

`./uni build --app --target android` makes `Pilot Trial.apk`, with the Android SDK and NDK.

The phone's key is in the Secure Enclave. A second key there, which answers only to Face ID, Touch ID or the
passcode, confirms that it's you as a passkey does in the phone page; an app can only use passkeys with a
paid developer membership.
