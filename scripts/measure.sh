#!/bin/bash
# Checks dist/Daykeep.app against the budget on three years of data, in a folder of its own.
# Takes about 30 seconds. Pass a folder to reuse its data.
# Keep the mouse away from the window: moving over cards is work, so it counts as CPU and memory.
set -euo pipefail
cd "$(dirname "$0")/.."
export DAYKEEP_HOME="${1:-$(mktemp -d)}"
[[ -f "$DAYKEEP_HOME/Support/daykeep.sqlite" ]] || DAYKEEP_SAMPLE_HOME="$DAYKEEP_HOME" scripts/test.sh --filter writeSampleHome > /dev/null
# macOS checks a new binary the first time it runs (about 0.4 s, once per install), so run it once before measuring.
dist/Daykeep.app/Contents/MacOS/Daykeep 2> /dev/null & WARM=$!; sleep 3; kill $WARM; wait $WARM 2>/dev/null || true
dist/Daykeep.app/Contents/MacOS/Daykeep 2> /dev/null & PID=$!
trap 'kill $PID 2>/dev/null || true' EXIT
sleep 14 # past the first ten seconds, when macOS does its own start-up work
cpu() { ps -o time= -p $PID | awk -F: '{print $1 * 60 + $2}'; }
A=$(cpu); sleep 10; B=$(cpu)
MEMORY=$(footprint -p $PID | awk '/Footprint/{print $5; exit}')
LAUNCH=$(/usr/bin/log show --last 1m --predicate "processID == $PID AND subsystem == 'com.daykeep.app'" --style compact | sed -nE 's/.*Ready ([0-9]+) ms.*/\1/p')
SIZE=$(du -m dist/Daykeep-"$(cat VERSION)".zip | cut -f1)
FAILED=0
check() { if awk "BEGIN{exit !($2 <= $3)}"; then R=ok; else R=OVER; FAILED=1; fi; printf '%-24s %6s %-3s (budget %s) %s\n' "$1" "$2" "$4" "$3" "$R"; }
check "Memory, window open" "$MEMORY" 60 MB
check "Idle CPU" "$(awk "BEGIN{print ($B - $A) * 10}")" 0.5 %
check "Launch to first board" "${LAUNCH:-9999}" 500 ms
check "Download" "$SIZE" 10 MB
exit $FAILED
