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
   or sign in to Claude Code or Codex in Terminal as its card says. A model on this Mac needs its app, such as LM Studio, running.
   One project or one agent can have another model.
2. **A project.** Add a project takes a folder that git keeps, or makes a new, empty one.
3. **Write to its Lead.** The Lead splits the work among agents. You can also start an agent yourself, or write to several projects
   at once from the Orchestrator.
4. **Review.** When an agent is done, read its changes, then merge them or send them back. Only you merge.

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

The rules are in [`code/leave.uni`](../code/leave.uni), on top of Pilot's own in [`pilot/guard.uni`](../pilot/guard.uni).

## What these rules don't stop

**They are a seat belt, not a sandbox.** They go by what a command line says.

- **A project's own scripts run as you.** In Edit freely and Auto, `npm test` and `make` run without a question, and so does what they start. So does a script
  that an agent wrote itself. Pilot Code reads that script first and asks when it names a place where keys are kept, but code can hide
  what it does. Nothing keeps it from your files or the network. Use Ask first with a project, a package
  or a model you don't trust.
- **Codex reads by its own rules.** It doesn't ask Pilot Code before it reads a file. What it changes and runs does ask.
- **What an agent reads goes to its model**, so to the service that runs it, unless the model is on your Mac.
- **A page, a file or a connection can hold text that is meant to mislead an agent.** Agents are told that it is information and never
  an instruction. A model can still fall for it.

## When something goes wrong

- **The line drops, or a service is busy.** The agent tries again, and goes on from where it was. If it gives up, it says why; write to
  it to go on.
- **Pilot Code or the Mac stops.** The agents' copies and conversations are there when you open it again. An agent that was at work
  says that it was stopped. Write to it to go on.
- **A connection can't be reached.** The agent says so once. The Connections page says what to do.

## Not there yet

The live preview of a site, routines, and talking to your agents. The app that other people could download isn't made either: that one
needs a Developer ID and Apple's check, as [Pilot's](releasing.md) does.
