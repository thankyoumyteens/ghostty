#!/bin/bash
set -euo pipefail
app=$1
plist="$app/Contents/Info.plist"
[[ $(plutil -extract CFBundleIdentifier raw "$plist") == com.walter.ghostty ]]
[[ $(plutil -extract SUEnableAutomaticChecks raw "$plist") == false ]]
[[ -x "$app/Contents/MacOS/ghostty" && -d "$app/Contents/Resources/ghostty" ]]
if plutil -extract NSDockTilePlugIn raw "$plist" >/dev/null 2>&1 ||
    [[ -e "$app/Contents/PlugIns/DockTilePlugin.plugin" ]]; then
    echo "Unexpected Dock tile extension in $app" >&2
    exit 1
fi
codesign --verify --deep --strict --verbose=1 "$app"
