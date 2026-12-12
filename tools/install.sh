#!/bin/sh
# Builds MacRemote in Release mode, checks its signature, and installs it in /Applications.
#   tools/install.sh           build, check and install (quits a running MacRemote first)
#   tools/install.sh --check   build and check only; installs nothing
# Needs the "MacRemote Local Signing" certificate (tools/make-signing-cert.sh). Keeping that one
# signature is what lets macOS remember Screen Recording and Accessibility across updates.
set -eu
cd "$(dirname "$0")/.."

check_only=false
[ "${1:-}" = "--check" ] && check_only=true

build=$(mktemp -d "${TMPDIR:-/tmp}/macremote-release.XXXXXX")
trap 'rm -rf "$build"' EXIT

echo "Building MacRemote (Release)…"
xcodebuild -project apps/mac-agent/MacRemote/MacRemote.xcodeproj -scheme MacRemote \
  -configuration Release -destination 'platform=macOS' -derivedDataPath "$build" \
  build >"$build/build.log" 2>&1 || { tail -30 "$build/build.log"; echo "Build failed."; exit 1; }
app="$build/Build/Products/Release/MacRemote.app"

echo "Checking the app…"
codesign --verify --deep --strict "$app"
signer=$(codesign -dvv "$app" 2>&1 | sed -n 's/^Authority=//p' | head -1)
[ "$signer" = "MacRemote Local Signing" ] || { echo "Signed by '$signer', expected MacRemote Local Signing."; exit 1; }
codesign -d -r- "$app" 2>/dev/null | grep -q 'certificate leaf' || { echo "The signature doesn't pin the certificate."; exit 1; }
[ -f "$app/Contents/Resources/AppIcon.icns" ] || { echo "The app icon is missing."; exit 1; }
for key in NSScreenCaptureUsageDescription CFBundleIconFile CFBundleShortVersionString; do
  /usr/libexec/PlistBuddy -c "Print :$key" "$app/Contents/Info.plist" >/dev/null || { echo "Info.plist lacks $key."; exit 1; }
done
version=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$app/Contents/Info.plist")
echo "  signed by MacRemote Local Signing, version $version"

if $check_only; then
  echo "Release build checks passed. Nothing was installed."
  exit 0
fi

if pgrep -xq MacRemote; then
  echo "Quitting the running MacRemote…"
  osascript -e 'tell application id "com.yugkhandelwal.MacRemote" to quit' >/dev/null 2>&1 || true
  for _ in 1 2 3 4 5 6 7 8 9 10; do pgrep -xq MacRemote || break; sleep 0.5; done
  pgrep -xq MacRemote && { echo "MacRemote is still running. Quit it from its menu bar icon, then run this again."; exit 1; }
fi

target=/Applications/MacRemote.app
staging=/Applications/.MacRemote.installing.app
rm -rf "$staging"
ditto "$app" "$staging"
rm -rf "$target"
mv "$staging" "$target"
codesign --verify --deep --strict "$target"
echo "Installed $target ($version)."
open "$target"
