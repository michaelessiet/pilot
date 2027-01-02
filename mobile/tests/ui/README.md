# The app by touch on a simulator

Xcode's UI tests drive the installed app with real taps, swipes, pinches and typing, without Simulator.app. uni
draws the app itself. It names what it draws to the system since `uni.rev` 200f29ad, so `press`, `see` and `gone` find
things by name; the older steps press places, in points on an iPhone 17 Pro, and the pictures and `VALUE` lines say
what came of them. `tree` prints every name.

    sh mobile/tests/ui/prepare.sh SIM                  # once after the simulator boots
    cd mobile && ./uni run:ios --release --device SIM main.uni --measure --pair LINK
    sh mobile/tests/ui/match.sh SIM                    # whenever the app asks for Face ID
    sh mobile/tests/ui/run.sh SIM mobile/tests/ui/steps/typing.steps /tmp/ui-pictures

`PilotUITests.swift` says what a step can be. `typing`, `chat` and `screen` go with the made-up Pilot
(`tests/phone_stand_in.uni`), as do `sheets` and `away`. `around` needs no Mac: start it on the app's first page. `code` goes with `code_check.mjs --hold`, whose input is run.sh's fourth argument.
`typeText` types as a hardware keyboard does, past corrections; `keys` taps the keyboard itself, where they happen.
