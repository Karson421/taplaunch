#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ $# != 3 || ( $1 != --local && $1 != --sign ) || -z $3 || $3 == */* ]]; then
    echo 'Usage: scripts/shortcut.sh --local|--sign ACTION_ID "Shortcut Name"' >&2
    exit 1
fi
mkdir -p .build
dir=$(mktemp -d "$PWD/.build/shortcut.XXXXXXXX")
trap 'rm -rf "$dir"' EXIT
swiftc -enable-bare-slash-regex -module-cache-path .build/modules scripts/shortcut.swift -o "$dir/generate"
input="$dir/$3.shortcut"
"$dir/generate" "$2" "$3" "$input"
plutil -lint "$input"
if [[ $1 == --sign ]]; then
    output="shortcuts/$3.shortcut"
    if [[ -e "$output" ]]; then echo "File already exists: $output" >&2; exit 1; fi
    mkdir "$dir/signed"
    echo 'Requesting Apple validation for the shortcut copy'
    /usr/bin/shortcuts sign --mode anyone --input "$input" --output "$dir/signed/$3.shortcut"
    input="$dir/signed/$3.shortcut"
else
    output=".build/$3.unsigned.shortcut"
fi
test -s "$input"
ln "$input" "$output"
echo "$output"
