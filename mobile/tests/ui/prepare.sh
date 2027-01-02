#!/bin/sh
# Readies a booted simulator for the scripts here, once after it boots:
#   - Face ID enrolled, so the app's lock and "Add this phone" can be answered (match.sh);
#   - the keyboard on the screen even after the tests typed as a hardware keyboard does, which would keep it
#     down from the next boot on;
#   - a Japanese keyboard beside English, for composing a word;
#   - the system's once-only page on sliding to type marked as seen, as it would cover the keyboard.
#
#     sh mobile/tests/ui/prepare.sh SIMULATOR_ID
set -eu
sim=$1
xcrun simctl spawn "$sim" notifyutil -s com.apple.BiometricKit.enrollmentChanged 1
xcrun simctl spawn "$sim" notifyutil -p com.apple.BiometricKit.enrollmentChanged
xcrun simctl spawn "$sim" defaults write com.apple.keyboard.preferences AutomaticMinimizationEnabled -bool NO
xcrun simctl spawn "$sim" defaults write com.apple.keyboard.preferences HardwareKeyboardLastSeen -bool NO
xcrun simctl spawn "$sim" defaults write com.apple.keyboard.preferences DidShowContinuousPathIntroduction -bool YES
xcrun simctl spawn "$sim" defaults write .GlobalPreferences AppleKeyboards -array "en_US@sw=QWERTY;hw=Automatic" "ja_JP-Romaji@sw=QWERTY-Japanese;hw=Automatic" "emoji@sw=Emoji"
echo "ready: open the app again for the keyboards to be read"
