#!/usr/bin/env bash
# Export the four documentation screenshots from scripts/test-simulator.sh.
set -euo pipefail
cd "$(dirname "$0")/.."
[[ $# == 1 && -d "$1" ]] || {
  echo 'Usage: ./scripts/export-screenshots.sh DerivedData/fixture.XXXXXX/Review.xcresult' >&2
  exit 2
}
result=$1
xcrun xcresulttool get test-results summary --path "$result" |
  jq -e '.passedTests > 0 and .failedTests == 0 and
         ([.devicesAndConfigurations[].device.platform] | unique == ["iOS Simulator"])' >/dev/null
mkdir -p DerivedData
stage=$(mktemp -d DerivedData/.screenshots.XXXXXX)
trap 'rm -r "$stage"' EXIT
xcrun xcresulttool export attachments --path "$result" --output-path "$stage/attachments" >/dev/null

for pair in showcase-review:review showcase-grid:grid settings:settings showcase-pending:pending; do
  prefix=${pair%:*}
  target=${pair#*:}
  file=$(jq -er --arg prefix "${prefix}_0_" '
    [.[] | select(.testIdentifier == "ScreenTests/testScreeningOnFreshSimulator()")
         | .attachments[]
         | select(.deviceName == "PhotoPick Test" and (.isAssociatedWithFailure == false))
         | select(.suggestedHumanReadableName | startswith($prefix)) | .exportedFileName]
    | if length == 1 then .[0] else error("Expected one " + $prefix + " attachment") end
  ' "$stage/attachments/manifest.json")
  [[ "$file" != */* && "$file" == *.png ]]
  sips -Z 1280 -s format jpeg -s formatOptions 85 "$stage/attachments/$file" \
    --out "$stage/iphone-$target.jpg" >/dev/null
done
mv "$stage"/iphone-*.jpg docs/images/
