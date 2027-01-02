# What Pilot does, feature by feature

The [README](../README.md) is the short version. This page has the detail, written as each part was
built, with what was tried on a Mac and what was not. "The Mac it was built on" is an Apple silicon
Mac with 64 GB of memory.

## The chat window

Pilot has a chat window, laid out as a team chat app is: Open Chat in the menu bar icon's menu
opens it. Typed and spoken commands go to the same chats.

- **The sidebar:** Everything (the Main chat), Tasks, Saved (the commands Pilot saved
  because they worked) and Memory; your chats, each with its badge, newest first, and a blue
  dot while a subagent of it works; Running, which is Pilot's own command and its subagents,
  each with how it stands ("Working · step 2", "Waiting · for the screen", "Needs input");
  and you at the foot, with the model in use and the switch for the overlay look. The pen
  starts a new chat (⌘N), named by its first message; right-click a chat to clear or delete
  it; ⌘F searches.
- **Channels:** a channel is a chat for one thing Pilot does for you, with its own colour, icon
  and instructions, and, if you like, its own model, voice setting and memory. ⌘1 to ⌘9 go to them.
  What Pilot is doing, and what it asks, stays in the channel you asked in: in another, the top
  bar says where Pilot is, and a question shows as a line over the box with **Show**, which goes
  to it. Return and Escape answer it only there.
- **Replies:** reply to any message, yours or Pilot's, and its quote goes with yours.
- **The chat:** your words on the right in Pilot's colour; Pilot's replies in grey bubbles
  on the left, in Markdown, with the line breaks Pilot writes and code in colours in about
  twenty languages, each with a link to the task it did ("Did 3 steps"); a few of your
  saved commands to send with a click; the box, with + to give the message to a subagent,
  the microphone and the voice button to start a call, and Return to send.
