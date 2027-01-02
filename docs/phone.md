# Pilot from your phone

A chat page your own Mac serves, for a phone, a tablet or another computer you let in, at home or away. It is
off until you switch it on. Your Mac is the server: Pilot opens a tunnel from it to a small end on the web, so nothing
has to be installed besides Pilot, on the Mac or on the phone.

## Set it up

1. In Pilot, **Settings › Phone**, switch on *Use Pilot from your phone*. *How it is reached* stays on **Pilot's tunnel**.
   Pilot doesn't come with a tunnel end yet: put one on your own Cloudflare account, which is free
   ([`relay/README.md`](../relay/README.md)), and give Pilot its address there.
2. Press **Add a Phone** and confirm with Touch ID. A QR code shows for five minutes.
3. Point the phone's camera at it, open the page and confirm with Face ID (or a fingerprint, or the phone's
   passcode). On an iPhone, *Share › Add to Home Screen* then makes it an app.

Settings › Phone lists the devices, each with when it was last used and **Remove**. Switching it off closes the
way in at once and keeps the list.

The Mac has to be awake, with Pilot running. *Keep this Mac awake* stops it from going to sleep by itself, on
battery too; closing the lid still puts it to sleep. While the Mac is locked Pilot can answer and run
command lines, but can't click or read the screen.

