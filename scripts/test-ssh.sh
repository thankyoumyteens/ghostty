#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
temp=$(mktemp -d)
trap 'rm -rf "$temp"' EXIT
swiftc -O -module-cache-path .zig-cache/swift macos/Sources/Features/SSHManager/{SSHLibrary,SSHStore,SSHImport}.swift scripts/tests/main.swift -o "$temp/test"
"$temp/test" "$@"
/usr/bin/python3 scripts/tests/reconnect.py "$temp/test"
