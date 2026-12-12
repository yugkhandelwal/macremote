#!/bin/sh
# Runs the Mac app's file-safety tests without Xcode's test runner.
set -e
cd "$(dirname "$0")/../apps/mac-agent/MacRemote"
out="${TMPDIR:-/tmp}/macremote-tests"
swiftc -o "$out" MacRemote/SharedFolders.swift MacRemote/Identity.swift Tests/SharedFolders/main.swift
"$out"
