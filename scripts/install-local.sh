#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
name="Ghostty Plus.app"
src="macos/build/ReleaseLocal/$name"
dst="/Applications/$name"
lsregister=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
scripts/verify-local.sh "$src"
if [[ -e "$dst" || -L "$dst" ]]; then
    [[ ! -L "$dst" && $(plutil -extract CFBundleIdentifier raw "$dst/Contents/Info.plist") == com.walter.ghostty ]]
    if pgrep -f "^/Applications/Ghostty Plus.app/Contents/MacOS/ghostty" >/dev/null; then
        echo "Quit Ghostty Plus before upgrading." >&2
        exit 1
    fi
fi
stage=$(mktemp -d /Applications/.ghostty-plus.XXXXXXXX)
ditto "$src" "$stage/$name"
scripts/verify-local.sh "$stage/$name"
if [[ -e "$dst" ]]; then
    backup="$HOME/Library/Application Support/com.walter.ghostty/Backups"
    mkdir -p "$backup"
    archive=$(mktemp -d "$backup/XXXXXXXX")
    ditto -c -k --keepParent "$dst" "$archive/Previous.zip"
    unzip -tq "$archive/Previous.zip"
fi
restore() {
    if [[ -d "$stage/previous" ]]; then
        if [[ -e "$dst" ]]; then mv "$dst" "$stage/failed"; fi
        mv "$stage/previous" "$dst"
    fi
    exit 1
}
trap restore ERR INT TERM
if [[ -e "$dst" ]]; then mv "$dst" "$stage/previous"; fi
mv "$stage/$name" "$dst"
scripts/verify-local.sh "$dst"
trap - ERR INT TERM
# Keep only the verified installation and the compressed rollback copy.
retire_bundle() {
    # Launch Services can rediscover an extensionless bundle by its Contents.
    # Keep the files recoverable without leaving a launchable app in Trash.
    mv "$1/Contents" "$1/Contents.retired"
    /usr/bin/trash "$1"
}
if [[ -d "$stage/previous" ]]; then retire_bundle "$stage/previous"; fi
if cmp -s "$src/Contents/MacOS/ghostty" "$dst/Contents/MacOS/ghostty"; then
    # Launch Services can follow a registered .app into the Trash, even
    # when Finder renames it. Retire the build without a bundle extension.
    "$lsregister" -u "$PWD/$src" || echo "Could not unregister build copy" >&2
    mv "$src" "$stage/Ghostty Plus build"
    retire_bundle "$stage/Ghostty Plus build"
fi
rmdir "$stage"
"$lsregister" -f "$dst"
echo "$dst"