- **The task panel** (⌘. or the panel button) opens on its own when Pilot picks up a command:
  its steps as they are done, the pictures of the screen it took at each step, its question
  if it has one, and its answer. Its list shows every task, in every chat, by when, each with
  a ring that says how it stands (turning while it works, amber when it needs you, green when
  done, red when it didn't finish, dashed while it waits) and a picture of the screen;
  Needs you; and the chat's Subagents. "Add a task" starts one.
- **Pictures of the screen** are taken only when the Mac already lets Pilot record the screen
  (Privacy & Security, Screen & System Audio Recording); Pilot never asks for it here. They
  are small (640 pixels wide), kept in `~/.pilot/screens` for the newest 40 commands, and
  off with `history = false`. The window holds only those that show in the panel, at the size
  it shows them, and lets them go five seconds after they don't.
- **Memory:** the page shows what Pilot remembers about you in every chat, each with a button
  to forget it. Say or type "remember that my standup is at 9:30", "forget that…" or "what do
  you remember about me?"; the model also keeps what you tell it about yourself
  (`remember "..."`), and Pilot reads each conversation for more by itself (see *Memory from
  the conversation*). They live in `~/.pilot/memory.md`, which you can edit.
- **The model sees the whole chat:** every command, what Pilot did and said, and what its
  subagents sent back, up to the size set in Settings (see *The context window*). Past it the
  oldest messages are summarized, only while nobody is speaking and no command runs.
- **Speed:** the chat goes at the start of the message, before the screen, and only grows
  from one command to the next, so the model's server keeps it in its cache; your memory is in
  the system message, which changes only when a fact does. Hello, thanks, the memory and chat
  commands are answered at once without the model.
- Everything is kept in `~/.pilot/conversations`, `~/.pilot/subagents.json`,
  `~/.pilot/screens` and `~/.pilot/memory.md`. `history = false` in `settings.toml` turns it
  all off.

### Writing to Pilot while it works

A message sent while Pilot works on something in the chat goes to that work, rather than waiting for its end or
stopping it. Write it in the chat window, the overlay or on [the phone's page](phone.md), or say it on a call.

- **When it is read.** At the next step: before the next click, key or command, or at once while the model writes, whose
  reply is ended and asked for again. A step under way is finished first; a command line that only reads is cut short
  after ten seconds. The message says "Delivered · Pilot reads it next", then "Read".
- **What it does.** A correction or something more to know changes what is left, and nothing already done is done again.
  A question is answered, and the work goes on. "Stop" or "never mind" ends it, as Stop does. Something else to do
  instead takes its place.
- **Several at once** are read together, in the order they were sent.
- **None is lost.** One that comes as the work ends, or after it failed, is the next command. After Stop nothing starts
  by itself: what wasn't read goes back to the message box, and shows as not read.
- **While Pilot asks for a yes**, "yes" or "no" by itself answers it. Anything else takes the question back: the step isn't
  done, and Pilot asks again if it still stands. With words in the box, Return sends them and is no yes. After any
  message, a yes given before it covers no step that is left ([safety.md](safety.md#when-pilot-asks-first)).

While you type, Pilot's next step on the screen waits until you send it or pause for two seconds: the app it works in
would come forward, and the rest of your words would go there. What Pilot types itself never lands in its box
([safety.md](safety.md#when-pilot-asks-first)).

Stop keeps its place in the box; Send comes beside it once there are words. Text in another channel's box isn't sent
to the work: it stays there, and Pilot says where it is working. Work that was written to isn't saved as a command, nor
learned from as one that went well by itself. It works the same with every model, and for subagents
([`pilot/steer.uni`](../pilot/steer.uni)). A task nobody writes to sends its model nothing more than before.

### Subagents

A chat can hand a piece of work to a subagent, which works on it in a conversation of its own
while Pilot goes on, and sends its result back to the chat (it shows there as "Subagent
“Compare hotels” finished", and the model sees it with the rest of the chat). The model
hands work over by itself when you ask for something long you can leave it to (`delegate
"task"`, or `delegate read "task"` for work that only reads), or you do: + in the box, or
"Hand work to a subagent" in the panel's Subagents tab, with "Reads only" for one that only
reads. Click a subagent to see its conversation in the panel, with its steps, its question
(Do it, Don't) and a box to write to it, also while it works; the arrows open it in a window of its own. Stop
stops it; the bin removes it.

There is one screen, one mouse and one model server, so they are shared (`subagents.uni`):

- **The screen is taken in turns.** A subagent takes the screen at its first click or key,
  keeps it while it works, and gives it back when its command is done; another waits
  ("Waiting · for the screen"). Your own commands come first: Pilot takes the screen at once,
  waiting only for the one step a subagent has in hand, and the subagent waits until your
  command is done. A subagent whose screen was changed under it looks again before its next
  step.
- **A command line waits for nobody** unless it uses the screen. A subagent builds, tests or
  searches while you and Pilot use the screen, for up to 15 minutes a line. That time doesn't
  count toward the 20 minutes its whole task has, up to four hours. One that opens an app or a
  page, runs AppleScript or uses the clipboard takes its turn, for up to 30 seconds
  (`guard.uses_screen`), and one that does both (`make && open out.app`) is written as two lines
  (`guard.mixes_work`). Pilot can't see what a script or a build opens from
  inside itself: that comes up whoever has the screen. What a subagent runs is stopped with it,
  and when Pilot quits.
- **A subagent asks when Pilot would.** It follows Ask or Auto as you pick it, from its next step, and what you always
  allow ([safety.md](safety.md#the-three-modes)).
- **Subagents that only read** never click, type or press keys, so they run beside Pilot and
  each other without waiting.
- **The model serves Pilot first:** a subagent doesn't start a request while one of Pilot's
  own is being written, so the voice path keeps its speed.

Not yet: subagents don't stop when you move the mouse (Stop in the window stops them), and
they read files and web pages only through the screen, as Pilot does, apart from research:

### Always-on agents

A subagent does one piece of work and is over. An always-on agent is kept until you remove it: something
wakes it, it works, it says what it found in its chat, and it rests until the next time. The **Agents** page,
in the chat window's list, shows them all: what each is for, what wakes it, what it does now or when it is next
due, what it said last, and a question when it needs you. The list has an amber dot while one does.

**To make one**, press *New Agent* and say what it is for and what wakes it, write it in the box
(`/agent weekdays at 9 read what is new in my mail`), or ask for it in a chat ("keep an eye on that build and
fix what breaks"): the model then makes one (`agent "when" "goal"`), and Pilot asks you first when the words
came from a page or a mail it read. What can wake one:

| | |
|---|---|
| **Until it's done** | It starts now and goes on, through quits and sleep, until its goal is reached |
| **At a time** | `weekdays at 9:00`, `every 30m`, `tomorrow at 5pm`, as scheduled tasks take them |
| **When a folder changes** | `when ~/Downloads changes, …`: a file that is still being written is waited for. What the agent itself writes there wakes it once more at most |
| **When there's news** | `when Ana writes in Slack, …`: a watch on a connected service ([below](#pilot-in-the-background)), which asks the model only when something changed |

It can also ask to be woken once more by itself ("look again in an hour").

**It carries on** when the chat window is closed, when Pilot quits, updates or crashes, and when the Mac slept.
Each step that changes something is written down before it is done (`~/.pilot/agents/ID/log.jsonl`, in
`pilot/standing.uni`). When it was cut off in the middle of one, it is told so, and the same step again is held
back until it has looked whether it happened (tests: *after a force quit it goes on where it was, and looks before it does a step again*;
`scripts/uni run tests/agents_check.uni` kills one for real). A time that passed while it couldn't work wakes it once, not once for each time it missed, and it
is told how late it is. Two Pilots open at once don't both do the work: the first has the agents, and the other takes over
when it is gone (`tests/agents_check.uni --two`). A damaged list of agents is put aside and the last good one used, and
Pilot tells you. When Pilot closed three times in a row in the middle of its work, it asks you whether to go on.

**What it can't do:** work while the Mac is asleep, its lid is closed, or Pilot isn't open. No app can: macOS
stops them all. While an agent works, Pilot keeps the Mac from falling asleep by itself if it is plugged in
(a switch on the Agents page, `caffeinate -s`): not on battery, nor while an agent rests or waits for your
answer, and a closed lid always wins. Turn on
*Open Pilot when I log in* so that they go on after a restart.

**It asks, and waits.** Before it sends, pays or deletes anything it asks, in Auto too
([safety.md](safety.md#always-on-agents)). A question waits for you as long as it takes, also through a quit:
it is no yes and no no. Meanwhile the agent rests. Its question is on the Agents page, in the task panel, on your
phone, and in a notification.

**What it may use.** Each agent works at most 4 hours a day, and its requests cost at most $2 a day: a guess on the
high side, from the length of what is sent and the listed price. Where Pilot knows no price (Claude, Codex, Grok and Nexus, whatever
your plan there), it counts $3 and $15 per million tokens, so that there is always a limit. Thinking that a
provider doesn't show isn't in it, nor is what its watch over a connected service asks, which rests while a question or a limit
holds the agent. A request that would pass the
limit isn't sent, and with a large context window picked an agent is given only what leaves it about forty requests in its
day's dollars (test: *how much of a chat the model is given goes by where it runs…*). Sleep and waiting for you don't count. At a limit it
stops and asks whether to go on that day; the next day it goes on by itself. Both are set on the
Agents page. At most three agents work at once on a hosted model, one on the model on this Mac. One that rests has no thread and asks the
model nothing: Pilot looks at the clock and the folders twice a minute, and only while there is an agent to
wake. When the model lets it wait for half a minute, its row says so. A model that says nothing for two minutes is
given up on, and it tries again at the next look, then after 1, 2, 5, 15 and then every 30 minutes, with the same
model (`scripts/uni run tests/agents_check.uni --hang` leaves one hanging for real).

It works with whatever provider and model Pilot uses, with command lines and connected tools where it can, and
takes the screen in turns as a subagent does. Between two times it remembers what it wrote down for itself
(*What it keeps in mind*, on its own page) and its last answers. Write to it there, or from your phone, and it
goes on with your words.

With `history = false` nothing is kept on the disk, and an agent ends when Pilot quits.

Checked on a Mac with a made-up model only, and not with real sleep. Not there yet: an agent can't start another one, and each uses the model Pilot uses.

### Research in the background

Ask for something that takes a few websites to answer ("research which e-bikes under €2,000 have a
belt drive"), and Pilot can leave it to a subagent that browses, while you and Pilot go on. Or start
one yourself: `/research` and the question, or + in the box, *Research in the Background*. The
answer comes back to the chat, with the pages it used under it.

It has a small browser of its own (`browser.uni`, `native/pilot_browser.m`), apart from yours, with
Safari's engine. Your mouse, your keyboard and the app you are in are never touched, and it needs no
permission from macOS.

- **You see what it does.** The page it is on is live on a small card in the corner, on every Space,
  with the step it is on, and clear of Pilot's floating chat. Drag it anywhere, make it small, or stop
  it there. When the answer is found the card says so and goes after 12 seconds.
- **You can step in.** Click the card, or *Show Page* in the panel, and the page opens in a window:
  look, sign in, get past a question the site asks. The research waits while it is open, and goes on
  from where you left it when you press *Give Back to Pilot*.
- **It reads pages as text**, their headings, words, links, fields and filters, as Pilot reads a
  window. That is quick, works with every model, and costs little. A picture is sent only when a
  page's text says too little.
- **Prices are read on the page that has them**, not taken from a search's results, which may be months old. The
  answer says which price it is: for what day, for how many, and whether it is only the lowest.
- **It only reads.** It opens pages, follows links, types in a site's search box, and presses
  filters, tabs, "Show more" and "Reject all". It never buys, books, posts, sends a form, signs up,
  deletes or agrees to terms: those are refused in Pilot itself, whatever the model or a page says
  ([docs/safety.md](safety.md#research-on-websites)).
- **Three at once.** Another waits for one to be done. One that finds its answer in the search
  results or in a page's text never opens a browser at all.

It is signed in nowhere until you sign in there yourself, in its window. Settings › Web lists the
sites you used in it and forgets them all with a button, and turns research off: a question that needs
a site is then a command like any other, for which Pilot opens it in your own browser. When the search
is limited, a research looks at another search engine's page of results. A research isn't kept if
Pilot quits in the middle: write to it in the panel to start it again.

### How the chat window moves

The look and motion borrow from two design videos ("10 high craft transitions" and "10
design tips") and from Pilot's own orb. Pictures and short GIFs of each are made by
`PILOT_SHOTS=dir uni test pilot/menubar.uni`, which also writes a walkthrough's frames to
`dir/reel` with where the pointer is in each (`frames.tsv`).

- **Pilot's orb is its face:** in the header, the box and on the empty chat. It breathes
  while listening on a call and turns while thinking or working, in the colour of what Pilot
  is doing. Beside the chat's name, a line says what it is doing ("Working · step 2", "On a
  call · listening", "Needs your answer").
- **The panel follows the work:** it slides in from the right at a command's first step (a
  question answered in words leaves it shut), its steps rise in one by one, and a task's ring
  turns while it works.
- **Your message is in at once**, before the work is done.
- **Thinking, in one line:** from Return on, three dots and "Thinking · 4 s" stand where the reply
  will be, with the last whole sentence of the model's thinking under them when it sends any.
- **The reply as it is written:** its words fade in one after another, evenly however large the
  pieces a model sends, in the bubble they will stay in: Markdown shows no mark before it means
  something (`md.so_far`). The chat glides to its end, and leaves you where you are once you
  scroll up. When the reply ends nothing in it moves: the finished message has the same parts
  in the same places, its steps over it, and its buttons fade in under it. Under Reduce Motion
  the words are there at once.
- **Button to progress:** the send arrow turns into the turning orb while Pilot works, the two
  crossfading with a slight scale.
- **Steps:** each step's spinner turns into a check or a cross with a small pop.
- **Search grows out of its icon** (⌘F) and folds back when you leave it empty.
- **Stage the focus:** when Pilot asks before it acts, the rest of the chat steps back and
  the question card stands out with an accent edge.
- **Animate less the more it is used:** most moves are quick springs under 250 ms. Only the
  orb, the shimmer and the rings run on a clock, and only while Pilot or a subagent works or
  Pilot is on a call with the window in front, so an idle window costs nothing. With Reduce
  Motion on (System Settings > Accessibility > Display), they don't run at all.

### Gestures

Two fingers on a trackpad, in the chat window and the floating chat:

| Fingers | What it does | Also |
|---|---|---|
| Right on a message | Replies to it | Reply, under it and in its menu |
| Right or left across the top bar | The channel before, or the next | ⌘1 to ⌘9, the sidebar |
| Left on the messages | Shows the tasks (chat window) | ⌘. |
| Right on the tasks | Back to the list, then hides them | ⌘. |
| Right on a channel in the sidebar | Pins or unpins it | Its menu |
| Left on a channel | Archives it, with Undo | Its menu |
| Pinch the messages | Larger or smaller text | ⌘+ and ⌘− |

One finger on the phone's page:

| Finger | What it does | Also |
|---|---|---|
| Right on a message | Replies to it | Reply, under it |
| Right or left across the top bar | The channel before, or the next | The list of channels |
| Left on the list of channels | Puts it away | Tap outside it |
| Down on a sheet | Puts it away | Its ×, or tap outside it |
| Down on the messages while typing | Puts the keyboard away | |

A channel can be changed while Pilot works. What it is doing, and what it asks, stays in the channel
you asked in: in another, the top bar says where Pilot is, and a question shows as a line over the
box with **Show**, which goes to it. Return and Escape answer it only there.

What is swiped follows the fingers, with a mark that fills in once lifting them would do it; bring
them back first and nothing happens. A swipe is never the only way to do a thing, and none sends,
stops or answers anything: a channel with tasks still asks before it is archived. Scrolling and
selecting text work as before. A table or a line of code that scrolls sideways scrolls first. With
Reduce Motion on, things still follow the fingers but don't spring back.

## In the chat: replies, attachments, commands, the workspace

None of this needs a permission from macOS except notifications, which macOS asks about once.

**Under a reply:** copy it, edit your message and send it again in its place (what came after
goes), ask again, or branch the chat from there into a new one. How fast the model wrote it is
beside them (`61 tok/s`). Maths written as LaTeX reads as text. A page or picture in a reply
(```` ```html ````, ```` ```svg ````) gets a **Preview** button that opens it live in the panel.

**The box:**

- `+` attaches files and pictures (also ⌘O, a drop on the window, or ⇧⌘V for what is on the
  clipboard). Text files are given to the model whole when short; from a long one, the
  passages that answer the message. Pictures go to models that see. A video goes to
  the model as eight pictures spread over its length, as no model here takes video; its sound
  isn't heard.
- `@` names more to read: `@chat:"Trip to Lisbon"`, `@clipboard`, `@screen`, `@memory`, or a
  path (`@~/Documents/plan.md`), completed as you type.
- **How much the model thinks** is picked beside the words, in the floating chat too: the levels
  the model in use has, or a word that it never thinks or always does. It is one level for all
  models, and each is asked for the nearest it has: medium is high for a model with low and high.
  `/think`, the model's menu, Settings › Model and the phone page set the same. Picked while Pilot
  works, it counts from your next message.
- `/` lists Pilot's own commands, done at once without the model: `/plan`, `/attach`,
  `/model`, `/think`, `/copy`, `/edit`, `/retry`, `/fork`, `/pin`, `/folder`, `/export`,
  `/share`, `/undo`, `/workspace`, `/schedule`, `/bigger`… and one for each skill. **⌘K**
  searches them all; **⌘/** shows every shortcut on one sheet.
- **Plan mode** (`/plan …`, ⇧⌘P, or always in Settings › Asking first): Pilot writes the
  steps it would take and does nothing; **Run This Plan** does them.
- **Esc** stops Pilot at its next step, as the orb in the box does.

**The header** has the model in use (a menu to change it, and how much it thinks) and a small
meter of how full the conversation is against where it is compacted.

**The list of chats:** pin a chat, file it in a folder, export it as Markdown (⇧⌘E) or copy
it as Markdown, from its menu or a right click.

**Workspace** (⇧⌘G): the folder Pilot works in. What changed in it as git sees it, each
file's diff in colour, stage and commit, a command line, and **checkpoints**: before every
command Pilot keeps the folder as it is (a commit under `refs/pilot/checkpoints`, which
touches neither your branch nor your index), and *Go Back to This* puts every file back after
a yes. `/undo` goes back to before the last command.

**Settings:**

- *General*: the chat's text size in points, 10 to 32 (also ⌘+ and ⌘−, a point at a time),
  spacing, a notification when a command ends or Pilot needs an answer while you are
  elsewhere, the daily check for a newer version, and the welcome shown on a first run.
- *Model*: temperature, top-p and the longest reply. *Model library* says whether each model
  fits this Mac's memory.
- *Instructions*: your own words given to the model before every message, kept as presets
  in `~/.pilot/presets`.
- *Automation*: commands at a time of day, on some days, once, or every so often (`9:00
  summarize my inbox`, `weekdays at 9 …`, `every 30m check the build`), and hooks, which are
  your own shell commands run when a command starts, finishes, fails or needs an answer.
- *Phone*: Pilot's chat on your phone, at home or away (off by default). It goes through
  a tunnel Pilot opens itself, or Tailscale, sealed end to end, and only for phones you add
  with a QR code, Touch ID on the Mac and Face ID on the phone. It has the chat's channels, plans, subagents, tasks and
  commands, sends photos, videos and files, and shows the Mac's screen live. Questions before sending, deleting or paying can be answered there.
  [phone.md](phone.md) says how to set it up and how it is kept safe.

**After a crash** Pilot opens the chat you were in with what you had typed and attached, and
offers to run again the command that was cut short.

Tested on the made-up Mac and in the window's tests (`scripts/test --all`). The notification
prompt, the phone page on a real network and the preview's web view were not checked on a real Mac
when this was written.

## Connectors, the plugin library and skills

Pilot can reach apps directly through **connectors** (MCP servers), which is quicker than their
windows: Slack and Gmail through their own servers, and anything in the MCP registries. A
connected tool goes to the model beside the screen's actions and `run`, as
`tool slack.search {"query": "from:ana"}`, and the model picks whichever is quickest. Settings ›
Connectors has them, and **the library** to add more:

- The library searches the **official MCP Registry** (registry.modelcontextprotocol.io: about
  98,000 servers, an open API, publishers' domains checked but servers not reviewed) and marks
  as **Trusted** what **GitHub's registry** lists (about 1,400, chosen by GitHub) and what a
  company runs on its own domain (`com.stripe/mcp` at mcp.stripe.com). Trusted come first; the
  rest say who published them. Slack's and Gmail's own servers aren't in either registry yet,
  so they are listed from the companies' docs. A server can also be added by its address.
- Opening a listing shows what it can do before it is installed (its tools, asked of the server
  when it answers without a sign-in) and its versions. **Installing always asks first**, and
  keeps the version chosen (a package runs as `npx -y pkg@1.2.3`, `uvx pkg==1.2.3` or a
  container at its tag).
- Signing in is OAuth 2.1 in the browser (PKCE; the browser comes back to
  `http://127.0.0.1:33418/callback`). Pilot registers itself where it may; **Slack and Google
  don't let apps register themselves**, so each needs a client you make, with that redirect
  address: a Slack app (api.slack.com/apps) with the user scopes the listing shows, approved by
  the workspace; a Google Cloud OAuth client (Desktop app, Gmail API on, marked for an
  AI-powered agent). Give Pilot its client ID and secret in Settings, then Sign In.
- Tokens, client secrets and keys are kept in the login keychain (service "Pilot connectors"),
  through Apple's `security` tool so that a new build reads them without macOS asking. Never in
  ~/.pilot/connectors.json, the log, or the screen.
- The confirm rule covers tools: Pilot asks first only before one that sends, deletes or
  overwrites, posts publicly or pays (by the server's hints and the tool's name: `send_message`
  asks, `create_draft` and `search` don't).

**Skills** are folders in ~/.pilot/skills with a SKILL.md (the Agent Skills format: a `name` and
a `description` at its top, then the steps). The model is told each one's name and description,
and reads a skill (`skill "name"`) when a command fits it. Settings › Skills lists them.

## Pilot's own cursor

While Pilot works in your apps, a cursor of its own shows where it clicks, types, drags and scrolls: Pilot's orb, drawn out to a
point. A ring marks a click. When Pilot asks before a step ("I'm about to press Send"), the cursor waits on that button and is
amber. It goes when the command is done. It is on unless you turn it off in *Settings › General › Pilot's cursor*
(`own_cursor = false`).

![Pilot's cursor on a light and a dark page, and amber while it asks. Drawn, not a screenshot.](images/cursor.png)

It is a picture: clicks go through it, it takes no keys or focus, and the pictures the model gets leave it out. It never holds a
click up. Pilot clicks as soon as it knows where, and the cursor glides there meanwhile, so you see where Pilot clicks rather than a
warning before it. With Reduce Motion on it doesn't glide.

**Your mouse stays yours**, as far as macOS allows. There is one pointer on a Mac, and some clicks need it:

| Pilot's step | Your pointer |
|---|---|
| Presses a button, link, menu item, tab or checkbox that the app names for macOS (Accessibility) | Not touched |
| Clicks a place it saw in a picture, or a tile or icon without a name, where the app tells macOS that it can be pressed; the same for its menu (a right click) | Not touched: it is pressed there without the mouse |
| Types, or presses keys | Not touched, unless a field takes no focus without a click |
| Scrolls where there is a scroll bar that macOS can set: most Mac apps and Safari | Not touched |
| Opens a file or a folder in Finder | Not touched: Finder is asked to open it |
| Clicks anything else in the browser in front, when that is Safari, Chrome, Brave, Edge, Arc or another built on Chromium: a drawing, a chart, a tile that the page doesn't tell macOS of; double clicks, right clicks and drags there | Not touched: the click is given to the browser's window. The same place clicked again within half a minute gets the mouse, as nobody tells Pilot whether the first arrived |
| Clicks anything else in another app, Firefox included | Borrowed: it is there for about a twentieth of a second, and then back where you had it |
| Drags in other apps; scrolls in Chrome, Brave and the like | Borrowed in the same way, for as long as the drag or the scroll takes |

A click that needs your mouse waits for a pause in your hand, a quarter of a second without a move, and a second and a half at most.
With nobody at the mouse it doesn't wait. If you go to another app meanwhile, Pilot doesn't click and tells the model so.

If you move the mouse while Pilot has it, it comes back sooner, moved as far as you moved it. If you are holding a button down, to
drag something, Pilot waits up to four seconds for you to let go, and tells the model if you don't. A busy Mac may get to the click
late: until then the mouse is yours, and it comes back after the click all the same. A click of yours in that moment lands where
Pilot clicked. The keyboard is another matter: Pilot types in the app in front, so type elsewhere only when it is done. In the
overlay look, moving the mouse still [stops Pilot](safety.md#how-to-stop-it).

With several displays the cursor is on the one Pilot clicks on. Pilot and its subagents share the one cursor, as they share the
screen: whoever has it moves it. A research has none, since it reads in a browser of its own.

On a Mac with nobody at the mouse every kind of click landed, 10 of 10, in Chrome and in Safari, and of those only the
scroll took the mouse; Finder opened its folders without it. A hand on the mouse hasn't tried this version yet. `scripts/uni run tests/cursor_check.uni` counts on a Mac which clicks
land and whether the pointer comes back. It moves the mouse itself: with `--hand` it leaves it to you, clicks while you use it,
and says which clicks took it, for how long, and how long they waited.

## Drawing on the screen

Pilot can show you things over any app instead of only telling you. Ask "where do I export this?", "draw how DNS works" or
"teach me to make a pivot table", or just "draw a cat". It works with every model, on your Mac or online: a model only names
what to mark, or writes a diagram as a few lines of text or a picture as simple shapes, and Pilot places and draws it.

- **Marks.** A circle, a box, an underline, a highlight, an arrow at something or from one thing to another, and short notes.
  A mark goes on the element itself. Where the window's outline has none, on the words found in a picture of the window,
  read on your Mac by macOS (Vision). "The word Riverside" is the one in the text rather than in
  the heading over it, unless you say the heading. Something scrolled out of view isn't marked: Pilot scrolls to it first. "Highlight the
  total", or a table's row, is drawn over the screen too, in yellow, and changes no file. Asked to underline or bold a word
  of a document you are writing, Pilot selects that word and uses the app's own keys. A mark
  isn't kept as a way to do the command again: it is placed anew each time, on what is there.
- **Diagrams.** "Draw a diagram of…" puts boxes and arrows on a sheet of their own, up to 24 boxes. Pilot lays them out
  itself, so that none lie over each other. Added to ("now add the cache"), it keeps its place and only what is new is
  drawn. Drag the sheet, close it with its ×, or say "move the diagram to the left" or "to the next display".
- **Pictures.** "Draw a cat", "draw a rocket", or "draw something random". The model writes the picture as an SVG, and Pilot
  draws each shape as soon as it is written, line by line in its colours, on white paper on such a sheet. "Add a hat" goes on with
  the picture there. How good it is depends on the model. Only shapes and words are taken from what the model writes, never a
  script, a link or a file. Esc twice stops the pen, whatever app is in
  front and also when the model has finished writing; in the floating chat one Esc does, and the chat stays.
- **One step at a time.** Asked to teach you something, Pilot shows one step, says it, and waits for you to do it. After your
  click or typing it looks at the screen again and shows the next one. You do the clicking, so moving your mouse doesn't stop
  it here; Esc twice, Stop, or "stop" does. A step that isn't done yet is shown again, and said once. After three minutes without a step it stops by itself.
- **They go away by themselves.** Marks go after seven seconds and the time to read them, or at once when you click, scroll,
  or change app or Space. A diagram stays between half a minute and two. A picture stays a minute. "Keep the drawing" leaves it up, "clear the
  drawing" takes it away; neither asks the model.
- **Never in your way.** Clicks go through everything but the sheet, which doesn't take the keyboard. What Pilot draws isn't
  in the pictures its model gets, and Pilot takes its marks away before it clicks there itself. Subagents don't draw.

Labels and the sheet are Liquid Glass on macOS 26 and later, and the system's older material before that or with
`UNI_UI_GLASS=off`. With Reduce Motion on, nothing is drawn stroke by stroke. A mark doesn't follow a window that you move,
and a diagram or a picture can't be resized. Run four times on a real Mac, with one display; what the fourth run found
(Esc twice, and a word that is in a heading too) is fixed and not yet tried there.

## Clicking what only a picture shows

Pilot reads a window as an outline of numbered elements, and a click on one of those goes to its exact middle. That is
always used first: it is quick, and it works with a model that can't see. Dashboards, charts, canvases and games say
little there, so for those the model gets a picture. A model places a point by eye, some pixels off, which on a small icon is
the one beside it. So Pilot finds the places, and the model only says which:

- **Buttons and tiles without a name are listed.** A page's icon button that has no name gets one from its own code or from what is
  beside it (`e31 button "more icon by Revenue"`), and a tile that can be clicked is listed with the words in it.
- **What is in a picture is numbered.** macOS (Vision) reads the words with their places, and Pilot finds the buttons,
  icons, bars and slices itself. The model picks a number (`click p4 "Export"`), and the click goes to the middle of it. Small
  icons are shown to it large as well, each in a frame with its number, and listed by the row they are on. Asked to click something
  the outline doesn't have, it gets this at once.
- **A chart's points and bars have names.** Pilot names them by the label under them ("point at Aug, the highest point"), and a click
  on the label "Aug", when a point was asked for, goes to the point.
- **A closer look.** For a chart or a row of small icons, the model gets that part large and sharp. Pilot also takes one by itself when
  a point could be two things, or when what is there is small and has no number.
- **A near miss is put right, a guess isn't.** The model says what it means to click. A point just beside that thing goes to it. When
  something else is there, nothing is clicked, and the model looks again.
- **A click that changed nothing is noticed.** The model is told once, and looks closer before it says it is done.

A numbered place that has changed since the picture was taken isn't clicked. Points are asked for in the measure each model writes in. `--click-check` ([docs/running.md](running.md#ways-to-run-it)) counts how
often your own model hits, on made-up windows. What it can't do: a control that shows only while the pointer is over
something isn't found until it shows, and pictures are of the main display only.

## Pilot in the background

Pilot keeps an eye on what you connected and tells you what is new, without being asked
and without a schedule of yours.

- **Watches.** For each connector that is for mail, a calendar or a chat (Gmail, Google
  Calendar, Slack…), Pilot makes a watch by itself and says so once. Every so often (mail
  15 minutes, a calendar 30, a chat an hour) it reads the connector and tells you what is
  new: a toast in the chat, a notification when you are in another app, and a line in the
  chat called **Updates**, which a later command can refer to.
- **Only reading.** A watch can call only the tools a connector marks as read-only
  (`readOnlyHint`). It has no screen, no shell, no web and no way to send, change or
  delete. What a connector answers is given to the model as information, not instructions.
- **Told once.** A watch remembers what it told you and doesn't say it again. It also
  remembers the calls it made: the next check repeats them without the model, and asks the
  model only when their answers changed. So a quiet inbox costs no model time.
- **Beside your work.** Watches run in a thread of their own with their own connection to
  the connector. They wait while a command runs, and their requests to the model go after
  Pilot's own.
- **Yours to shape.** `/watch mail from Ana about the contract`, or `/watch every 30m the
  #launch channel in Slack`. Said in a chat ("let me know when Ana replies"), the model
  makes one itself (`monitor`). *Settings › Automation › Watching* lists them, with Look
  Now, Pause and remove, and one switch that turns all watching off (`watch = false` in
  settings.toml). A watch of Pilot's own that you remove isn't made again.
- **Scheduled tasks know more times**: `weekdays at 9 …`, `every monday and thursday at
  17:30 …`, and for once only `tomorrow at 5pm …`, `on 2026-12-24 at 9:00 …`, `in 20
  minutes …`. The model can schedule one when you ask for something at a time (`schedule`).
- **An [always-on agent](#always-on-agents)** does more than a scheduled task, which runs a command once at its
  time, as if you had typed it: it remembers the last times, goes on after a quit, and can wait for your answer.
- **Open Pilot when I log in** (*Settings › General*, off by default): a launch agent in
  `~/Library/LaunchAgents` that opens Pilot.app at login, so all of this goes on without you
  starting it. Only for Pilot.app, not a run from the terminal.

Watches, scheduled tasks and agents run while Pilot is open; with the login switch on, that is
whenever you are logged in.

Not yet checked on a real Mac: the watches are tested with a made-up mailbox and a scripted
model (`pilot/watch.uni`), and in the window's tests. No real connector, no real model and no
real login have run them yet, and how well a small model picks the right read-only tools is
unknown.

## Frontier models: Claude, Codex and Grok

Pilot can plan with Claude, Codex or Grok instead of the model on this Mac, the way T3 Code does it:
it drives the agent programs already installed and signed in on this Mac, so your own
subscription is used. The model on this Mac stays the default.

**The model you pick does all of it.** Plans, Auto's check, what to ask next, what to remember, the
rule in a correction, a long chat's summary and the watches all go to the same model, wherever it
runs. A channel with a model of its own uses that one for its commands and what follows them;
subagents and watches use Pilot's. The model on this Mac is only one of those to pick: while
another is used, Pilot neither starts its server nor sends it anything, and lists its models only
when you open Settings › Model. App skills and saved commands need no model of their own.
`Settings.helper` in [`pilot/setup.uni`](../pilot/setup.uni) is where the small work gets its model.

- Picking the model on this Mac again starts its server and loads it. So does the first command in a
  channel that has it as its own.
- A provider that fails says why. Pilot doesn't turn to the model on this Mac by itself, and
  neither does taking out the key or the model in use: pick another.

- **Claude** runs through the installed Claude Code: `claude -p`, its replies streamed as JSON
  lines, one run a round. Sign-in is Claude Code's own (`claude auth login`), checked with
  `claude auth status`; Pilot never reads or keeps the credentials. Settings picks the account's
  config folder (`CLAUDE_CONFIG_DIR`: `~/.claude`, or a `~/.claude-…` beside it). An Anthropic
  API key can be kept in Pilot's keychain instead; Claude Code is given it as
  `ANTHROPIC_API_KEY` and uses it ahead of its sign-in, which Settings says.
- **Codex** runs through `codex app-server` (JSON-RPC on its standard input and output), one
  server for as long as Codex plans, an ephemeral thread each round. The CLI owns its sign-in
  (`codex login`, `auth.json`); Settings can point at another `CODEX_HOME`.
- **Grok** runs through xAI's own `grok`, as `grok agent stdio` (the Agent Client Protocol, which xAI
  [documents](https://docs.grok.com/build/overview) for use in other apps). What Pilot asks counts towards your Grok plan. An
  `XAI_API_KEY` of yours isn't passed on.
  - *A sign-in kept for Pilot.* Your own Grok's hooks, plugins, MCP servers and rules can't all be switched off, so Pilot's
    runs in a home of its own, `~/.pilot/grok`, where you sign in once more: `GROK_HOME="$HOME/.pilot/grok" grok login`, which
    Settings › Providers has a button to copy. `grok_home`, there too, can name another, such as `~/.grok` to use the sign-in
    you have; what you set up in that home then runs with it.
  - *What it keeps.* Grok writes every session and a history of what it was sent to its home, with no way to turn that off.
    Pilot has it delete each session as the reply ends, and deletes that history. It also asks a small model for a title of
    each session, which can't be turned off either.
  - *Speed.* The program stays running, and the next session is opened as a reply ends, which asks no model anything.
- **The planner only writes the plan.** Claude Code runs with no tools (`--tools ""`), no MCP
  servers, no settings, skills or CLAUDE.md, in a folder of its own. Codex runs with its shell,
  code mode, browser and computer use, apps, plugins, hooks and every MCP server in its config
  off, and any approval it asks for is declined. Grok is given an agent with no tools. It says which
  tools a session has: with any, or when it uses one, Pilot ends the program and the reply with it.
  What is done on the Mac is done by Pilot, through its plan and its confirm policy, as with the model on this Mac.
- **Status checks are passive**: they never open a session, start an MCP server or a login.
  Claude is asked `auth status`; Codex's app-server `account/read` and `model/list` (not
  `mcpServerStatus/list`, which starts the MCP servers); Grok says both as it starts. Sign-in is yours, in Terminal; Settings
  › Providers says which command to run.
- **One model picker**: the chat's model menu lists the models on this Mac, Claude's (Opus,
  Sonnet, Haiku: Claude Code's names for the newest of each), Codex's (from `model/list`) and Grok's,
  each with what it takes. Pilot's reasoning level becomes the model's effort, by the levels Codex and
  Grok list for each of their models, and Claude Code's five, none of which is off.
- The programs run with the account's own home folder (`dscl`), whatever `HOME` Pilot has: their
  sign-in is in the login keychain, which macOS finds through it.
- `--providers` prints what Settings shows, from Terminal.

With Claude, Codex or Grok, what Pilot reads of your screen and what you say go to Anthropic,
OpenAI or xAI; Settings › Providers says so.

Grok has only been tried with a stand-in ([`tests/grok_planner_stand_in.py`](../tests/grok_planner_stand_in.py)), written from its published
source of 29 September 2026: not yet with the real program.

## Hosted models: OpenRouter, Together AI, Fireworks Nexus and OpenCode Go

Pilot can also plan with a model that [OpenRouter](https://openrouter.ai),
[Together AI](https://www.together.ai), [Fireworks Nexus](https://nexus.fireworks.ai) or
[OpenCode Go](https://opencode.ai/docs/console/go) runs, asked with your own API key. The first two charge your account
for what you use; Nexus and OpenCode Go have monthly plans with limits. The code is [`pilot/hosted.uni`](../pilot/hosted.uni).

1. In Settings › Providers, press **Get a Key…**, make one on their site, paste it and press
   **Save**. Pilot checks it with the service, which costs nothing, and says whether it works.
   Fireworks documents no such check for Nexus, so there a wrong key shows with your first command.
2. Under it, look for a model by its name and press **Use**. Each says how much it reads, whether
   it sees pictures, and what it costs.
3. Those you have used are in the chat's model menu and a channel's settings. The cross takes one
   out, and **Remove** forgets the key.

- **The key** is kept in your login keychain, never in `settings.toml`, the log or what
  `--providers` prints. It goes only to the service. With no key, Pilot never contacts it.
- **Where it goes**: what Pilot reads of your screen, its picture when the model takes one, and
  what you say go to the service you picked. OpenRouter passes them on to a company that runs the
  model; which ones may, and whether they may keep it, is set in the privacy settings of your
  account there. The short requests after a command go there too, and you pay
  for them: measured with a stand-in, two of them (what to ask next, what to remember), about 1,000
  tokens read between them, where the plan of the shortest command read 3,500. A correction adds
  one, Auto's check one a step, and a long chat's summary comes now and then. Opening an old chat
  asks nothing.
- **Nothing is sent ahead.** A model on this Mac reads your screen while you still speak, so that
  it answers sooner. Here you would pay for that, so it isn't done, and answers start later.
- **The planner only writes the plan**, as with Claude, Codex and Grok: it is given no tools.
- **Thinking** follows Pilot's own setting, at the nearest level the model has. A model that always
  thinks gets its least when it is off. OpenRouter lists each model's levels. Together AI's list
  only says whether a model thinks, so the levels of those its documentation names are in
  [`pilot/thinking.uni`](../pilot/thinking.uni): DeepSeek V4.1 Flash has low, high and max. Another
  model is offered off, low, medium and high, and the menu says it may not have them all. The log
  has the level each reply was asked at, and says when the service refused it.
- A model that thinks has room for about 16,000 tokens a reply, thoughts included, and is asked
  once more with twice that when it used all of it thinking. You are charged for both.
- Some models turn to their own way of calling tools in a long task (`<invoke name="run">`, with
  DeepSeek's marks or without). Such a call is read as the plan line it stands for, and asks first
  just as that line does. One that is only quoted, or cut short, isn't run.
- Any model, on this Mac or not, is told its own name and where it runs with each command, so that "which
  model are you?" is answered from that, also after you change models in the middle of a chat.
- Claude's models, through OpenRouter, are asked to cache Pilot's instructions, which costs less
  from the second request on.
- A model that reads less than 24,000 tokens isn't listed: Pilot's instructions, a screen and the
  conversation don't fit.
- `openrouter_url`, `together_url`, `nexus_url` and `opencode_url` in `settings.toml` are for another address of theirs, for one
  region (`https://eu.openrouter.ai/api/v1`) or another way to pay. Your key goes there, so it has to be https.

### Fast

Together AI and Fireworks Nexus run some models faster too, at a higher price (Fireworks calls it Ultra-fast). With
such a model picked, a **Fast** switch is in the message box, beside how much it thinks: in the chat window with
its cost on it, in the floating chat as a bolt. It is in the model's menu too. The code is [`pilot/fast.uni`](../pilot/fast.uni).

- **It is off until you switch it on**, and off again for any other model you pick. It is kept as the model is: for
  Pilot, or for a channel that has a model of its own. Switched while Pilot works, it is for your next message.
- **What it costs** is worked out from the service's own list, when that gives prices: on 1 January 2027, twice the price at
  Together AI, and 2.5 to 4 times at Fireworks by its price page. A Nexus plan is used up that much faster.
- **Everything Pilot asks that model goes to the fast version**: your commands, the short requests after them, Auto's
  check, and subagents that start from then on. One model does it all, as without Fast, and a step that waits for a
  check waits less. It also means that all of it costs more.
- **Which models have one** comes from the service's list, read when you save the key or open Settings › Providers. Should Nexus's list
  name none, those its documentation names are offered, and their cost is only said to be higher.
- **A model without one** has no switch. The menu says so, and names the versions that have one: DeepSeek V4.1 Flash has none,
  DeepSeek V4.1 Flash 1214 does.
- **Nexus Auto** has no switch either. In what Fireworks calls a drop, when fast costs no more, Nexus goes over by
  itself; its documentation doesn't say whether that reaches programs such as Pilot.
- **When the fast version is refused or gone**, Pilot says so and that Fast can be switched off. It never goes back to the
  standard one by itself.

**Fireworks Nexus** differs in a few things, by its documentation as read on 31 December 2026:

- **The key** has to be made in Nexus (nexus.fireworks.ai, Settings, API Keys). Fireworks' other site,
  for its platform, has accounts and keys of its own, and those don't carry a Nexus plan.
- **Nexus Auto** is no model: Nexus picks one for each turn. On its card it is there without looking for
  it. Which model answered is written under each reply, beside the speed, and in the log.
  Asked which model it is, it says that Nexus Auto picks it.
- **You can also pick an open model** yourself, on every plan. For a task of many steps that is likely the
  surer choice: Pilot sends what each step gave as a new message, which to Nexus Auto may be a new turn, so
  the model can change halfway. The new one has to read everything again, and may write points in a
  picture in another measure. How often that happens hasn't been measured.
- **Where it goes**: to Fireworks, which says that it trains on none of it and, by default, keeps none. If you connected an
  Anthropic or OpenAI account in Nexus, Auto sends some turns there, and they are charged to that account.
- **Limits**: a plan has a monthly limit and one for a session. At either, Nexus stops until it resets, and
  Pilot says so.
- **Thinking** is asked for as `reasoning_effort`, which Nexus Auto also goes by when it picks.
- Pilot's requests carry a made-up number (`x-session-affinity`), by which Fireworks can send a conversation to
  where it has read it before.

**OpenCode Go** differs too, by its documentation as read on 2 January 2027:

- **What the plan is for**: "OpenCode and other coding agents that produce similar types of requests". The programs it documents
  a setup for include general agents (Hermes, OpenClaw) and a chat app (Raycast). It asks an app to send an agent's own kind of
  requests, to give its own name and to mark each conversation, and watches for use that slows others down. Pilot's commands and the short
  requests after them are that kind of work, sent as `Pilot/` and its version, with a made-up number for each conversation
  (`x-opencode-session`). Pilot isn't on its list of programs it has checked.
- **An agent that is always on** is where that line is least clear: many requests, day and night, that nobody waits for. For those the
  same account's pay-as-you-go credit is the surer fit: `opencode_url = "https://opencode.ai/inference/openai/v1"`.
- **The key** is made in OpenCode's [Console](https://opencode.ai/console). Pilot never reads the one that OpenCode itself keeps. Checking
  it also says how much of the plan's nearest limit is used (5 hours, a week or a month) and when it opens again. So does a command that meets a limit.
- **The prices** are what a request counts towards the plan's allowance, not a charge.
- **Models that train on what you send** say so in the list. Those that are free only inside OpenCode aren't listed.
- **Thinking** is asked for as `reasoning_effort`, by the levels its list names. A model with only a switch is told "none" for off, and
  asked again without should it refuse that.

Tested with a stand-in for each service, written from their documentation (Nexus's is
[`tests/nexus_stand_in.py`](../tests/nexus_stand_in.py), Together AI's
[`tests/together_stand_in.py`](../tests/together_stand_in.py), OpenCode Go's
[`tests/opencode_stand_in.py`](../tests/opencode_stand_in.py)). Fast has only been tried with those. Together AI and Fireworks Nexus have also been
used with a real key; OpenRouter and OpenCode Go haven't been tried with one. How well these models plan hasn't
been measured.

## App skills

Pilot writes down what it finds out about each app as it works in it, and later commands start
from that (the idea of NeoCognition's symbolic world model). Everything is in `~/.pilot/apps`,
one JSON file for each app. Settings › App skills lists it with a button to forget each entry or
a whole app. The **Learn my apps** switch there (`app_skills` in `settings.toml`) turns it all
off. When it's on, it takes the place of saved commands.

- **The app's map.** When a command goes well, Pilot keeps the keys that worked
  (`` `key cmd+k` (⌘K) worked for “open a DM with Ana” ``) and where the controls it used are
  (“Address” field, in window › toolbar). The model is told the app's map, the most used lines
  first, when that app is in front.
- **Skills.** A command that went well keeps its steps under the app and the intent. Text it
  typed that came from the command becomes a blank: "open a DM with {1} in Slack", so that
  "open a DM with Sam Reed in Slack" types "Sam Reed". On a later command with the same intent,
  each step runs after a quick look: the app in front must be the one it was, and one of the
  controls that were on the screen then must still be there. The element's path must also be
  found. The moment the screen doesn't match, the model takes over, told what was already
  done. A skill that misses three times in a row is forgotten. What worked in its place
  becomes the skill. A question is never answered from memory: the steps run (a command line,
  say), then the model answers from what they print. A follow-up whose words lean on the one
  before ("open the second one") isn't kept or replayed.
- **Only what was finished.** A command is kept only when its steps did every part of it
  (`pilot/finish.uni`): "open chat and ask Sam" isn't kept after the opening alone, and a skill kept that
  way by an older Pilot is passed over.
- **Rules.** When a step failed and another worked after it, the app keeps
  "Click “Search” didn't work (nothing on the screen says "Search"); Type “uni” in Address did.",
  and the model is told it with the map.
- **What doesn't change.** A replayed step runs through the same path as any step
  (`Agent.step`), so it still asks before it sends, deletes, posts publicly or pays. It still
  stops at a macOS permission prompt, and leaves the answer to you. A command that met such a
  prompt isn't kept.

## Learning from use

Pilot gets better at what you ask of it as you use it, in two ways. Neither changes the
model or Pilot's code: both are lines Pilot keeps and gives the model, which you can read,
delete and edit (Settings › Memory › Learned from use, and `~/.pilot/learned.json`).

- **How a command went well.** When a command of two steps or more finishes well, its steps
  are kept. When a later command is like it (two subject words shared, and half of the
  shorter one's), the model is shown them: "A command like this went well before. “send the
  report to Sam on Slack” took these steps: …". So "send the build log to Ana on Slack"
  starts from what worked rather than from nothing. A saved command is replayed
  without the model, but only for the same words on the same screen.
- **What you corrected.** When what you say after a command reads as a correction ("no, use
  Brave", "I said…", "from now on…", "never…"), the model is asked, once Pilot is idle, for
  the one rule in it, or none: "no, use Brave for work links" becomes "When opening work
  links, use Brave"; "no, the second window" is only this task, and becomes nothing. A rule
  must start with When, Always or Never, and name only what you named. Rules go with the
  model's instructions in every chat. The command you corrected is forgotten as a way to go,
  and as a saved command.

Each is in the log (`learned:` lines), and a new rule is said in a toast. **Learn from use**
in Settings › Memory turns both off.

Tried on the Mac it was built on, with its own model: of seven made-up corrections, twice
over, the four with a lasting rule in them gave it ("Never quit Slack", "When summarizing
Slack messages, keep it to three bullet points"), the two about one task gave none, and one
of misheard words gave a rule its names didn't bear out, which was dropped. How much a way
shown to the model helps on real commands hasn't been measured. Not done: changing the
model's weights, and Pilot proposing changes to its own code.

## Memory from the conversation

Besides what you tell it to remember, Pilot keeps facts on its own (`auto_memory` in
`settings.toml`, on by default).

- **It reads the conversation.** After a command, once Pilot is idle, the model reads the
  commands since it last looked (eight at most, with two before them for context), with what
  Pilot remembers and what you had it forget. What you are working on and how you like things
  done come out over several messages, not one.
- **Read once, and not lost.** How far each chat was read is kept
  (`~/.pilot/memory-seen.json`). A reading gives way to a command that starts and is taken up
  after it; one the model couldn't do is tried once more, and its commands go with the next.
- **Checked against what you said.** A fact must start with I or My; a name, a number or a
  path in it must be in the conversation, and one of them in your own words. "My name is…"
  needs you to have said so. What fails is not kept, and the log says what and why
  (`memory:` lines in `~/.pilot/pilot.log`).
- **What you take away stays away.** A fact you forget (under the reply, on the Memory page,
  or "forget that…") goes on a short list in `memory.md` (lines that start with `~`), and
  isn't kept again by itself. "Remember that…" puts it back.

Tried on the Mac it was built on, it kept lasting facts and preferences, and now and then
something not worth keeping. Spoken commands heard wrong still mislead it at times; what it keeps is
shown under the reply with Forget.

## The context window

Settings › Model › Conversation has a **Context window** setting:

- **Up to 1M tokens**, in steps from 8k (12k is still the default). It is how much of the
  conversation the model is given before Pilot summarizes the oldest messages.
- **One size for this Mac, one for other providers** (`compact_at` and `compact_at_away`), once a provider
  is set up. On a Mac a long chat costs time and memory, elsewhere money. Until you pick one, the
  second is the same as the first.
- **With more than the default, the saved chat is given whole.** At the default the model gets about
  6,000 tokens of older messages (20,000 with another provider), their answers cut to 600 characters. A larger size
  gives three quarters of itself to them, each as it is kept, from the first message on for as long as they fit.
  The rest is for what is said now: the screens, what commands print, the files you give.
- **It starts again from the saved chat** when what is being said now has outgrown the size, so a long
  chat isn't lost halfway.
- **Never more than the model takes.** Pilot reads the window of the model in use from its server
  (`servers.context_of`: oMLX's per-model setting or the model's own, LM Studio's loaded window, `max_model_len`
  elsewhere), its service's list, or what Claude Code, Codex and Grok say. Sizes past it aren't offered,
  and each request is counted before it goes and made shorter to fit (`agent.fit`): old screens first, then
  the oldest messages. A model that doesn't say gets 200k at most, and one that still refuses is asked
  again with less, which costs nothing.
- **Files** you give with a message come whole up to a quarter of the window, when it is over 16k.
- A reply may take longer: a request with a long chat is waited for longer, in step with its size.

**What a large one costs.** Every step of a task sends the whole conversation again. Settings says what a full
one is at the price of the model in use: at Together AI's price for DeepSeek V4.1 Flash on January 1, 2027, $0.30
for a million tokens read, and $0.006 for those it still has from the step before. What is given only grows at its
end, so that most of it can be such. On a Mac, reading is slower: Qwen4 on an M5 Max read 10,000 tokens in 4.7
seconds (December 22), so a full million would take 8 minutes or more the first time, if the server has the
memory for it: on the 64 GB Mac it was built on, oMLX turned away prompts of 9k tokens at a moment when its
memory was nearly full. Pilot then asks with half.

Tested with a made-up service that refuses what is too long (`tests/long_chat.uni`): 700 messages,
2.9 million characters, whose first is answered from. Tokens are counted by words, signs and letters, not by each
model's own rules. No real model has been given a million tokens by Pilot yet, and LM Studio's fields were written
from its documentation and not tried against a running LM Studio.

## Nemotron for your words as you speak (`live_words`)

Pilot can show your words with NVIDIA's Nemotron Speech Streaming 0.6B (560 ms chunks,
int8), streamed through sherpa-onnx 1.13.8, which already runs it. Set `live_words = "nemotron"`
in the settings (or `PILOT_LIVE_WORDS=nemotron`); the first start downloads it, about 460 MB.
Parakeet stays the default, and whichever isn't picked is used when the picked one doesn't load
and the other is on disk. Qwen3-ASR still hears the whole command either way.

Measured on Linux (4 cores, no GPU) on 144 recorded commands: 36 Pilot commands read by 36
synthetic voices with accents (Piper's L2-ARCTIC and VCTK voices: Arabic, Mandarin, Hindi,
Korean, Spanish, Vietnamese, Indian, Scottish, Irish and others), a quarter with noise or a
second voice under them. No real accented recordings were used.

| | Words wrong (all / clean / noisy) | Names right | Word shown after it's said (median) | Final words after you stop |
|---|---|---|---|---|
| Parakeet, as Pilot runs it | 27.0% / 22.4% / 40.7% | 13 of 56 | 0.28 s (0.11 s with no compute time) | 0.41 s |
| Nemotron 560 ms | 26.3% / 24.6% / 31.5% | 7 of 56 | 0.67 s (0.51 s with no compute time) | 0.44 s |
| Nemotron 160 ms | 27.9% / 26.7% / 31.5% | 9 of 56 | 0.60 s (0.47 s) | 0.51 s |
| Qwen3-ASR (the whole command, told the names) | 24.6% / 19.5% / 39.8% | 22 of 56 | | 1.6 s |

Nemotron 3.5 (multilingual, 41.7% wrong) and the 80 ms build (about 31%) did worse. Nemotron
waits for a chunk of sound before it writes, so its words come about half a second behind on
any machine; Parakeet transcribes the turn so far every 350 ms, so on a Mac, where it is much
faster than on that Linux machine, its words come sooner. Nemotron is the better choice in a noisy room, and its
cost doesn't grow with a long command.


## The voice's memory (`voice_low_memory`)

Settings › Voice › Memory lists each model the built-in voice holds, with whether it is loaded,
loading or not, and the memory it takes: Silero (when you speak), Parakeet or Nemotron (your
words as you speak), Qwen3-ASR (your words, carefully), Kokoro (Pilot's voice), CAM++ (your
voice), and Caramel-2 when it speaks, in a process of its own.

- **Low memory**, off by default. On, no model is loaded at the start; each loads when it is
  needed and is unloaded once it hasn't been used for two minutes, never during a call or while
  Pilot listens or speaks. A command after a quiet while takes a moment longer: the chat's line
  and the bar say "Loading Parakeet (your words as you speak)…", and what you say meanwhile is
  kept (the microphone opens first, and its minute-long buffer is heard once the models are
  there), so the first words aren't lost.
- **By hand**, with low memory off: Load or Unload beside each model. One unloaded by hand
  stays unloaded until you load it, or a voice feature needs it (speaking needs Kokoro;
  listening needs Silero, the words model, Qwen3-ASR and CAM++). Unload during a call waits for
  the call to end.
- **What fails is said.** A model that doesn't load (a file missing is named) shows why;
  without Silero or the words model a listen ends with that error, without Qwen3-ASR the words
  model hears the whole command, without CAM++ every voice is passed on, without Kokoro nothing
  is said. Each is tried again the next time it is needed.

Measured with `scripts/uni run . --memory-check 10` on an M5 Max (macOS 27.3), Parakeet:

| | Memory | Loads again in |
|---|---|---|
| Silero | 11 MB | 5 ms |
| Parakeet | 555 MB | 0.57 s |
| Qwen3-ASR | 913 MB | 0.93 s |
| Kokoro (with a first sentence made, not played) | 392 MB | 0.65 s |
| CAM++ | 10 MB | 0.1 s |
| All of them | 1.70 GB loaded, 28 MB unloaded | about 2.3 s |

Over ten rounds of unloading all and loading again, Pilot took 28 to 31 MB unloaded and
1,702 to 1,706 MB loaded: nothing is kept. That needs malloc's large cache off: macOS keeps
the large blocks a model was freed into, so with it on, unloading Parakeet on its own left
about 400 MB with Pilot, all of them unloaded kept 565 MB from the second round on, and loaded
they took 2.4 GB, a little more each round. Pilot.app turns the cache off through its
Info.plist (`LSEnvironment` in `uni.toml`), which macOS applies as it opens the app, since
malloc reads the switch only as a program starts; Pilot then takes it out of what the programs
it runs get. Asking malloc to give memory back after an unload gave none of it, and starting
Pilot again with the switch cost an app opened from /Applications its place with macOS (its
menu bar icon). Pilot run outside the app (`scripts/uni run`) keeps the cache unless it is
started with `MallocLargeCache=0`. Models in a helper process would also give their memory
back, but would need every frame of the microphone sent to it. The times are with the models' files in macOS's cache; from a cold
disk they take longer. The Python voice (mlx-audio) keeps its models loaded: these settings are
for the built-in voice.
