#!/bin/sh
set -eu
mkdir -p .build/clang-cache .build/probes
CLANG_MODULE_CACHE_PATH="$PWD/.build/clang-cache" swiftc \
  -module-cache-path "$PWD/.build/clang-cache" \
  -framework VideoToolbox -framework CoreVideo -framework CoreMedia \
  tools/h264-probe.swift -o .build/probes/h264-probe
.build/probes/h264-probe
