# The background-window trial

Can Pilot work in a window you aren't using, while you type in another one? This program finds out on a real Mac, before anything is built on it. It is no part of Pilot, and Pilot isn't changed by it.

Runs 1 to 3 were done on a Mac on December 29, 2026, in Calculator, Script Editor and Finder. **Runs 4 and 5 are left**, and both need a person. A way of working that fails with its app in front is left out by itself (Numbers, so far): that says something about the trial, not about the background.

| | Behind another window | On another AeroSpace workspace | Minimized |
|---|---|---|---|
| press | 25/25 | 10/10 | 10/10 |
| set | 25/25 | 10/10 | 10/10 |
| keys | 50/50 | 20/20 | 0/20 |
| menu, shortcut | 0/50 | none | none |

Nothing took the front or moved the pointer, and everything typed in front arrived.

## What it does to the Mac

- Opens made-up windows in up to eight apps: Calculator, Script Editor, Finder, Numbers, VS Code, Brave, Chrome and Zed. One that isn't installed is left out, and so is one that would use a window that was already there.
- Brave, Chrome, VS Code and Zed run as copies of their own with empty profiles. The ones that are open, and their tabs, aren't touched.
- Types digits into a TextEdit window as a keyboard would, only while that window's app is in front.
- Files go in a temporary folder, which is removed at the end with the apps it started. The results are kept as `~/pilot-background-trial-<place>.md`, and name no window but its own.
- It sends, buys and deletes nothing of yours, and signs in nowhere. It uses public Apple calls only.

## Before

1. The terminal needs Accessibility and Screen Recording, under System Settings › Privacy & Security. macOS asks the person for both; nobody else can allow them.
2. Close Calculator if it is open, and hide personal apps. **Never quit a browser that is open:** its tabs would be lost.
3. If Brave or Zed is open, add `--skip "Brave Browser,Zed"`: a second copy could hand its window to the one that is open.
4. Nobody uses the Mac during runs 1 to 3: the pointer moving would count as a fault.

## The runs

From a checkout of the branch `claude/background-trial`:

```sh
cd trials/background
../../scripts/uni test .                                      # seconds; builds uni the first time
../../scripts/uni run . --rounds 2 --only "Calculator"      # a first look, one app
../../scripts/uni run . --rounds 2                          # all of them, about 3 minutes
```

Mend what doesn't work in front, then:

| | Run | What it answers | About |
|---|---|---|---|
| 1 | `../../scripts/uni run .` | Windows behind another one | 10 min |
| 2 | `../../scripts/uni run . --place minimized --rounds 10` | Windows in the Dock | 5 min |
| 3 | `../../scripts/uni run . --place workspace --workspace 9 --rounds 10` | Windows on another AeroSpace workspace (pick an empty one) | 5 min |
| 4 | `../../scripts/uni run . --me --rounds 10` | The same with a person typing: did they feel anything? | 5 min |
| 5 | `../../scripts/uni run . --locked --rounds 5` | A locked Mac. The person locks it when told, and unlocks it afterwards | 5 min |

Runs 4 and 5 need the person there. In run 4, stay in the TextEdit window: going to another app counts as a fault.

Stop it with ⌃C. Windows may stay open then: close them by hand, but only those named "trial", "typing.txt", "Pilot trial", "code.txt" or "zed.txt".

## Reading it

A step counts only if what it did can be read back afterwards: a file saved, a folder made, a title or a field changed. The columns:

- **In front:** four tries with the app in front. 0 of 4 means the trial doesn't know.
- **Behind:** the same way with the window behind, in the Dock or on another workspace.
- **Took the front, moved the pointer:** steps after which another app was in front, or the pointer wasn't where it was. One is a no.
- **Pictures changed:** pictures of the window before and after a step that landed, and how many differed. For Pilot to see a window work, it has to. In VS Code and Zed a blinking cursor also makes a difference, so go by the web page there.
- **Typing in front:** every digit has to arrive, in order.

A kind of app goes to the background only for the ways that say "yes": at least 95 in 100 landed, over at least 20 tries, and nothing taken from the window in front. For "maybe", run it again with more rounds.

| Way | What it is |
|---|---|
| press | Accessibility's press on a button |
| set | A field's text set through Accessibility |
| menu | A menu item pressed without opening the menu |
| keys, shortcut | Keys posted to that one program |
| reach | Accessibility brings something further down a page into view |
| wheel, click | The mouse posted to that one program and window |
| drawn click | The same on a canvas, as in an app that draws its own window |

A hidden web page isn't here: pull request #40 already runs one of Pilot's own, and it was tried on a Mac.

## Afterwards

Bring back the result files, and for each app that was left out its line from the start of the run. Fixes to the trial go on its branch, which is never merged.
