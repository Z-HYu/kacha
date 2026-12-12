#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
region_test_binary=$(mktemp /tmp/kacha-regions.XXXXXX)
trap 'rm -f "$region_test_binary"' EXIT
swiftc packages/native_capture_kit/macos/native_capture_kit/Sources/native_capture_kit/CaptureRegionGeometry.swift \
  packages/native_capture_kit/macos/native_capture_kit/Sources/native_capture_kit/CaptureRegionDetector.swift \
  tests/native_capture_regions.swift -o "$region_test_binary"
"$region_test_binary"
