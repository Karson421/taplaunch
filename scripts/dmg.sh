#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
codesign --verify --deep --strict dist/TapLaunch.app
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
ditto dist/TapLaunch.app "$stage/TapLaunch.app"
ln -s /Applications "$stage/Applications"
hdiutil create -quiet -ov -format UDZO -volname TapLaunch -srcfolder "$stage" dist/TapLaunch.dmg
hdiutil verify dist/TapLaunch.dmg