**Over Tailscale instead.** Nothing between you and the Mac can then change the page, and nothing can be used up. Install
[Tailscale](https://tailscale.com/download) on the Mac and sign in (a free account does), then choose:

- **Tailscale**: only what is signed in to your Tailscale network reaches the page. The phone needs Tailscale's app too,
  switched on when you use the page.
- **Tailscale, any browser**: the page has a public address, so the phone needs no app. Tailscale calls this Funnel and it
  is in beta.

The first time, Tailscale may ask you to allow HTTPS or Funnel for your account. Pilot shows the link.

**Another address means adding each phone again.** A phone's keys, its passkey and its cookie belong to the address it was
added at. So does going from one way to another, or from a `workers.dev` address to a domain.

**A way of your own.** With a tunnel or a proxy you run, set `remote_way = "own"` and
`remote_address = "https://…"` in the settings file, and lead that address to `http://127.0.0.1:8765`
(`remote_port`). It has to be https. Whoever runs it can read nothing you say, but could swap the page itself
for another, so use one you trust.

## How it is kept safe

Two locks, one inside the other:

- **The way in.** No port of the Mac is opened. Pilot dials out to the tunnel end over https and keeps that connection.
  At the end the Mac has a name made from a key only it has, and it proves that on each connection, so nobody can
  answer in its place. The https connections end at Cloudflare, which is why the second lock matters. Over Tailscale,
  Pilot listens on this Mac alone (`127.0.0.1`), and the connection is decrypted on the Mac, not at Tailscale.
- **Its own end-to-end encryption.** Everything said is sealed again between the phone's browser and Pilot, with
  keys that come from the QR code. Someone who could read the https connection would still see only sealed
  messages, and could not change one, send one again or answer in the Mac's place.

**What the tunnel end sees:** the page's files, which are public; the public halves of keys; the page's cookie, which is no
use without the passkey; how much is sent, and when; and the phone's IP address. Not what you type, what Pilot answers, a
file, its name, or the screen. It keeps nothing. It passes on only Pilot's own requests, up to 1.2 MB each, and as many in a
day as whoever runs it allows.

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
- A message while Pilot works in that chat, which joins the work ([features.md](features.md#writing-to-pilot-while-it-works)); the
  red button stops it.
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

## The app for iPhone

A small app beside the page, with both programs in it: **Pilot** and **Pilot Code**. The button with
three lines opens the list of chats or agents, and at its top you go from one program to the other. It is a trial. It isn't in the App Store, so it is built on a Mac with Xcode, for the iPhone simulator or an iPhone of your own
([`mobile/README.md`](../mobile/README.md)).

**Look at it first.** *Look Around Without a Mac* on its first page shows a made-up Mac with chats and a team of agents. Nothing
is sent and nothing is kept.

**Add the phone.** In Pilot, **Settings › Phone › Add a Phone**, and confirm with Touch ID. In the app, press *Scan the Code*, or
*Paste the Link Instead*, and confirm with Face ID. That is done once for both sections. For Pilot Code there is a switch of its
own ([below](#pilot-code-from-your-phone)).

**Pilot.** The chats you have on the Mac, and what the page can do: write, also while Pilot works, send photos and files, answer
what it asks, search, run a plan, and make, rename and file chats. The screen button shows your Mac's screen live above the
chat or across the phone; with two fingers you come closer.

**Pilot Code.**

- *What needs you*, the first page, has every question and every finished piece of work, in all projects. A question stands there
  with what it is about, and **Don't** and **Allow** under it; a long one is opened first. **Review** opens finished work.
- *A conversation* opens from there or from the list, which has the projects with their agents. What you write goes to that agent, to a project's Lead, who
  splits work among agents, or to the Orchestrator, who knows all projects. The round button stops it while it works.
- *New agent* starts one: what it should do, and whether it only looks, asks first or edits freely.
- *Review* lists the files it changed, and a press on one shows its lines. **Send back** returns the work with a word of yours, and
  **Merge into** your branch asks once more, then brings it in. When something changed since you read it, nothing is merged
  and it says so.

**A bad connection.** What you wrote stays in its box until it has gone, also when the app is closed. When an answer got lost the
app says that it doesn't know whether a thing was done; press again without worry, as it is done once. It looks for your Mac every
few seconds by itself.

**This phone**, the little phone at the top of the list, has:

- *Ask for Face ID*: when the app was away for five minutes. On from the start.
- *Before each Allow and Merge*: Face ID for each of these in Pilot Code. Off from the start.
- *Forget* the Mac: the phone can't reach it until you add it again. A lost phone you remove on the Mac, in Settings › Phone.

**When it can't get through**, it says why: the Mac is away or asleep, Pilot or Pilot Code is closed, the switch is off, or which
of the two sides needs an update. The app and the Mac have to be of about the same time while this is a trial.

The app comes from your own build and not through the tunnel, so a changed page (see
[below](#what-it-cant-promise)) can't reach it. It believes that it was removed only when your Mac itself says so, and never
shows words that came unsealed. Apple has nothing to do with what is said, and it doesn't notify you while it is closed.

## Pilot Code from your phone

Pilot's app for phones has a section for Pilot Code: your projects and their agents, what each says and asks, and their
changes. It talks to Pilot Code itself, so it works with Pilot closed. The page in a browser doesn't have it.

1. Add the phone in Pilot, as above, with *How it is reached* on **Pilot's tunnel**. It is added once, for both.
2. A tunnel end put up before January 2027 has no way in for Pilot Code: [update it](../relay/README.md#update-it).
3. In Pilot Code, **Models and keys › On your phone**, switch it on. It is off until you do.

The Mac has to be awake with Pilot Code open. Pilot Code opens a connection of its own to the same tunnel end, with
the same key of this Mac's, and everything is sealed in the same way ([`code/phone.uni`](../code/phone.uni)). It reads
Pilot's list of phones and never changes it: a phone removed in Pilot is out of Pilot Code at once, and a phone can only be
added in Pilot, with Touch ID.

From the phone you can write to an agent, a project's lead or the Orchestrator; start, stop and remove an agent; choose
whether it looks only, asks first or edits freely; answer its questions; read its changes; send them back with a word; and
merge them. An answer names the question you saw, and a merge the changes you read and the branch they go into: if any of
them has moved on, nothing happens and it says so. What you ask for is done once, also when a bad connection makes the phone
ask again or Pilot Code is closed and opened meanwhile. These are taps on your phone alone. No agent, and not Pilot either,
has a way to them. The project's conversation says which phone a merge came from.

Not from a phone: switching Auto on, *Always*, adding a project by its folder, models, keys and connections. A diff over 80
KB is read on the Mac, and so is a question over 12,000 letters, which the phone can only refuse.

## What it can't promise

- **The phone's word for Face ID.** Pilot checks that the passkey says its owner was recognized. A phone that was
  tampered with, or a browser with a made-up passkey, could say so without asking. The secret in the QR code, which
  only shows after Touch ID, is what keeps strangers out.
- **An unlocked phone.** Once added, the page opens without Face ID each time, like a mail app. Whoever holds
  it can also answer yes and watch the screen. Remove a lost phone in Settings › Phone.
- **The page itself comes through the way in.** Whoever controls the tunnel end, or Cloudflare, could hand a phone another
  page, and a page that isn't Pilot's could read what you type and see, and answer for you. This is the limit of any web
  page: encryption that the page does can't guard against the page. What limits it: Pilot fetches its own page from outside,
  like any phone would, when the tunnel opens and about every six hours, and closes the way if a byte differs; a tunnel
  open to everyone lets through only pages of Pilots it knows; and the code of the tunnel end is in this repository. What
  remains is one changed page handed to one phone and not to Pilot's check. Only an app on the phone ends that. Turn
  on two-factor sign-in for the Cloudflare account, and use your own tunnel end or Tailscale if you don't want to trust
  someone else's.

  Passing the https connection on still locked, to end on the Mac, was looked into. Cloudflare does that only on a paid plan,
  each Mac would need a certificate of its own, and whoever controls the domain could still get another one: seen
  afterwards in the public logs, not prevented.

  Tailscale owns the `ts.net` names. In theory it could get a certificate for yours and serve another page; that too would
  show in those logs. With a proxy of your own it is whoever runs that.
- **Someone at your unlocked Mac**, or a program that runs as you, can already do all this and more.

## Working on the page

The page is a few files in [`assets/web`](../assets/web), with no build step and nothing from elsewhere.

```sh
scripts/uni run tests/page_server.uni /tmp/page
```

serves it with a made-up Pilot behind it, on this computer only, and prints an address that adds the browser you open
it in. `scripts/uni run tests/page_server.uni /tmp/page 8799 tunnel http://localhost:8787` has it reached through a tunnel
end that runs on this computer ([`relay/README.md`](../relay/README.md)).

When you change a file of the page, run `python3 relay/pages.py`: a tunnel end open to everyone lets through only the pages
in its list.
