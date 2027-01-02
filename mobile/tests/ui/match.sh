#!/bin/sh
# Answers the simulator's Face ID with a face it knows, as the owner would (after prepare.sh).
#
#     sh mobile/tests/ui/match.sh SIMULATOR_ID
xcrun simctl spawn "$1" notifyutil -p com.apple.BiometricKit_Sim.pearl.match
