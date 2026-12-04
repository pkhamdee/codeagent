#!/usr/bin/env bash
# attempt.sh <clone> <key>          count one more run of this stage or ticket, and one more run
#                                   of the product. Prints "ATTEMPT <n> of <max> (run <r> of <max_runs>)".
#                                   Exit 3 with "EXHAUSTED ..." when either cap is spent: the
#                                   conductor must not start the runner.
# attempt.sh <clone> clear <key>    forget a key's count (after a checkpoint revision, or a human's go-ahead)
# attempt.sh <clone> unblock        forget every count (the human says carry on)
#
# The caps are factory.toml max_attempts (per stage or ticket) and max_runs (per product). They are
# counted here, in code, so a long run cannot lose track of them.
set -uo pipefail
. "$(dirname "$0")/lib.sh"
clone=${1:?usage: attempt.sh <clone> <key> | clear <key> | unblock}; key=${2:?usage}
case "$key" in
  clear) ledger "$clone" del "attempts.${3:?usage: attempt.sh <clone> clear <key>}"; exit 0 ;;
  unblock) grep -v -E '^(attempts\.|runs=)' "$clone/.factory/ledger" > "$clone/.factory/ledger.tmp" || true
           mv "$clone/.factory/ledger.tmp" "$clone/.factory/ledger"; echo "counts cleared"; exit 0 ;;
esac
require_reviewed
max=$(cfg max_attempts 3); maxruns=$(cfg max_runs 60)
n=$(( $(ledger "$clone" get "attempts.$key" || echo 0) + 0 )); r=$(( $(ledger "$clone" get runs || echo 0) + 0 ))
if [ "$n" -ge "$max" ]; then echo "EXHAUSTED $key: $max attempts used. Stop the line (a build ticket: give it up) and tell the human."; exit 3; fi
if [ "$r" -ge "$maxruns" ]; then echo "EXHAUSTED run budget: $maxruns runs used on this product. Stop the line and tell the human (attempt.sh <clone> unblock continues)."; exit 3; fi
ledger "$clone" set "attempts.$key" $((n + 1)); ledger "$clone" set runs $((r + 1))
echo "ATTEMPT $((n + 1)) of $max (run $((r + 1)) of $maxruns)"
