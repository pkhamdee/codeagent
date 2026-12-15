#!/usr/bin/env bash
# timer.sh [minutes]   sleep for the stage timeout (factory.toml stage_timeout_min), then print TIMEOUT.
# The conductor starts it in the background beside a stage runner; if it finishes first, the runner
# has overrun and the conductor stops it.
. "$(dirname "$0")/lib.sh"
m=${1:-$(cfg stage_timeout_min 90)}
sleep $((m * 60)); echo "TIMEOUT after $m minutes"
