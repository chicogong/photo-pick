#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
# Heuristic guard. A read error must never count as a clean scan.
forbidden='PHAsset(Change|Creation)Request|PHCollectionListChangeRequest|deleteAssets|deleteAssetCollections|removeItem|requestContentEditingInput|PHContentEditingOutput|CGEventPost|URLSession|Process[[:space:]]*\('
if grep -rInE "$forbidden" App Sources; then
  echo 'Forbidden mutation, automation or upload primitive found' >&2
  exit 1
else
  status=$?
  [[ "$status" == 1 ]] || exit "$status"
fi
printf 'Safety source scan passed.\n'
