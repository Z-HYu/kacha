#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
live_test_binary=$(mktemp /tmp/kacha-live.XXXXXX)
trap 'rm -f "$live_test_binary"' EXIT
swiftc packages/native_capture_kit/macos/native_capture_kit/Sources/native_capture_kit/ScrollStitcher.swift \
  packages/native_capture_kit/macos/native_capture_kit/Sources/native_capture_kit/GIFWriter.swift \
  tests/native_live_capture.swift -o "$live_test_binary"
"$live_test_binary"
