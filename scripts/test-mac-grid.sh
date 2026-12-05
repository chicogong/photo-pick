#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build
swiftc -O -swift-version 5 Tests/MacGrid/Probe.swift App/Browser/{ThumbnailGrid,PhotosGuideButton}.swift \
    Sources/PhotoPickCore/{GridRows,Review}.swift -o .build/grid-probe
.build/grid-probe
