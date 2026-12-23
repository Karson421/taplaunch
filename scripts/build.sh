#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
mkdir -p .build
swiftc -enable-bare-slash-regex -module-cache-path .build/modules handler/phase0.swift -o .build/probe
cp config.example.json .build/config.json
