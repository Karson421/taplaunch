#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
scripts/build.sh
dir=$(mktemp -d "$PWD/.build/"taplaunch.XXXXXXXX)
id="local.taplaunch.fixture.${dir##*.}"
app="$dir/Fixture.app"
mkdir -p "$app/Contents/MacOS"
trap 'rm -rf "$dir"' EXIT
cp .build/probe "$dir/"
cat > "$dir/main.swift" <<'SWIFT'
import AppKit
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let marker = Bundle.main.bundleURL.deletingLastPathComponent().appendingPathComponent("running")
let observer = NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: nil) { _ in
    try? FileManager.default.removeItem(at: marker)
}
Timer.scheduledTimer(withTimeInterval: 30, repeats: false) { _ in NSApplication.shared.terminate(nil) }
try Data().write(to: marker)
app.run()
SWIFT
swiftc -module-cache-path .build/modules "$dir/main.swift" -o "$app/Contents/MacOS/Fixture"
file="$app/Contents/Info.plist"
plutil -create xml1 "$file"
plutil -insert CFBundleIdentifier -string "$id" "$file"
plutil -insert CFBundleExecutable -string Fixture "$file"
plutil -insert CFBundlePackageType -string APPL "$file"
plutil -insert LSUIElement -bool YES "$file"
codesign -s - "$app"
register=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
"$register" -f "$app"
trap '"$register" -u "$app"; rm -rf "$dir"' EXIT
cd "$dir"
echo '{"version":1,"actions":[{"id":"fixture","name":"Fixture","enabled":true,"mode":"close","bundleIDs":["'$id'"],"debounceSeconds":1}]}' > config.json
waitFor() {
    for i in {1..50}; do
        if [[ $1 == up && -f running || $1 == down && ! -f running ]]; then return; fi
        sleep 0.1
    done
    exit 1
}
open "$app"
waitFor up
./probe live fixture
waitFor down
sleep 2
sed -i '' 's/"mode":"close"/"mode":"open"/' config.json
./probe live fixture
waitFor up
sleep 2
sed -i '' 's/"mode":"open"/"mode":"close"/' config.json
./probe live fixture
for i in {1..50}; do
    if [[ ! -f running ]]; then echo '测试 App 已正常退出'; exit 0; fi
    sleep 0.1
done
exit 1
