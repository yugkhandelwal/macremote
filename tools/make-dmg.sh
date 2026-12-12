#!/bin/sh
# Builds dist/MacRemote-<version>.dmg: the Release app beside an Applications shortcut, on a background
# that says to drag one onto the other. The first run asks to let this script control Finder, which
# arranges the window.
# Run: tools/make-dmg.sh   (needs the MacRemote Local Signing certificate; see tools/make-signing-cert.sh)
set -eu
cd "$(dirname "$0")/.."
root=$(pwd)

work=$(mktemp -d "${TMPDIR:-/tmp}/macremote-dmg.XXXXXX")
mountpoint=""
cleanup() {
  [ -n "$mountpoint" ] && hdiutil detach "$mountpoint" -quiet -force 2>/dev/null || true
  rm -rf "$work"
}
trap cleanup EXIT

echo "Building MacRemote (Release)…"
xcodebuild -project apps/mac-agent/MacRemote/MacRemote.xcodeproj -scheme MacRemote \
  -configuration Release -destination 'generic/platform=macOS' -derivedDataPath "$work/build" \
  build >"$work/build.log" 2>&1 || { tail -30 "$work/build.log"; echo "Build failed."; exit 1; }
app="$work/build/Build/Products/Release/MacRemote.app"
codesign --verify --deep --strict "$app"
version=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$app/Contents/Info.plist")
archs=$(lipo -archs "$app/Contents/MacOS/MacRemote")
echo "  MacRemote $version ($archs)"

echo "Preparing the disk image…"
stage="$work/stage"
mkdir -p "$stage/.background"
ditto "$app" "$stage/MacRemote.app"
ln -s /Applications "$stage/Applications"
swift tools/dmg-background.swift "$work" >/dev/null
tiffutil -cathidpicheck "$work/background.png" "$work/background@2x.png" -out "$stage/.background/background.tiff" 2>/dev/null

volume="MacRemote"
if [ -d "/Volumes/$volume" ]; then
  echo "A disk named $volume is already open. Eject it in Finder and run this again."
  exit 1
fi
hdiutil create -quiet -srcfolder "$stage" -volname "$volume" -fs HFS+ -format UDRW -size 200m "$work/rw.dmg"
mountpoint="/Volumes/$volume"
hdiutil attach -quiet -readwrite -noverify -noautoopen "$work/rw.dmg"

echo "Arranging the window…"
osascript <<APPLESCRIPT
tell application "Finder"
  tell disk "$volume"
    open
    set current view of container window to icon view
    set toolbar visible of container window to false
    set statusbar visible of container window to false
    set the bounds of container window to {200, 120, 840, 568}
    set viewOptions to the icon view options of container window
    set arrangement of viewOptions to not arranged
    set icon size of viewOptions to 128
    set text size of viewOptions to 13
    set background picture of viewOptions to file ".background:background.tiff"
    set position of item "MacRemote.app" of container window to {170, 200}
    set position of item "Applications" of container window to {470, 200}
    update without registering applications
    delay 1
    close
  end tell
end tell
APPLESCRIPT

# The disk's own icon goes on after Finder is done: Finder's layout pass removes it otherwise.
cp apps/mac-agent/MacRemote/MacRemote/AppIcon.icns "$mountpoint/.VolumeIcon.icns"
SetFile -a V "$mountpoint/.VolumeIcon.icns"
SetFile -a C "$mountpoint"
sync
rm -rf "$mountpoint/.fseventsd" "$mountpoint/.Trashes" 2>/dev/null || true
hdiutil detach "$mountpoint" -quiet
mountpoint=""

mkdir -p dist
output="$root/dist/MacRemote-$version.dmg"
rm -f "$output"
hdiutil convert -quiet "$work/rw.dmg" -format UDZO -imagekey zlib-level=9 -o "$output"
codesign --sign "MacRemote Local Signing" "$output"
hdiutil verify -quiet "$output"
echo "Built $output ($(du -h "$output" | cut -f1 | tr -d ' '))"
