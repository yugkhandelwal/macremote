#!/bin/sh
set -eu
cd "$(dirname "$0")"
repo_root="$(cd ../.. && pwd)"
mkdir -p "$repo_root/.build/clang-cache"
CLANG_MODULE_CACHE_PATH="$repo_root/.build/clang-cache" swift build \
  --disable-sandbox \
  --cache-path "$repo_root/.build/swiftpm-cache" \
  --config-path "$repo_root/.build/swiftpm-config" \
  --scratch-path "$repo_root/.build/webrtc-spike"
DYLD_FRAMEWORK_PATH="$repo_root/.build/webrtc-spike/artifacts/webrtc/WebRTC/WebRTC.xcframework/macos-x86_64_arm64" \
  "$repo_root/.build/webrtc-spike/out/Products/Debug/MacRemoteWebRTCSpike"
