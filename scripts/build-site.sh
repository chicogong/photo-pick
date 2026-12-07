#!/usr/bin/env bash
# Export only static product material. The source pages also work directly from docs/.
set -euo pipefail
cd "$(dirname "$0")/.."
python3 scripts/check-docs.py >&2
mkdir -p DerivedData
out=$(mktemp -d "$PWD/DerivedData/site.XXXXXX")
mkdir "$out/images"
cp docs/{index.html,en.html,site.css,site.js} "$out/"
cp docs/images/{site-icon.png,mac-review.jpg,iphone-review.jpg,iphone-pending.jpg,iphone-grid.jpg,iphone-settings.jpg} "$out/images/"
echo "$out"
