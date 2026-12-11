#!/bin/sh
set -eu
cd "$(dirname "$0")"
repo_root="$(cd ../.. && pwd)"
sh run.sh
demo_token="$(openssl rand -hex 16)"
MACREMOTE_DEMO_TOKEN="$demo_token" node lan-demo-server.mjs &
server_pid=$!
trap 'kill "$server_pid" 2>/dev/null || true' EXIT INT TERM
sleep 1
MACREMOTE_DEMO_TOKEN="$demo_token" \
DYLD_FRAMEWORK_PATH="$repo_root/.build/webrtc-spike/artifacts/webrtc/WebRTC/WebRTC.xcframework/macos-x86_64_arm64" \
  "$repo_root/.build/webrtc-spike/out/Products/Debug/MacRemoteWebRTCSpike" --lan
