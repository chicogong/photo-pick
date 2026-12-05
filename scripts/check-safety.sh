#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
# Heuristic guard; complements code review, not a formal safety proof.
if grep -REn 'PHAssetChangeRequest|deleteAssets[[:space:]]*\(|deleteAssetCollections[[:space:]]*\(|removeItem[[:space:]]*\(|requestContentEditingInput|PHContentEditingOutput|CGEventPost|URLSession|Process\(' App Sources; then
  echo 'Forbidden mutation, automation or upload primitive found' >&2; exit 1
fi
printf 'Safety source scan passed.\n'
