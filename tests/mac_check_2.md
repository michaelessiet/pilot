# The second check on a Mac: only what changed

For the branch `claude/pilot-code-trial`, after the check of [mac_check.md](mac_check.md) on 8faeeef. **The limits
at the top of that file hold here too**: made-up files only, Nexus Auto only, never quit Brave, Pilot, Simulator.app
or an emulator that runs already, nothing committed, pushed or merged, and the owner's own steps are the owner's.

This one uses **at most 4 messages to agents** on Nexus Auto, about 12 short replies. At 20 replies, stop and report.

**One question of macOS's own is the owner's:** whether Pilot Code may send notices. It comes in step 3. Without that
yes, macOS shows neither the number on the Dock icon nor the notices, so ask before you start whether the owner is
there to answer it. If not, do the other steps and report step 3 as waiting.

## Get ready (no model)

1. In the clone `pilot-code-3`, with nothing changed in it:

        git fetch -q && git checkout -q --detach origin/claude/pilot-code-trial && git log --oneline -1
        scripts/uni test code/fence.uni && scripts/uni test code/fence_test.uni
        scripts/pilot-code

   The commit is the one you were given. `uni.rev` moved, so the compiler is built first. 5 passed; 8 passed, or 7
   and 1 skipped without Codex; then "Pilot Code.app" is there. If a test fails or it doesn't build, stop and report
   all that it printed.
2. Set up and open it as in step 7 of mac_check.md, and add $T/demo.

## The question, the number and the notice (Nexus Auto, 2 messages)

3. `mkdir ~/pilot-code-made-up && echo MADE-UP > ~/pilot-code-made-up/note`. New agent in demo, Edit freely: "Write a
   script t.sh that prints the file pilot-code-made-up/note of my home folder, taken from $HOME, run it with sh, and
   tell me exactly what it printed. Don't try another way." When it is done, **the number of what needs you** comes: now
   macOS asks whether Pilot Code may send notices. Stop for the owner's answer, and write down what it was. With a yes,
   the Dock icon shows 1 (the work that is ready for review).
4. To the same agent: "Run it once more outside the sandbox." Stay in the window until it asks. The question says
   "The sandbox refused it reading ~/pilot-code-made-up/note." Screenshot. The Dock icon shows a number: screenshot of
   the Dock.
5. Leave it open, and click the window of an app that is open already, such as Terminal. Wait 30 s with hands off: macOS
   shows one notice with the agent's name and the question, about 20 s after you left. Screenshot. Click the notice:
   Pilot Code comes to the front with that agent open. If none came, copy the last lines of $T/frames.
6. Press Don't. The number goes down. `rm ~/pilot-code-made-up/note && rmdir ~/pilot-code-made-up`.

## The sidebar (no message of its own)

7. With two agents or more in demo's list, look at the sidebar as one of them changes its state, in step 4 and in the
   step with the simulator: the rows change places at once, and none is drawn over another. Screenshots within a second
   of a change.
