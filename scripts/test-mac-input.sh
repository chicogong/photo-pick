#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build
swiftc -swift-version 5 Tests/MacInput/HoldProbe.swift \
    App/Library/{HeldMarker,ReviewPreferences}.swift App/Platform/{KeyboardHandler,ReviewMouse}.swift \
    Sources/PhotoPickCore/{Browsing,MarkPull,Review}.swift -o .build/hold-probe
.build/hold-probe
