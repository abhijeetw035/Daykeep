#!/bin/bash
# Checks the layer rule, then runs the tests. Extra arguments go to `swift test`.
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/env.sh
if grep -rnE '^\s*(@\w+ )?import ' Sources/DaykeepDomain | grep -vE 'import Foundation$'; then
  echo "DaykeepDomain may import Foundation only"; exit 1
fi
swift test "${TEST_FLAGS[@]}" "$@"
