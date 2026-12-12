#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
scroll_test_binary=$(mktemp /tmp/kacha-scroll.XXXXXX)
trap 'rm -f "$scroll_test_binary"' EXIT
swiftc packages/native_capture_kit/macos/native_capture_kit/Sources/native_capture_kit/AutomaticScroll.swift tests/automatic_scroll.swift -o "$scroll_test_binary"
"$scroll_test_binary"
