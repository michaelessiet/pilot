# Pilot Code

Coding agents that work on your projects side by side, each in a copy of its own, in one window. It is a second app beside Pilot,
with the same models, keys and connections. It works without Pilot too.

**It is a draft.** It has been tried on one Mac, with small projects. Look at what an agent changed before you merge it, and keep what
you can't lose pushed somewhere else.

## Get it

You need what [building Pilot](building.md#1-install-two-things) needs: Apple's command line tools (git 2.38 or later) and Rust. Then:

```sh
git clone https://github.com/michaelessiet/pilot
cd pilot
scripts/pilot-code
open "Pilot Code.app"
```

To update, quit it and do `git pull` and `scripts/pilot-code` again. It doesn't look for updates itself. Your projects and
conversations stay; a version older than the one that wrote them says so and leaves them alone.

To look at it without agents, `scripts/uni run pilot_code.uni` opens the window with a made-up team. To try real agents away from your
own projects, give them a folder for what Pilot Code keeps: `scripts/uni run pilot_code.uni --agents /tmp/trial`.

## Start

1. **A model.** Press ⌘, for Models and Keys. What Pilot uses is used here too. Otherwise press a service's card and give it a key,
   or sign in to Claude Code, Codex or Grok in Terminal as its card says. A model on this Mac needs its app, such as LM Studio,
   running.
   One project or one agent can have another model.
2. **A project.** Add a project takes a folder that git keeps, or makes a new, empty one.
3. **Write to its Lead.** The Lead splits the work among agents. You can also start an agent yourself, or write to several projects
   at once from the Orchestrator.
4. **Review.** When an agent is done, read its changes, then merge them or send them back. Only you merge.

## A Grok or OpenCode subscription

Both can be used here, in the way each service describes for other apps. Pilot Code isn't made by xAI or OpenCode, and says to both that
it is Pilot Code.

- **Grok** (SuperGrok, X Premium Plus): through Grok Build, xAI's own program for coding, on your Mac. Both plans
  [include it, and xAI offers it for other apps to build on](https://grok.com/news/grok-build-cli). Install it
  [as its guide says](https://docs.grok.com/build/overview), then press the Grok card: it has the line to sign in with in Terminal.
  Pilot and Pilot Code share that sign-in, which is kept apart from your own use of Grok Build and never read by them. If the card says
  "xAI API key", it is charged by use and not by the plan.
- **OpenCode Go**: with [a key of your own account](https://opencode.ai/docs/console/go/), which goes in its card and is kept in the
  keychain. OpenCode's program isn't needed. Its models are all in the menus; one whose maker trains on what you send says so. With
  "Use balance" on in OpenCode's console, it goes on from your balance when the plan is used up. Pilot Code doesn't change that.

When a plan's limit is reached, the agent says so and stops there; its work is kept. Give it another model, or write to it later.

## Where your work is

| What | Where |
|---|---|
| Your project | Where it was. Agents don't work in it: it changes when you merge |
| An agent's copy | `~/.pilot/code/copies/`, a git worktree on a branch of its own, `pilot/…` |
| The list of projects, conversations | `~/.pilot/code/projects.json`, `~/.pilot/code/agents/` |
| Keys | Your Mac's keychain |

**A merge** puts an agent's work on the branch your project is on, as one commit. It doesn't start when you have changes of your
own that aren't committed, when your project is on another branch than the one you were shown, or while git is halfway through something. If
two changes clash, your project is put back as it was, and the agent can be asked to sort it out.

**Removing an agent** takes its copy away but keeps its work, also what was never committed, under a name in your project's git. To
see what is kept, and to get one back as a branch:

```sh
git for-each-ref refs/pilot/gone
git branch rescued refs/pilot/gone/THE-NAME
```

If the work can't be kept, because the disk is full for example, the agent isn't removed. Files that git ignores, such as
`node_modules` and `.env`, aren't kept. `git update-ref -d refs/pilot/gone/THE-NAME` lets go of one for good.

If the list of projects is ever damaged, it is set aside beside the others and the one before it is used.

## Simulators

**Preview**, in the panel at the right, runs a phone's app beside the conversation: on an iPhone simulator, or on an Android emulator. Pick one
from the list and it starts, without a window of its own. Click, drag, scroll and type on its screen as on a phone; ⌘ and its keys stay
Pilot Code's. Nothing of it is looked for or loaded until you open Preview.

| You need | For | It comes with |
|---|---|---|
| Xcode, with an iOS under Settings, Components | iPhone and iPad simulators | the App Store |
| Android Studio, with a device under Tools, Device Manager | Android emulators | [developer.android.com/studio](https://developer.android.com/studio) |

What is missing is said in the list. Pilot Code doesn't install anything or make devices.

- **One device for a project**, shared by you and its agents. A device that is open in one project can't be opened in another.
- **The ✕ lets go of it**, and it goes on running, so that it is there at once the next time. **Turn off** shuts it down.
- **When you quit Pilot Code**, the devices it started are turned off, as they have no window to show that they run. Apps and files on
  them stay. One that was running before goes on.
- An emulator that stops answering is said so after about 20 seconds, and can be turned off or opened again.
- An emulator that Android Studio started in its own window may keep itself to that window. Stop it there, and start it here.

**Your agents can use it too**: open a device, look at the screen, tap, swipe, type, and open the app they built. That is on for a
project once you open a device there, or from the start when its folder looks like a phone app's. The switch under the screen turns it off, and
so does Simulators in the message box's list of connections, for a project or for one agent. Leads only look at the project, and use none.

| | Look at the screen | Start and use a device | Open the app it built |
|---|---|---|---|
| **Look only** | yes | no | no |
| **Ask first** | yes | asks once for each piece of work | asks |
| **Edit freely**, **Auto** | yes | yes | asks once on an iPhone simulator |

Two things ask in every mode: a device that was running before and that Pilot Code didn't start, since something else may be using it, and
turning off one that the agent didn't start.

An app on an iPhone simulator is a program of your Mac: it can read your files, which [the sandbox](#the-sandbox) keeps from an
agent's commands. That is why opening one asks. An Android emulator is a computer of its own, and its apps don't reach your Mac.

The iPhone's screen and touches go by way of parts of Xcode that Apple doesn't document, so a new Xcode may need a newer Pilot Code. A picture that
an agent takes of the screen goes to its model.

## What an agent may do without asking

Each agent is in one of four modes; the list beside the message box changes it.

| | Read the project | Change its copy | Run tests and builds | Anything further |
|---|---|---|---|---|
| **Look only** | yes | no | no | no |
| **Ask first** | yes | asks | asks | asks |
| **Edit freely** | yes | yes | yes | asks |
| **Auto** | yes | yes | yes, and adds packages and fetches pages | asks |

These ask in every mode that may do them at all:

- reading a file that may hold keys (`.env`, `.npmrc`, `*.pem` and others), also the project's own
- reading or changing files outside the agent's copy
- publishing, sending, paying, deploying, or deleting what the copy doesn't hold
- pushing, and whatever else in git reaches the remote or the other copies
- changing this Mac: `brew`, `launchctl`, `defaults`, a package for the whole Mac
- a connection's tool that may change something outside
- a line that runs code Pilot Code can't read first, as `curl … | sh`
- a command that asks to run outside [the sandbox](#the-sandbox)

The rules are in [`code/leave.uni`](../code/leave.uni), on top of Pilot's own in [`pilot/guard.uni`](../pilot/guard.uni).

## The sandbox

The rules above go by what a command line says. The sandbox goes by what it does: macOS itself refuses the rest, also to every program
that the command starts. Commands of every kind of agent run in it, without a question of their own.

| | In the sandbox |
|---|---|
| **Change** | the agent's copy, temporary folders, and a store for downloads in `~/.pilot/code/store` |
| **Read** | the above, the system, the project's own `.git`, and tools kept in your home folder, such as `~/.cargo`, `~/.nvm` and `~/go` |
| **Never changed** | your projects and their `.git`, wherever they are |
| **Not read** | the rest of your home folder, other disks, other agents' copies, and files with keys among the tools |
| **Not reached** | your clipboard, the programs that hold your ssh keys or run Docker, other apps, and programs it didn't start |
| **Network** | open. With Codex only in Auto |

Variables that hold keys, by their names, aren't passed on to a command.

**When something is refused**, the command fails with "Operation not permitted", and the conversation says what it was: "The sandbox
refused: reading ~/.ssh/config". An agent that needs it can ask to run that one command outside. You see the command and what was refused,
also when it asks a turn later. When Pilot Code knows of nothing that was refused, the question says that, and
your yes is for that time only. What you allow that can only work outside, as `git push`, runs there too, and the question says so.

**If the sandbox can't start**, or lets something through when Pilot Code tries it on made-up files, no command runs without your yes, but for
those that only look at the project.

What behaves differently in it:

- Git in an agent's copy keeps notes of its own, in `~/.pilot/code/git`. An agent can commit and stash there. Your project's branches,
  settings and hooks stay as they are, and Pilot Code takes the agent's files, committed or not, when you merge.
- One sandbox can't start another. Agents are told to turn off those of Swift (`--disable-sandbox`), Xcode and test browsers.
- Builds use the agents' own store, so the first one downloads its packages again. Yours stays untouched.
- Settings in `~/.npmrc` and `~/.m2/settings.xml` may hold keys and aren't read, so a private registry needs your yes.
- Xcode's shared build folder can't be changed. Agents are told to build inside their copy.
- Claude Code follows your own settings and the project's CLAUDE.md, but not the project's `.claude` folder: what is there can start programs
  outside the sandbox.

It is written in [`code/fence.uni`](../code/fence.uni).

- Grok Build asks Pilot Code for each file and command, so the same rules hold for it, and its commands run
  in the same sandbox. Its web search runs at xAI.

## What this doesn't stop

- **What an agent reads goes to its model**, so to the service that runs it, unless the model is on your Mac. A command can send the
  project's files anywhere too, since the network is open.
- **What you merge is yours.** Read a change to a script, a hook or a build file with care: once it is merged, it runs as you.
- **A page, a file or a connection can hold text that is meant to mislead an agent.** Agents are told that it is information and never
  an instruction. A model can still fall for it.
- **Temporary folders are shared** with your other programs, so a command could change what they keep there. A project that you added
  to Pilot Code is safe there too; one that it doesn't know isn't.
- **Pilot Code's own tools, Claude Code's and Grok Build's** read and write files by the rules above, and not in the sandbox.

## While you do something else

- **What needs you** shows as a number on Pilot Code's icon in the Dock. While its window is behind others, macOS also tells you when an
  agent asks something, is done or couldn't go on, and a click opens that agent. A question you left open is told of once you have been
  gone for 20 seconds. macOS asks you once whether it may, as the first number shows: without your yes it shows neither.
- **While an agent works, the Mac doesn't go to sleep by itself.** The screen may go dark. Closing the lid still has it sleep, and the
  agents go on when you open it. An agent that waits for you keeps nothing awake.
- **A server that an agent started goes on between its turns.** It ends when you merge or remove the agent, and when you quit Pilot Code.

## When something goes wrong

- **The line drops, or a service is busy.** The agent tries again, and goes on from where it was. If it gives up, it says why; write to
  it to go on.
- **Pilot Code or the Mac stops.** The agents' copies and conversations are there when you open it again. An agent that was at work
  says that it was stopped. Write to it to go on.
- **A connection can't be reached.** The agent says so once. The Connections page says what to do.

## Not there yet

The live preview of a site, sound and turning in a simulator, routines, and talking to your agents. The app that other people could download isn't made either: that one
needs a Developer ID and Apple's check, as [Pilot's](releasing.md) does.
