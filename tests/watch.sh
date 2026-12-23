#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
scripts/build.sh
dir=$(mktemp -d /private/tmp/taplaunch.XXXXXXXX)
domain="gui/$(id -u)"
labels=()
cleanup() {
    local failed=0
    for label in "${labels[@]}"; do
        if launchctl print "$domain/$label" >/dev/null 2>&1; then
            launchctl bootout "$domain/$label" || failed=1
        fi
    done
    if ((failed)); then echo "请检查残留服务 $dir"; exit 1; fi
    if [[ -s "$dir/errors.log" ]]; then cat "$dir/errors.log"; rm -rf "$dir"; exit 1; fi
    rm -rf "$dir"
}
trap cleanup EXIT
trap 'exit 1' INT TERM
cp .build/{probe,config.json} "$dir/"
cd "$dir"
./probe generate
for file in *.plist; do
    plutil -lint "$file"
    label=$(plutil -extract Label raw "$file")
    labels+=("$label")
    launchctl bootstrap "$domain" "$dir/$file"
    launchctl print "$domain/$label" >/dev/null
done
touch events.log
sleep 11
if grep -q "^event " events.log; then echo "注册时意外触发"; cat events.log; exit 1; fi
trigger() {
    echo "event $1" >> expected
    echo "$RANDOM" > "$1.txt"
    for i in {1..60}; do
        if grep '^event ' events.log | cmp -s expected -; then return; fi
        sleep 0.2
    done
    cat events.log
    echo "事件与预期不符：$1"
    exit 1
}
trigger open-muse
trigger close-chrome
trigger work-mode
launchctl bootout "$domain/$(plutil -extract Label raw close-chrome.plist)"
echo 1 > close-chrome.txt
sleep 11
trigger work-mode
trigger open-muse
sleep 1
cat events.log
grep '^event ' events.log | diff -u expected -
echo 'launchd 隔离检查通过'
