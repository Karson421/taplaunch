#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
label=local.taplaunch.test.chrome
domain="gui/$(id -u)"
target="$domain/$label"
dir="$PWD/.build/chrome-test"
trigger="$HOME/Library/Mobile Documents/iCloud~is~workflow~my~workflows/Documents/TapLaunch/taplaunch-test.txt"
case ${1:-} in
    stop)
        if launchctl print "$target" >/dev/null 2>&1; then launchctl bootout "$target"; fi
        exit 0 ;;
    status)
        stat -f '%i %Sm %z' "$trigger"
        launchctl print "$target" | grep -E 'state =|runs =|last exit code|taplaunch-test.txt'
        tail -n 10 "$dir/events.log" "$dir/errors.log"
        exit 0 ;;
    start) ;;
    *) echo 'Usage: scripts/chrome-test.sh start|status|stop'; exit 1 ;;
esac
if launchctl print "$target" >/dev/null 2>&1; then exec "$0" status; fi
test -f "$trigger"
test "$(plutil -extract CFBundleIdentifier raw '/Applications/Google Chrome.app/Contents/Info.plist')" = com.google.Chrome
scripts/build.sh
mkdir -p "$dir"
cp .build/probe "$dir/probe"
echo '{"version":1,"actions":[{"id":"taplaunch-test","name":"TapLaunch Test","mode":"open","enabled":true,"bundleIDs":["com.google.Chrome"],"debounceSeconds":10}]}' > "$dir/config.json"
p="$dir/$label.plist"
plutil -create xml1 "$p"
plutil -insert Label -string "$label" "$p"
plutil -insert ProgramArguments -array "$p"
plutil -insert ProgramArguments.0 -string "$dir/probe" "$p"
plutil -insert ProgramArguments.1 -string watch "$p"
plutil -insert ProgramArguments.2 -string taplaunch-test "$p"
plutil -insert ProgramArguments.3 -string "$trigger" "$p"
plutil -insert WatchPaths -array "$p"
plutil -insert WatchPaths.0 -string "$trigger" "$p"
plutil -insert ThrottleInterval -integer 10 "$p"
plutil -insert StandardOutPath -string "$dir/events.log" "$p"
plutil -insert StandardErrorPath -string "$dir/errors.log" "$p"
plutil -lint "$p"
touch "$dir/events.log" "$dir/errors.log"
"$dir/probe" arm taplaunch-test "$trigger"
launchctl bootstrap "$domain" "$p"
launchctl print "$target" >/dev/null
