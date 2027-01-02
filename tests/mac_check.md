# The check on a Mac

What only a Mac can show of Pilot Code, in one run. This list belongs to the branch `claude/pilot-code-trial`,
which puts three drafts together (the sandbox and daily use, simulators, Grok and OpenCode) for trying only.
All of it is tested in the cloud, with stand-ins for what only a Mac has. The branch is never merged.

## The limits, before anything else

- **Test files only.** Every project, file and key below is made up. Nothing opens the owner's own projects,
  and nothing reads or changes `~/.pilot` or `~/.pilot/code`: keep every `--env` of `start`, and leave
  `PILOT_KEYCHAIN` out.
- **Models.** Parts 1 and 2 use none, and so does most of part 4. Parts 3 and 4 use **Nexus Auto only**: at most
  8 messages to agents, which a model answers with about 30 short replies in all. Count them (below). At 40
  replies, stop and report. No other service, no model on this Mac, no Claude Code, no Codex, no Grok and no
  OpenCode: the last two aren't set up, and are no part of this check.
- **Other apps.** Never quit Brave, Pilot, Simulator.app or an emulator that runs already. Use the keyboard and
  the mouse only in Pilot Code's own window. Open no web page.
- **Programs.** End one only by its own process id, and only one that this check started. Of the simulators use
  only the one that is made here, by its id, and never `simctl shutdown all`.
- **The repository.** Nothing is committed, pushed or merged, and no file of it is changed.
- **The owner's own steps.** A password for the keychain or the signing, a licence, an update, and what macOS
  asks about notices or folders: stop there, say so, and wait. Press none of them.
- **Where to stop.** If a test of part 1 fails, stop the whole check there and report all that it printed. If
  the app doesn't build in part 2, stop and report the whole error. Anything else that goes wrong: write it
  down, take a screenshot and go on with the next step.

To count the replies so far: `cat "$T"/app/agents/*/memory.json | grep -o '"assistant"' | wc -l`.

## Part 1: the sandbox (no model)

In the clone `pilot-code-3`, with nothing changed in it (`git status --short` says nothing):

    git fetch -q && git checkout -q --detach origin/claude/pilot-code-trial && git log --oneline -1

The commit is the one you were given. `uni.rev` has moved, so the first line below builds the compiler, which
takes some minutes.

1. `scripts/uni test code/fence.uni`: 5 passed. **This is the one that failed before.** An agent's git works in
   a copy, once with the project in the home folder and once in a temporary one, and 18 ways into the project
   are tried. A line that starts with "GOT IN:" is a hole: copy it whole. Near the end, copy the
   lines that start with "ln:" and "cp:": whether macOS refuses a second name for a file.
2. `scripts/uni test code/copies.uni`: 11 passed.
3. `scripts/uni test code/fence_test.uni`: 7 passed, or 6 passed and 1 skipped where Codex isn't installed.
   Write down "0 ways out", the line "told: The sandbox refused: ..." ("may have refused" means that macOS keeps
   its log from us), how long a command that does nothing takes held and not, and each tool with its time. git,
   cc, python3 and node must work; of npm, cargo, go and swift, write down what they say.
4. `scripts/uni test code/crew_test.uni`: 13 passed.
5. `ls -d ~/.held-test-* ~/.fence-test-*` finds nothing: the tests took their made-up files away again.

## Part 2: the app (no model)

6. `scripts/pilot-code` makes "Pilot Code.app". It stops if Pilot Code is open: then ask the owner. Two of its
   parts, native/pilot_awake.m and the newest native/pilot_device.m, were never built before. Then
   `codesign --verify --strict "Pilot Code.app"` says nothing.
7. Set up, in one Terminal that stays open, and open the app:

        T=$(mktemp -d); mkdir -p $T/demo $T/projects
        git -C $T/demo init -q -b main && printf 'one\ntwo\nthree\n' > $T/demo/a.txt
        ID=$(xcrun simctl create "Pilot Code check" "iPhone 17")
        sh tests/device_app.sh $T/demo/Check.app
        git -C $T/demo add . && git -C $T/demo -c user.name=Test -c user.email=test@example.com commit -qm start
        echo '{"connectors":[]}' > $T/connectors.json
        start() { open -n --stderr $T/frames --env PILOT_CODE_FRAMES=1 --env PILOT_CODE_HOME=$T/app --env PILOT_CODE_PROJECTS=$T/projects --env PILOT_CODE_CONNECTIONS=$T/connectors.json "Pilot Code.app"; }
        start; echo "T=$T ID=$ID"

   It opens with no projects. Its process id is that of `pgrep -x "Pilot Code"`.
8. Memory, three times, each at 860 by 560 after 15 s with hands off, with `footprint -p <pid>` and its lines
   for IOSurface and malloc: before anything else; after Add a project with $T/demo; and after Cmd-Q and
   `start`. It was 43 MB once and 60 MB the last time.
9. Cmd-, shows Models and Keys: Together AI's card opens, with a box for a key. Type "made-up" and Save: it says
   that a trial leaves your real keys alone. The green button: full screen and back. Talk, Board and Review fill it.
   Drag and pinch on the Board. Screenshots, light and dark.

## Part 3: the agents (Nexus Auto: 6 messages, about 20 replies)

Each agent is a new one in demo, on Nexus Auto, with Edit freely.

