# The second check on a Mac: only what changed

For the branch `claude/pilot-code-trial`, after the check of [mac_check.md](mac_check.md) on 8faeeef. **The limits at
the top of that file hold here too**: made-up files only, Nexus Auto only, never quit Brave, Pilot, Simulator.app or an
emulator that runs already, end programs only by their own process id, nothing committed, pushed or merged, and the
owner's own steps are the owner's.

It uses **3 messages to agents** on Nexus Auto, and a "Go on." if one ends badly: about 20 short replies. At 30, stop
and report. Parts 1 and 2 use none.

**macOS asks one question that is the owner's:** whether Pilot Code may send notices (step 7). Without a yes it shows
neither the number on the Dock icon nor the notices. If the owner isn't there to answer, leave the question alone, do
the other steps, and report steps 7 to 9 as waiting.

## Part 1: get ready (no model)

1. In the clone `pilot-code-3`, with nothing changed in it:

        git fetch -q && git checkout -q --detach origin/claude/pilot-code-trial && git log --oneline -1
        scripts/uni test code/fence.uni && scripts/uni test code/fence_test.uni
        scripts/pilot-code

   The commit is the one you were given. `uni.rev` moved, so the compiler is built first, in some minutes. 5 passed;
   then 8 passed, or 7 and 1 skipped without Codex; then "Pilot Code.app" is there. If a test fails or it doesn't
   build, stop and report all that it printed.
2. Set up and open it as in step 7 of mac_check.md, and add $T/demo.

## Part 2: simulators (no model)

3. **Android's emulator by itself**, as Pilot Code starts it. Only if `pgrep -l qemu` finds nothing:

        ~/Library/Android/sdk/emulator/emulator -avd Pixel_10 -no-window -grpc-use-token > $T/emulator.txt 2>&1 &
        E=$!; sleep 45
        grep -hE "^(port.serial|avd.id|avd.name|grpc.port)" ~/Library/Caches/TemporaryItems/avd/running/pid_*.ini
        ps -o pid,comm -p $(pgrep qemu); grep -E "ERROR|FATAL|PANIC|WARN" $T/emulator.txt | tail -8

   Report it all, but never a line with `grpc.token`. Then `kill $E`, and wait until `pgrep qemu` finds nothing. If it
   asks for a licence or an update, stop part 2's Android steps there: that is the owner's.
4. **In Pilot Code**: Preview, press Pixel 10. The panel says "Starting Pixel 10" **at once**, where nothing showed
   before. Then `grep device: $T/frames`. A start that goes well says, in this order: pressed, asked for, opening, the
   emulator is program N, it can be reached at port N, there. If it doesn't come up, report the message in the panel,
   those lines, and `tail -20 "$TMPDIR/pilot-code-Pixel_10.txt"`, and:
   - with no "pressed": try once more by keyboard (Tab to the row, Space), and say where you clicked;
   - with "pressed" and no "opening": `sample "Pilot Code" 3 -file $T/sample.txt`, and the stacks of the threads that
     don't wait in `_pthread_cond_wait`.
5. Once it shows: open an app by clicking, scroll, type, Back, Home. Leave it still for 30 s: nothing says that it
   stopped. The cross, then the same row: there at once. Turn off: `pgrep -l qemu` finds nothing. Start it again and
   Cmd-Q: within a minute nothing of it is left. Then `start`.
6. **The wheel.** "Pilot Code check" in Preview, with Check.app installed and open as in step 17 of mac_check.md. Some
   turns of a mouse's wheel over the list move it, and nothing opens as by a long press. Turn the simulator off.

## Part 3: the question, the number and the notice (Nexus Auto, 2 messages)

7. `mkdir ~/pilot-code-made-up && echo MADE-UP > ~/pilot-code-made-up/note`. New agent in demo, Edit freely: "Write a
   script t.sh that prints the file pilot-code-made-up/note of my home folder, taken from $HOME, run it with sh, and
   tell me exactly what it printed. Don't try another way." As it is done, something needs you for the first time, and
   macOS asks whether Pilot Code may send notices. That answer is the owner's: write down what it was. After a yes the
   Dock icon shows 1, for the work that is ready to review. Screenshot of the Dock.
8. To the same agent: "Run it once more outside the sandbox." Stay in the window until it asks. The question says "The
   sandbox refused it reading ~/pilot-code-made-up/note." The Dock icon shows 1. Screenshots of both.
9. Leave the question open, and click the window of an app that is open already, such as Terminal: look first that it is
   there. Hands off for 30 s. About 20 s after you left, macOS shows one notice with the agent's name and the question.
   Screenshot. Click it: Pilot Code comes to the front, with that agent open. If none came, copy the last 10 lines of
   $T/frames.
10. Press Don't: "MADE-UP" stands nowhere in the conversation. `rm ~/pilot-code-made-up/note && rmdir
    ~/pilot-code-made-up`.

## Part 4: the sidebar and the steps (Nexus Auto, 1 message)

11. New agent in demo, Edit freely: "Open the simulator called Pilot Code check, open Check.app from your copy on it, tap
    Count twice, and tell me exactly what the screen says." Allow what it asks. In the second after Allow, and as it is
    done, take screenshots of the sidebar: no row lies over another. In its conversation no step stands twice in a row:
    one that was taken again at once is one line that says how often.

## Afterwards

Cmd-Q. `xcrun simctl shutdown $ID; xcrun simctl delete $ID`. Remove the folder $T, with its path written out in full.
`git checkout -q claude/pilot-code-ready` in the clone.

Report each step as passed or what happened instead, with the whole text of an error, the commit, how many messages and
replies were used, what waits for the owner, what is still open on the Mac, and where the screenshots are.
