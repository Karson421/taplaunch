#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
scripts/build.sh
dir=$(mktemp -d)
trap 'rm -rf "$dir"' EXIT
cp .build/{config.json,probe} "$dir/"
cd "$dir"
./probe generate
plutil -lint -- *.plist
test "$(./probe plan work-mode)" = "open com.meta.endo com.google.Chrome"
test "$(./probe plan work-mode com.google.Chrome)" = "open com.meta.endo com.google.Chrome"
test "$(./probe plan work-mode com.meta.endo com.google.Chrome)" = "open com.meta.endo com.google.Chrome"
test "$(./probe plan open-muse com.meta.endo)" = "open com.meta.endo"
test "$(./probe plan close-chrome com.google.Chrome)" = "close com.google.Chrome"
reject() {
    if ./probe simulate "$1" 2>/dev/null; then echo "错误放行 $1"; exit 1; fi
}
reject ../escape
reject unknown
sed -i '' 's/"mode": "close"/"mode": "toggle"/' config.json
reject close-chrome
sed -i '' 's/"mode": "toggle"/"mode": "close"/' config.json
test "$(./probe simulate open-muse)" = "skip open-muse"
echo 1 > open-muse.txt
echo 1 > work-mode.txt
for i in {1..12}; do ./probe simulate open-muse > "$i.log" & done
wait
test "$(grep -h '^event open-muse$' *.log | wc -l)" -eq 1
test "$(grep -h '^skip open-muse$' *.log | wc -l)" -eq 11
test "$(./probe simulate work-mode)" = "event work-mode"
sed -i '' 's/"enabled": true/"enabled": false/g' config.json
reject open-muse
sed -i '' 's/"enabled": false/"enabled": true/g;s/close-chrome/open-muse/' config.json
reject open-muse
echo '{}' > config.json
reject open-muse
echo '本地检查通过'
