#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
scripts/build.sh
dir=$(mktemp -d /private/tmp/taplaunch.XXXXXXXX)
label="local.taplaunch.metadata.${dir##*.}"
domain="gui/$(id -u)"
cleanup() {
    if launchctl print "$domain/$label" >/dev/null 2>&1; then
        launchctl bootout "$domain/$label" || exit 1
    fi
    rm -rf "$dir"
}
trap cleanup EXIT
cp .build/probe "$dir/"
file="$dir/test.plist"
plutil -create xml1 "$file"
plutil -insert Label -string "$label" "$file"
plutil -insert ProgramArguments -array "$file"
plutil -insert ProgramArguments.0 -string "$dir/probe" "$file"
plutil -insert ProgramArguments.1 -string metadata "$file"
plutil -insert ProgramArguments.2 -string "${1:?请提供已有触发文件的绝对路径}" "$file"
plutil -insert StandardOutPath -string "$dir/out" "$file"
plutil -insert StandardErrorPath -string "$dir/err" "$file"
plutil -insert RunAtLoad -bool YES "$file"
plutil -lint "$file"
launchctl bootstrap "$domain" "$file"
launchctl print "$domain/$label" >/dev/null
for i in {1..50}; do
    if [[ -s "$dir/out" || -s "$dir/err" ]]; then break; fi
    sleep 0.2
done
cat "$dir/err" "$dir/out"
grep -qx metadata-ok "$dir/out"
