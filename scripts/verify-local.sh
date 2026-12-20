#!/bin/bash
set -euo pipefail
app=$1
plist="$app/Contents/Info.plist"
[[ $(plutil -extract CFBundleIdentifier raw "$plist") == com.walter.ghostty ]]
[[ $(plutil -extract SUEnableAutomaticChecks raw "$plist") == false ]]
[[ -x "$app/Contents/MacOS/ghostty" && -d "$app/Contents/Resources/ghostty" ]]
codesign --verify --deep --strict --verbose=1 "$app"