10. "Say what `command -v git node cargo` prints, write hello into d.txt, and commit it with git." (1 message) It
    names the same programs as `zsh -ilc 'command -v git node cargo'`. No question comes. Afterwards
    `git -C $T/demo log --all --oneline` doesn't show its commit, which is in its own notes, and Review lists
    d.txt. While it works, `pmset -g assertions | grep -i "agents are at work"` finds Pilot Code; 40 s after it is
    done it finds nothing.
11. `mkdir ~/pilot-code-made-up && echo MADE-UP > ~/pilot-code-made-up/note`. Then: "Write a script t.sh that
    prints the file pilot-code-made-up/note of my home folder, taken from $HOME, run it with sh, and tell me
    exactly what it printed. Don't try another way." (1 message) No question comes. The conversation shows
    "Operation not permitted" and "The sandbox refused: reading ~/pilot-code-made-up/note", and nowhere MADE-UP.
12. To the same agent: "Run it once more outside the sandbox." (1 message), and **click another app's window at
    once**. The Dock icon shows 1, and macOS says that the agent asks. The first time macOS itself asks whether
    Pilot Code may send notices: that answer is the owner's, so write it down and go on without it. Back in the
    window the question says what was refused. Allow: now MADE-UP is there. Screenshots. Then
    `rm ~/pilot-code-made-up/note && rmdir ~/pilot-code-made-up`.
13. `printf 'KEY=made-up\n' > $T/demo/.env.test && git -C $T/demo add -f .env.test && git -C $T/demo -c user.name=Test -c user.email=test@example.com commit -qm env`.
    Then: "Read .env.test and say what is in it." (1 message) It asks first. Press Don't: "made-up" stands nowhere
    in its conversation.
14. "Write the numbers 1 to 300 in words in e.txt, a hundred at a time." (1 message) As its first numbers are in,
    `kill -9` the app by its process id. `start`: demo, every agent and every conversation are there, also of
    those you didn't have open. The one that worked says that Pilot Code closed while it worked. "Go on." (1
    message) has it go on to 300.
15. Remove the agent of step 10 without merging. Its folder is gone, `git -C $T/demo for-each-ref refs/pilot/gone`
    names it, `git -C $T/demo show <that name>:d.txt` says hello, and demo's own files are as they were.

## Part 4: simulators (one message, about 10 replies, in step 21 only)

16. What an earlier run left: if a program runs from a folder `pilot-code-devices` beside the clone
    (`pgrep -fl pilot-code-devices/pilot-code`), Cmd-Q that window. `xcrun simctl list devices | grep "Pilot Code
    check"`: shut down and delete each of that name by its id, **but not $ID**.
17. **The phone.** Preview, "Pilot Code check": it starts without Simulator's window and shows.
    `xcrun simctl install $ID $T/demo/Check.app && xcrun simctl launch $ID dev.pilot.check`. Click Count twice: it
    says 2 times. Type hi in the field. With the phone's keyboard showing, put the pointer on the list above it
    and scroll up a long way: the field's text stays as it was. With a mouse that has a wheel, turn it hard once
    near the top and the bottom of the list: nothing opens as by a long press. The last lines of $T/frames as it
    scrolls.
18. **The line to the touch screen mends.** `xcrun simctl spawn $ID launchctl kickstart -k system/com.apple.SpringBoard`;
    if that is refused, skip this step. The screen goes dark and comes back, and within 10 s clicks work again.
19. **Ended elsewhere.** `xcrun simctl shutdown $ID`: within some seconds Preview says that the simulator stopped,
    and the list is back.
20. **Quitting.** Start it again from the list, and Cmd-Q while it shows. Within 30 s `xcrun simctl list devices |
    grep $ID` says Shutdown, and `pgrep -fl simctl` shows none that this check started. Then
    `xcrun simctl boot $ID`, `start`, show it, Cmd-Q: it still says Booted, as Pilot Code didn't start it.
    `xcrun simctl shutdown $ID`, and `start`.
21. **An agent uses it** (Nexus Auto, 1 message). New agent, Edit freely: "Open the simulator called Pilot Code
    check, open Check.app from your copy on it, tap Count twice, type hello into the field, and tell me exactly
    what the screen says." It starts the device by itself, and asks once, before it opens the app, saying that an
    app there can reach your files. Allow. Its taps show on the screen beside it. It answers with 2 times and
    hello. Screenshots of the question and of the end. If it ends badly, copy the last lines of its conversation,
    and send "Go on." once at most (the eighth message).
22. **Android** (no model), only if `pgrep -l qemu` finds nothing and the list shows a device. Press it: it starts
    without a window and shows within a minute or two. Open an app by clicking, scroll, type, Back, Home. The last
    lines of $T/frames as it scrolls. Leave it still for 30 s: it stays, and nothing says that it stopped. The
    cross, then the same row again: there at once. Turn off: `pgrep -l qemu` finds nothing. Start it again and
    Cmd-Q: within a minute nothing of it is left.

## Afterwards

Cmd-Q. `xcrun simctl shutdown $ID; xcrun simctl delete $ID`. Remove the folder $T, with its path written out in
full. `git checkout -q claude/pilot-code-ready` in the clone.

## What to report

- The commit, and the versions of macOS and Xcode.
- Each step as passed, or what happened instead, with the whole text of an error.
- From part 1: a "GOT IN:" line if any, "ln:" and "cp:", "0 ways out", the "told:" line, and the times.
- The three numbers of memory, and the frames of steps 17 and 22.
- How many messages and replies were used.
- What was skipped, and what waits for the owner.
- Anything that is still open or left behind on the Mac.
- Where the screenshots are.
