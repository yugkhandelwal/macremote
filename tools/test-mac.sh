#!/bin/sh
# Runs the Mac app's file-safety and Phone View tests without Xcode's test runner.
set -e
cd "$(dirname "$0")/../apps/mac-agent/MacRemote"
out="${TMPDIR:-/tmp}/macremote-tests"
swiftc -enable-bare-slash-regex -o "$out" MacRemote/SharedFolders.swift MacRemote/Identity.swift MacRemote/PhoneView.swift MacRemote/WebPush.swift MacRemote/WatchJudge.swift MacRemote/Updater.swift MacRemote/LinkReport.swift MacRemote/PointerCheck.swift Tests/SharedFolders/main.swift
"$out"
