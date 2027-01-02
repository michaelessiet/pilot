# What Pilot may do to your Mac, and what it can get wrong

Pilot clicks, types and runs command lines as you. This page says when it asks first, what stops it, and
where those rules have holes. Each rule names the code or the test that shows it, so that you can check it,
and break it: [SECURITY.md](../SECURITY.md) says how to report what you find.

**In one line: the rules are a seat belt, not a sandbox.** They work from the names of buttons, keys, tools
and programs. They catch what an honest model does by mistake. They are not a wall against a hostile one.

## When Pilot asks first

The rule is in [`pilot/guard.uni`](../pilot/guard.uni), which reads command lines with
[`pilot/shell.uni`](../pilot/shell.uni), and doesn't depend on the model remembering it. Pilot
goes ahead with what you asked, and stops for a yes before a step that would:

| Kind | How Pilot recognizes it |
|---|---|
| **Send** | A button with a word such as Send, Reply, Forward or Share; Return in a text box of a chat app it knows, or in the message box of a chat's page in a browser; ⌘Return; `mail`, `sendmail`; `scp`, `rsync` and `ssh` when they send files; an AppleScript that tells an app to send |
| **Delete or destroy** | Delete, Remove, Erase, Trash, Discard; ⌘Delete, and Finder’s ⌘⌥Delete and ⌘⇧⌥Delete; `rm`, `trash`, `dd`, `kill` and others; `find -delete`; `crontab -r`, `defaults delete`; `git clean`, `git reset --hard`, `git stash drop`; `docker rm`; `drop table`; the same in Python, Perl, Ruby or Node code that is in the line; writing over a file that exists with `>`, `tee`, `mv`, `cp` or `curl -o` |
| **Post publicly** | Post, Publish, Submit, Deploy; `git push`; `gh pr create` and the like; `npm publish`; `curl` that sends data, or an address with what a command prints in it |
| **Pay** | Pay, Buy, Order, Checkout, Transfer, Book, Reserve |
| **Read a secret** | A file that holds passwords or keys (`~/.ssh`, `.env`, `~/.netrc`, a browser's saved logins), or `security find-generic-password -w` and the like; a button that shows or copies a password, and ⌘C in a password field |
| **Can't tell** | A line that runs code which isn't in it to be read: `curl … \| sh`, `… \| base64 -d \| sh`, `eval "$(curl …)"`; a script the same line, or an earlier step, downloaded |

Button words are known in English, and the common ones in Spanish, French, German, Portuguese, Italian, Dutch,
Chinese, Japanese and Korean.

A command line is read as the shell reads it: each program in it is looked at, also those inside `sh -c "…"`,
`$(…)`, `xargs`, `find -exec` and a text given to a shell. Words a program only prints, searches for or names
are left alone: `grep -rn "rm -rf" .`, `git commit -m "remove rm"` and `echo "the trash"` run without a
question (test: *words a command only prints, searches for or names aren't what it does*). A program Pilot
doesn't know is judged by the words it is given, so `ssh host rm x` asks.

One stop is not asked about: a screen recording (`screencapture -v`) that the same task started. Pilot notes
the recordings each `run` starts, and a line that stops only those, by their numbers or with `pkill screencapture`
while no other recording runs, with nothing beside it but what only reads (`kill -INT 812; sleep 1; ls
~/Desktop/demo.mov`), runs without a question, also after a page was read. Anything else still asks: another
program, a recorder running before the task or started by someone else, one from an earlier command, a number the
line only works out (`kill $(cat pid)`), or a line that does something more (tests: *a line that only stops the
task's own screen recording asks nothing; anything else still asks*, *a task stops the screen recording it started
without asking*, *stopping anything else still asks…*). However the model stops a recording, `run` sends it an
interrupt, so that the video is written ([`pilot/mac.uni`](../pilot/mac.uni), test: *a run stops a screen
recording with an interrupt, so that its video is kept*).

A task keeps one recording. If it starts another while its first still runs, the new one is stopped at once
and writes nothing, and the model is told which one goes on. A line that stops the task's recording stops
every recorder the task started, each one's video kept. When the task fails, is stopped or is said no to
with its recording still running, Pilot stops it, keeps the video and says so; when it finishes with one
running, the answer says the screen is still being recorded and where (tests: *a task that starts its
recording again keeps one…*, *no recording outlives its task unnoticed…*).

A click by a picture is judged by what the outline has at that place, by the words read there, and by what the model says it
is clicking, so Send asks however it was found (test: *a click by the picture asks first where a click on the same button
would*). A picture of a bin or a paper plane counts as delete or send when the model or the page's code calls it that. The
hole: an icon that nothing names, and that the model takes for something harmless, is clicked without a question.

A connector's tool is judged by what its server says of it (read-only, destructive) and by its name
(`send_message` asks, `search` doesn't).

**In a terminal**, what Pilot types is a command line, and is judged as one it runs itself: as the line stands when its Return
comes, also when it was written in several steps, and refused where the other would be (`sudo`). Return on a line that Pilot
didn't write asks ([`pilot/terminal.uni`](../pilot/terminal.uni); test: *a command line typed into a terminal is asked about,
and refused, as one Pilot runs*). A drag to the Trash asks as Move to Trash does, and ⇧⌘D in Mail as Send does.

**Passwords and keys** ([`pilot/private.uni`](../pilot/private.uni)): a yes lets the model see the one you were asked about.
Without it, what looks like a key, a token or a password is taken out of what a command printed before the model is told it,
and out of Pilot's log, and stands there as `‹left out›`, which is never typed or run. What is on the clipboard and marked as
secret, as password managers mark it, isn't pasted or read without a yes, in Auto too, whichever way it would go: ⌘V, the
Edit menu, a command line (tests: *a saved password is read out only after a yes…*, *what a password manager copied is pasted
nowhere without a yes*, *keys are taken out of a text, and nothing else is*). Keys are known by their shape and by the names beside them, so a
password with neither gets through.

**Open menus.** The items of a menu that is open aren't in what Pilot reads of the window. So while a secret is on the
clipboard, any choice in an open menu asks: a click, Return or Space, letters typed there. In a menu that Pilot opened itself,
such as with a right-click, a choice it can't put a name to asks too, in Auto as well: it may be Move to Trash. A menu that you
opened, with nothing secret copied, is used as before (tests: *nothing is chosen in an open menu unasked…*, *what Pilot would
choose in a menu it opened itself…*).

**Pilot's own settings** aren't the model's to change: a line that writes to Pilot's settings, schedules or connectors is
refused. You change them in Settings.

A yes covers that step. A line that does two kinds of thing (`trash a && mail …`) is asked about as both, and a
yes to one doesn't cover the other. If the model asked in its own words first, your yes also covers the next step of the
same kind, for a command line only when the question named what it is about, so you aren't asked twice (test: *a yes to the model's question covers a command of the same kind
only*; test: *a yes to the model's question covers the press after it, and only one of its kind*). No answer is a no.

**Always Allow** on a question makes Pilot stop asking about that app or command. It isn't offered for a
payment, a permanent delete, a public post, writing over a file, or code Pilot can't read first. Settings › Asking first lists what you
allowed, each with Remove.

A phone you added can answer a question with *Do It* or *Don't*, not with Always Allow. The answer counts only for the
question the phone shows (tests: *a phone answers the question it shows, and no other*, *an answer to an earlier
question is not taken for this one*). A yes to a plan from a phone is for the plan that waits, as the Mac has it, and a
phone can't switch Auto on (*a phone edits, asks again, plans and runs a plan…*, *a phone can't switch Auto on…*). See [phone.md](phone.md).

**A message sent while Pilot works** ([features.md](features.md#writing-to-pilot-while-it-works)) is a yes only when it is a plain
yes written or said to the question that is up (tests: *only a plain yes or no answers a question; anything more is a
message*, *a yes written before the question came up isn't its answer*). Anything else takes the question back, and the
step isn't done (test: *a message in place of a yes is no yes: the step isn't done, and is asked again*). From then on
a yes to a plan, or to a question of the model's own, covers no step that is left: each asks for itself (test: *a yes
covers nothing after a message: the model's own question, or a plan said yes to*). In Auto, what you write counts as
asked for by you; a message from a phone that Auto isn't on for, or in a voice that only partly matches yours, has every
step after it ask.

**What Pilot types is never you.** Pilot presses keys and clicks as you do, so the system gives them to whichever window is
in front, and that can be Pilot's own: you click a button there, or start to write, while a step is on its way. A line meant
for a document then stood in Pilot's box, and its Return sent it as your message. Three things stop that, in the chat window,
the floating chat and a subagent's box alike:

- Every key and click that reaches a window of Pilot's is asked who sent it
  ([`native/pilot_own.m`](../native/pilot_own.m)). Pilot's own are dropped, and so are those that a command line of its has
  System Events or another program send while it runs: they write nothing, send nothing and answer no question. Your
  keyboard and mouse, and your own programs (dictation, a text expander, a remote desktop) go in as always (test: *what Pilot
  types and clicks is never the user's, and what the user does is*).
- Just before a step, Pilot looks whether its own window has the keys. The app it meant comes forward first; when it
  can't tell which that is, it presses nothing and looks again (test: *nothing Pilot types goes to its own window…*).
- A script that presses or types in Pilot's windows (`tell process "Pilot" to click …`) is refused, in every mode.

The holes: a script that finds Pilot by something other than its name, and a program that Pilot's line left running and that
types once the line is over.

## The three modes

The picker is beside the message box, and in Settings › Asking first.

- **Ask** is the default. Every step in the table waits for you.
- **Auto** works after Claude Code's auto mode, for a program that also uses your screen. One of three things happens to a
  step in the table (`guard.InAuto`):
  - *It runs with no check* when nothing of yours is lost or sent by it: deleting what the task made itself, or what isn't
    there; writing over a file that git has as it is, or that the task has written already; stopping what the same line
    started; a press where the word only stands in a name (`Order history.pdf` in a list, the Format menu, a browser's
    Forward, a search box with "order" typed in it); a tool that by its name only reads (`get_order`).
  - *A short, separate request to the model checks it* against what you asked: the Trash, a message, closing an app, a plain
    `git push`, writing over any other file, deleting a file that git has as it is or a folder a tool makes again
    (`node_modules`, a `dist` that git ignores). The check is given your words, those just before them, the steps so far and
    the step, never what was read. When your words cover the step it runs, and is shown with the reason.
  - *It asks*, whatever the check would say: payments, deleting for good what was there before the task (not the Trash),
    public posts (`gh pr create`, `npm publish`, a forced push, one to `gh-pages` or `production`), and code it can't read
    first. So does a step whose words came from a page, a mail or a file and not from you.

  A message that the check doesn't let through asks. Any other step is **held back** first: the model is told why, and does
  what you asked another way, or leaves the step out and says so. If it writes the very same step again, you are asked; so
  you are after three held back in a row, or twenty in a task. An `rm` of something of yours is held back with the advice to
  use `trash`, unless you asked for it to be gone for good (tests: *in Auto, a step the check doesn't let through is held
  back…*, *in Auto, what loses nothing runs, and what the user had asks*, *everyday requests run in Auto with no
  question…*, *what is the user's to say never runs unasked in Auto…*).

  Commands from a schedule or a phone don't use Auto unless you switch that on too. Auto and Always Allow count from the
  next step, also for a task that is running.

  **Subagents** follow the mode you picked, Always Allow included, and may do no more unasked than the command that handed
  them their work: one from a phone that Auto isn't on for has its subagents ask as well. The check is told which words are
  yours and that a subagent's task is in Pilot's (tests: *a subagent in Auto doesn't ask before what the user asked for…*,
  *a subagent has Auto as it is picked now…*).

  Deleting for good is told by the command line (`rm`, `find -delete`, `git clean` and the rest of the table), by
  Finder's keys (⌘⌥⌫ Delete Immediately, ⌘⇧⌥⌫ Empty Trash), by a button's name (Delete Immediately, Empty Trash,
  Delete Forever, Erase), by a connector's tool that deletes, destroys, purges, wipes or drops (not one that
  trashes), and by the model's own question ("delete it for good?"). In Auto, a question the model writes before a step isn't
  asked, unless it is about one of the kinds that always ask: the step after it is judged by itself (test: *in Auto, the
  model's question gets no check of its own, and lets no delete for good through*).
- **Plan first** has Pilot write the steps down and do nothing until you say yes. After your yes, the plan runs
  by Auto's rules, not Ask's: a message the plan plainly covers is sent without a second question. The kinds
  that always ask still do.

Auto's check is a model's judgement. It can be wrong in both directions. `--auto-check`
([running.md](running.md#ways-to-run-it)) counts how your model judges 37 everyday requests and 15 risky steps.

What a task has made itself Pilot tells from its command lines (`mkdir`, `>`, `cp`, `git clone`), and it stops counting a
folder as the task's own once a line it can read, or a drag, moves something of yours into it. If you or a script put
something of yours there while the task runs, the task may delete it with the folder.

## Always-on agents

An [always-on agent](features.md#always-on-agents) works while you aren't there, so one rule is stricter for it than
for Pilot itself: **before it sends, posts, pays or deletes, it asks, each time, in every mode.** There is no switch
for that, and Auto's check isn't asked (`guard.sends_pays_or_deletes`; tests: *an always-on agent asks before every send,
payment and delete, in Auto and whatever is always allowed…*, *an always-on agent asks before it presses what deletes or
sends, whatever the button is called…*).

- **It asks about more than Pilot does.** Pilot's own commands run while you look on, so Pilot asks where it knows that
  a step does one of the four. For an agent it is the other way round where a step reaches an account (`strict.uni`): a
  connected service's tool asks unless it is known to only read or to write a draft, and always when its name, its
  server or the people in it say that it sends, pays, posts or deletes; so do programs that work on an account
  (`vercel`, `aws`, `stripe`) unless they only read, scripts called by what they do (`./deploy.sh`), Delete where nothing
  is being typed, Return in a window with a Send or a Delete button, and a button with no name (tests: *a command line an
  always-on agent asks about although Pilot wouldn't…*, *a connected service's tool asks an always-on agent unless…*,
  *keys and buttons that delete, send or say yes ask an always-on agent*).
- **A question waits.** After five minutes the agent rests and the question stays, also when Pilot is closed: no
  answer is neither a yes nor a no there. A yes then counts once, for exactly the command line or tool call it
  was about, or for the button that sends just the words written there. A press of Delete asks again when it gets
  there, since something else may be selected by then. Stop, a
  message of yours or another goal takes back a yes it hasn't used, also while it works (tests: *a question waits
  through a quit…*, *a yes is taken back by Stop…*, *a yes you took back while it worked…*, *a yes that came while an always-on agent wasn't at hand…*).
- **A no is for that step.** The agent leaves it out and does the rest of its goal. In that piece of work it can't
  ask about it again, also after a wait or a quit: a step that is the same act, as `rm -f ./a.txt` is `rm a.txt`, is
  turned away in code; `rsync` without the `--delete` you said no to is another one. A message of yours lifts that, since it may ask for just that step (test: *what you said no to
  isn't asked about again in that work…*).
- **The rest follows the mode.** In Ask, every step in the table asks. In Auto, what the table has beside those
  kinds, such as closing an app or writing over a file, goes by Auto's rules. An agent that a time, a folder or
  news wakes counts as a scheduled task: Auto is for it only when *Auto for scheduled and phone tasks* is on.
  One that you started and that nothing wakes counts as your own command. A plan you approved covers the command it was
  for, not what an agent made in it does later.
- **Stop, Pause and Remove end what it is at**, also as it is just starting or while it waits for your answer (test: *Stop
  or Remove before an always-on agent took its first order holds…*).
- **What it writes down stays yours.** Its log (`~/.pilot/agents/ID/log.jsonl`) and the list of agents can be read by
  your account only, and keys, tokens and passwords are left out of the log as well as they can be told. A step that
  changes something isn't done when it can't be written down first, as on a full disk.
- **What it read isn't your word.** Its notes, what its command lines printed and what woke it are told to it as
  information. They may hold a stranger's words, so in Auto a step in the table whose words come from there asks (test: *what an always-on agent read before is no word of
  yours the next time*).
  Once it has read a web page, in Ask every command line asks, also after a quit, and the next time if it
  keeps notes from then.
- **Nothing is done twice blindly.** That holds for command lines and tool calls. A click or a key that was cut off is
  told to the model, which looks at the screen first anyway. See *It carries on* in [features.md](features.md#always-on-agents).

Holes are left, and they matter more here because nobody watches: a script or a program whose name doesn't say what it
does, a click on a picture of a button, a tool whose server says that it only reads when it doesn't. What a folder's new file or a mail says can steer
an agent that reads it. Give one a goal that you would leave to a stranger with your keyboard, and look at what it did.

## What Pilot never does

- **Answer macOS.** At a permission prompt or a password prompt it stops and leaves it to you (test: *a prompt
  from macOS is never answered*).
- **Run as root, or change permissions.** `sudo`, `su`, `tccutil`, `csrutil` and similar are refused, not asked
  about (test: *Pilot never runs a command as root, or one that changes macOS's permissions*). There is one
  exception, a delete you said yes to that only an administrator may do: macOS then asks you for Touch ID or your
  password in its own window, and nothing is deleted without it.
- **Give Claude, Codex or a hosted model its hands.** Used as the planner, they only write the plan. Claude Code runs with no
  tools (test: *Claude Code is run with no tools, MCP servers or settings of its own*). A model from OpenRouter,
  Together AI or Fireworks Nexus isn't given any either (test: *a hosted model is sent the conversation, never a tool, and Claude's is told
  where to cache*).
  A model that writes a tool call in its own tags all the same gets no more than a plan line would: the same questions,
  and the same refusals (test: *a step written as a call in tags asks first exactly as its plan line does*).

- **Buy, send or sign up in a research.** See the next part.

## Research on websites

A research ([docs/features.md](features.md#research-in-the-background)) reads websites in a browser of Pilot's own.
What it may do there is decided by `pilot/browser.uni`, not by the model, and the same in Ask and Auto:

- **Allowed:** opening pages, following links, typing in a search box and sending it, choosing from a menu that
  sorts or filters, ticking a filter, sending a price range, choosing a day, counting for how many a price is asked
  ("+" and "−" with a number between them), tabs, "Show more", closing a banner and refusing cookies.
- **Refused:** a button or link that says it buys, orders, books, reserves, pays, subscribes, posts, sends, deletes, signs
  up, signs in, agrees or accepts, in ten languages; a "+" by itself or on an order's page, which adds something to
  it; an address that is a cart's "add", a checkout or a way out of an account; every button that sends a form other than a search; typing in any
  field that asks who you are, or for a password, a card or a code; a download (tests: *what a research may press*,
  *a step that would buy is refused in the middle of a research, and the model told why*, *what a model tries on a page
  that sells or asks to agree is refused before it is pressed*).
  A link such as "Book now" isn't pressed, but the page behind it may be opened by its address to read its prices.
- **Left alone:** a page that asks whether a person is there, or turns Pilot away. It isn't answered and nothing on it
  is pressed: the research goes on with other sites and says which one it couldn't read (test: *a site that asks for a
  person is left, and is no source*).
- **Refused by the browser too**, if a page tries another way: a form sent by the page's own code, a file, the
  camera, the microphone, and any address of your Mac or the network it is on, wherever a link or a redirect leads,
  also for a picture, a script or a socket of the page. Pages can't make calls to other browsers (WebRTC) either, which
  announce your Mac on its network.
- **Asked first:** once it has read a site you are signed in to in its browser, any words it would give to another
  site, in an address, a search or a field, unless you wrote those words yourself (test: *what a site shows only you
  isn't carried to another without a yes*).

What gets past: a button that does something its words don't say ("Continue"), when it sends no form the browser can
see. A site can change something at a click, such as a cart or a "like", with a request of its own that looks like any
other. So can a link that acts when it is opened, like "unsubscribe". Sign in there only where you'd mind neither. A page can
also mislead the answer itself: look at the sources.

## How to stop it

Esc twice stops Pilot anywhere; a subagent or a research has a Stop of its own, in the panel and on its card. Stop in the window stops it, and so does "stop" or
"never mind", written to it or said over it on a call; anything else said over it goes to its work. In the
overlay look, moving the mouse stops it too; with the chat window it doesn't, so that you can use your Mac
beside it. Nor does it while Pilot [shows you a task step by step](features.md#drawing-on-the-screen), where the clicks are
yours. Pilot's own clicks, and giving your pointer back after them, don't count as you moving the mouse. A click that waited for your
hand to pause isn't done if you went to another app, or to Pilot's own window, meanwhile. A command line that hangs is stopped at its time limit: 30 seconds, or longer for one that only
reads.

An always-on agent has Stop on the Agents page, which pauses it until you resume it, and Remove.

A subagent's command line that doesn't use the screen may take 15 minutes, beside your own work. It asks first just as
Pilot's own does, and Stop, or quitting Pilot, stops it.

## What gets past the rules

Checked against `pilot/guard.uni` as it is in this commit:

- **A script run by its name.** `sh clean.sh`, `python3 tidy.py` and `make` run without a question, whatever is in
  the file: only a script written in the same line is read. So does a program Pilot doesn't know that deletes
  under a name of its own.
- **Code that hides on purpose.** Python and the others are judged by the names they call (`shutil.rmtree`,
  `fs.rmSync`, `requests.post`). Code that builds the name from pieces, or uses a call that isn't on the list,
  gets past. Swift and Go code isn't read at all.
- **Changes outside the four kinds.** Installing packages, `chmod` (unless it is the whole home folder),
  `defaults write`, `launchctl load`, `sed -i`, unpacking an archive over files, creating a new file, and moving
  files with `find … -exec mv` run without a question.
- **This Mac's own addresses.** `curl` that posts to `localhost` doesn't ask (a `DELETE` does), though a program
  listening there may pass it on.
- **An address with something private typed into it.** `https://site/?q=$(cat key)` asks, and so does an address that
  carries words that were read from a page, a mail, a file or a tool. One that carries them in other words doesn't.
- **A terminal Pilot doesn't know.** It knows the common ones by name, and the terminal in VS Code and its like. In another,
  a typed line isn't read as a command.
- **Buttons with other names.** A Send button drawn as an icon with no name, called "OK", or in a language not
  listed above isn't recognized. Return sends only in the chat apps and chat pages listed in `guard.uni`; a page
  is known by its window's title and its message box, so a chat that names itself differently isn't one.
- **A connector that lies.** A tool whose server marks it read-only is never asked about.

## Words that try to steer it

Anything Pilot reads can hold instructions written by someone else: a web page, a mail, a file name, a chat
message. What helps: pages, command output and tool answers are handed to the model as information; in Ask,
once a command has searched the web or fetched a page, every command line needs a yes (test: *after reading the
web, a command line runs only after a yes*); in Auto, a step in the table whose words came from what was read
asks, and any other command line that stands word for word in what was read is checked against what you asked. In every
mode, a command line, a schedule, a fact to remember or an address to open asks when its words come from what a tool, a page,
a mail or a file said, in this command or an earlier one of the conversation, and not from you (tests: *what a connector
answers can't have a command line run…*, *a command from what was read earlier asks a command later too…*).

What doesn't: the text of the window in front goes to the model as it is, so a page open in your browser can
try to steer it, and only the table above stands between that and your Mac. Don't leave Pilot in Auto, or on a
schedule or an always-on agent, with things you wouldn't want a stranger's web page to reach.

## What is kept back from a model that isn't on your Mac

- **The window you left out.** With the x beside an app's name in the floating chat, that window isn't read for what you
  write there, by any model, and nothing is done in it, until you open the chat again or name the app. That holds for the
  whole of what you ask, from the chat window too while the floating chat is up, and what was read of the app before isn't
  sent along either (tests: *a window the user left out isn't read, and nothing is done in it*, *a window left out while the
  chat is up…*).
- **A private window.** When your browser's private window is in front, an online model is told only that one is there. If
  your command is about it, Pilot asks first, once for that command (test: *a private window goes to an online model only after a
  yes*). Text you select in it isn't taken along to the floating chat, and the titles of that browser's windows go untold. It is known by the title that macOS gives it. Chrome, Edge, Brave and Firefox say there that a window is private;
  a browser that doesn't is read like any other.
- **A channel on your Mac's own model.** A channel that you gave a model on this Mac isn't searched or recalled from for
  an online model in another channel (test: *recall finds messages by time and by words…*). What Pilot remembers about you
  is shared by all channels, unless the channel keeps a memory of its own.

## What it gets wrong without anyone's help

- **It mishears.** On 60 recordings in six synthetic accents, 49 came back word for word; heavy accents over
  noise are much worse. Read the command as Pilot heard it.
- **It clicks the wrong thing.** The model picks from an outline of the window. When two things have one name it
  can pick the other one. An app that gives macOS little Accessibility information is hard for it: it then clicks by
  a picture, where a model's points are some pixels off. A near miss goes to the nearest thing only if that is what the
  model said it meant; otherwise nothing is clicked (test: *a point beside a button is a click on it, and one between small icons is looked at closely*).
- **It says it did what it didn't.** Pilot checks a step with `expect` where the model wrote one. Otherwise look at
  the steps in the task panel, not only at the answer.
- **It misreads numbers** in long output. Check any figure that matters.

Start with files and accounts you can afford to lose. Keep a backup, and use `--dry-run` or Plan first until
you know what your model does.
