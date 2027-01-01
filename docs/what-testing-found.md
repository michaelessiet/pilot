# What testing found

Notes from the first week of building Pilot (December 2026), on an Apple silicon Mac with 64 GB of memory unless a line
says Linux. They explain choices in the code that look odd without them. The numbers are from single runs on one
machine: good for comparing two versions, not as a benchmark.

## Reading the screen

- **An outline beats a screenshot for a small model**, but a long one hides what matters. The first outline stopped at 300
  elements in window order, and a chat app's sidebar used them all. Now elements outside the window, and text that only
  repeats its row's name, are left out; when there is still too much, the sidebar keeps its first rows and the rest of the
  room goes to the chat.
- **Electron and Chromium apps** don't give their whole Accessibility tree until asked, and leave "which app is in front?"
  unanswered for two seconds. Pilot asks the app itself: opening one went from 2.2 s to 0.25 s.
- **Some pages say they are loading forever.** The first look of a command no longer waits, and a page that is busy but
  unchanged for 1.5 s counts as loaded. "Scroll down" on a live page went from 4.8 s to 0.8 s.
- **Windows numbered front first** swapped numbers each time one was brought forward, so Pilot went back and forth. The
  numbers now stay put while it works.

## Doing things

- **Saved commands need proof.** A command is saved only when the screen showed that it worked. Text that Pilot typed itself
  doesn't count: that is how a misheard name was once saved as a working search.
- **Steps that work shouldn't count as tries.** Long tasks used to stop after six model calls, however well they went. A
  task now goes on while it gets somewhere, and stops after three tries in a row that don't.
- **Opening the place isn't doing the thing.** Asked to open a chat and ask somebody something, a model opened it, said
  "Opening…" and wrote done, as it plans from the screen before the chat is there. Pilot now holds the parts of a request
  against the steps that were done (`pilot/finish.uni`) and has the model go on with what no step shows. Looking at the
  steps, and not asking the model each time, keeps "open a new tab" at one model call.
- **A check can be taken for an order.** Asked whether every part was done, a literal model wrote the message again: on a
  Mac, one draft stood there five times. A message that the steps show is typed isn't asked about now, and the same text
  isn't typed into the same place again after a check.
- **A command that printed something and exited 1 may have worked.** `du` does this when it can't read one folder.
- **Reading takes time.** Commands that only read have a longer limit than ones that change things, and one that is stopped
  keeps what it printed.

## Hearing

- **Give the speech model few names.** Told up to 100 names to expect, Qwen3-ASR ran out of room and lost the end of the
  command: on 110 recorded commands in 15 synthetic accents, 41% came back wrong. With 12 short names and the language set,
  14.5% did (Linux).
- **450 ms of silence is too short** to end a command: "open… Brave" became two. It is 700 ms, and 1.6 s after a word that
  plainly goes on ("open", "to", "and").
- **Keep half a second from before speech starts**, or the first syllable of "hey" is lost.
- **On very short sounds** the model sometimes answers with its own list of names. Three or more of them back in the same
  order are thrown away, and the quick model's words used.
- **Talking over Pilot must run once.** Speech over a quick command once stopped it, became the next command, and stopped
  that one too, until Pilot died. Now only "stop" stops it, and the rest goes to the command at work.
- **The int8 Kokoro voice** is a third of the size and sounds like a different speaker; Pilot uses the full one.
- **Knowing your voice:** on real recordings the same speaker scored 0.55 to 0.89 and different speakers 0.12 to 0.21. A turn
  passes at 0.35, or 0.45 while another app plays sound.

## Speed on a local model

- One plan with many actions, so a command is usually one call to the model.
- A system prompt that never changes and a conversation that only grows, so the server's prompt cache is used again.
- After an action, only what changed on the screen is sent.
- The first action runs while the rest of the plan is still being written.
- Simple commands ("open Safari") don't use the model at all.

On nine typed commands replayed on made-up pages and files, the mean time from typed to done was about 1 s with
Qwen4-35B-A3B on the Mac, 3.1 s with Claude Sonnet and 5.4 s with a Codex model.

## Still open

- A watch looks only while Pilot is open, and reads only through connectors. The watches have been tested with a made-up
  mailbox, not with a real one.
- Pilot can't restart itself after a crash. Started again, it brings back the chat and offers the command that was cut short.
- Drawing on the screen ([features.md](features.md#drawing-on-the-screen)) has been tested without a Mac's screen: where
  things go, how long they stay and when a guide goes on. How it looks and how smoothly it moves there isn't known yet.
- Pilot's own cursor, and your pointer coming back after a click ([features.md](features.md#pilots-own-cursor)): with nobody at the
  mouse every kind of click lands on a Mac, and the pointer comes back each time. With a hand on it, the version before was in the
  way. Pressing without the mouse, waiting for a pause and giving it back sooner came after that, and no hand has tried them yet.
  A folder in Finder was opened and then double-clicked as well, as Finder opens it and says that it didn't. That is mended, and clicks
  in Safari and Chromium browsers are given to their window, which needs no mouse: 10 of 10 landed of each kind, with nobody at it.
- Subagents don't stop when you move the mouse; Stop in the window stops them.
- There is no cancelling of the Mac's own sound from other apps, so a loud video can still confuse it.
