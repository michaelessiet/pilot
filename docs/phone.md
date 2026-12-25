# Pilot from your phone

A chat page your own Mac serves, for a phone, a tablet or another computer you let in, at home or away. It is
off until you switch it on, and nothing of it runs on a server of Pilot's: there is none.

## Set it up

1. Install [Tailscale](https://tailscale.com/download) on the Mac, open it and sign in. A free account does.
2. In Pilot, **Settings › Phone**, switch on *Use Pilot from your phone*, and choose who can reach the page:
   - **My Tailscale devices** (the default): only what is signed in to your Tailscale network. The phone needs
     Tailscale's app too, switched on when you use the page.
   - **Any browser**: the page has a public address, so the phone needs no app. A stranger who finds the address
     gets the empty page and nothing else. Tailscale calls this Funnel and it is in beta.

   The first time, Tailscale may ask you to allow HTTPS or Funnel for your account. Pilot shows the link.
3. Press **Add a Phone** and confirm with Touch ID. A QR code shows for five minutes.
4. Point the phone's camera at it, open the page and confirm with Face ID (or a fingerprint, or the phone's
   passcode). On an iPhone, *Share › Add to Home Screen* then makes it an app.

Settings › Phone lists the devices, each with when it was last used and **Remove**. Switching it off closes the
way in at once and keeps the list.

The Mac has to be awake, with Pilot running. *Keep this Mac awake* stops it from going to sleep by itself, on
battery too; closing the lid still puts it to sleep. While the Mac is locked Pilot can answer and run
command lines, but can't click or read the screen.

**A way of your own.** With a tunnel or a proxy you run, set `remote_way = "own"` and
`remote_address = "https://…"` in the settings file, and lead that address to `http://127.0.0.1:8765`
(`remote_port`). It has to be https. Whoever runs it can read nothing you say, but could swap the page itself
for another, so use one you trust.

## How it is kept safe

Two locks, one inside the other:

- **The way in.** Pilot listens on this Mac alone (`127.0.0.1`). Tailscale leads an https address there; the
  connection is decrypted on the Mac, not at Tailscale.
- **Its own end-to-end encryption.** Everything said is sealed again between the phone's browser and Pilot, with
  keys that come from the QR code. Someone who could read the https connection would still see only sealed
  messages, and could not change one, send one again or answer in the Mac's place.

What happens when a phone is added ([`devices.uni`](../pilot/devices.uni) has the steps in full):

1. Touch ID on the Mac, or its password where there is no Touch ID. A Mac with neither can't add a phone.
2. The QR code holds a 256-bit secret, good for five minutes and one phone. It is in the part of the address that a
   browser doesn't send, so it never goes over the network.
3. The phone makes a key that its browser won't give out, not even to the page. The two sides exchange public keys,
   each marked with the secret, so nobody between can put in their own.
4. The phone makes a passkey, which needs Face ID or its like, over that exchange. Without it nothing is added.
5. The Mac tells you which phone was added.

From then on, each visit agrees on keys of its own (P-256, HKDF-SHA256, AES-256-GCM), so a key that leaked later
doesn't open what was said before. Each message has a number and is taken once.

A browser that lost its key (Safari clears a page not opened for a week) gets back in with Face ID, if it still has
the page's cookie. The passkey alone, on another device your iCloud Keychain synced it to, doesn't. A device not used
for three months has to be added again.

**Files.** Photos, videos and files go up to the Mac in sealed pieces, up to 500 MB each and 12 with a message. They land
in `~/.pilot/attachments`, each in a folder of its own, readable by you only, never as something that runs, and marked as
downloaded, so macOS asks before it opens an app or a script among them. The phone doesn't choose where. What isn't
sent with a message within a day is deleted. No model Pilot talks to takes video, so a video goes to it as eight pictures
spread over its length; its sound isn't heard. The phone can bring back a file that went with a message, and no other.

**Watching the screen.** The screen button on the page shows the Mac's main display live, everything on it: other
apps, notifications, Pilot's own windows. It is H.264 video from the Mac's own encoder, at up to 60 frames a second,
sealed like everything else, and it takes less when the connection is slow. It is only to look at: nothing done on the
phone clicks or types on the screen. It needs *Screen & System Audio Recording* for Pilot, which macOS asks for in
System Settings; Pilot doesn't ask from the phone. While someone watches, Pilot's item in the menu bar reads *Screen
shown*, its menu names the phone and stops it, and macOS shows its own sign. *Show this Mac's screen* in Settings ›
Phone switches it off altogether. Only one display is shown, and a locked or sleeping Mac shows what it shows there.

**What a phone can do**: what you can in Pilot's chat.

- Channels: make, search, name, colour, pin, file in folders, archive, delete with Undo, branch, and give one its own
  model, instructions and memory. The Mac's window stays in the channel it is in.
- Messages: reply, edit and send again, ask again, copy, the steps and pictures of the screen behind an answer, its
  sources, and saving a channel as Markdown. A page or a picture Pilot wrote opens live, shut off from the phone page,
  its keys and the network.
- Plans, with *Run This Plan*; subagents, with their questions; tasks, saved commands, memory; the model, how much it
  thinks, and when Pilot asks.
- `/` for commands and skills, `@` for a channel, the Mac's clipboard, its screen or a file on it.
- One finger: across the top bar for the next channel, right on a message to reply, down on a sheet to put it away.
  Each is a button too.

Not from a phone: switching Auto on, *Always Allow*, calls and spoken replies, the workspace and its terminal, and the
settings that aren't about the chat. The page can't notify you while it is closed.

When Pilot asks first is the same as for a message typed at the
Mac, and Auto counts for it only with *Auto for scheduled and phone tasks* on.

**Answering Pilot's questions.** When Pilot asks before it sends, deletes or pays, the question shows on the Mac and on
the phone, and the first answer counts. Each question has a number and an answer names it: a tap meant for a question
that is over, or has made way for another, does nothing and says so. For a command from the phone Pilot waits ten
minutes, and no answer is a no. *Always Allow* is offered on the Mac only.

## What it can't promise

- **The phone's word for Face ID.** Pilot checks that the passkey says its owner was recognized. A phone that was
  tampered with, or a browser with a made-up passkey, could say so without asking. The secret in the QR code, which
  only shows after Touch ID, is what keeps strangers out.
- **An unlocked phone.** Once added, the page opens without Face ID each time, like a mail app. Whoever holds
  it can also answer yes and watch the screen. Remove a lost phone in Settings › Phone.
- **The page itself comes from the way in.** Tailscale owns the `ts.net` names. In theory it could get a certificate
  for yours and serve another page; that would show in the public certificate logs. With a proxy of your own it is
  whoever runs that.
- **Someone at your unlocked Mac**, or a program that runs as you, can already do all this and more.

## Working on the page

The page is a few files in [`assets/web`](../assets/web), with no build step and nothing from elsewhere.

```sh
scripts/uni run tests/page_server.uni /tmp/page
```

serves it with a made-up Pilot behind it, on this computer only, and prints an address that adds the browser you open
it in.
