#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
for tool in zig nu xcodebuild gettext msgfmt swiftlint /usr/bin/ruby; do command -v "$tool"; done
expected=$(awk -F'"' '/\.minimum_zig_version =/{print $2;exit}' build.zig.zon)
[[ $(zig version) == "$expected" ]] || { echo "Zig $expected required" >&2; exit 1; }
xcodebuild -version
xcrun --sdk macosx --show-sdk-path
xcrun metal --version
zig build -Demit-macos-app=false -Doptimize=ReleaseFast -Dxcframework-target=native
macos/build.nu --native --configuration ReleaseLocal
scripts/verify-local.sh "macos/build/ReleaseLocal/Ghostty Plus.app"
