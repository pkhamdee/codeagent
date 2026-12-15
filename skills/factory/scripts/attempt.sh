#!/usr/bin/env bash
# attempt.sh <clone> <key>          count one more run of this stage or ticket, and one more run
#                                   of the product. Prints "ATTEMPT <n> of <max> (run <r> of <max_runs>)".
#                                   Exit 3 with "EXHAUSTED ..." when either cap is spent: the
#                                   conductor must not start the runner.
#                                   Also EXHAUSTED when the last two attempts failed the gate the
#                                   same way: a third would repeat them.
# attempt.sh <clone> clear <key> "<the human's words>"
#                                   forget a key's count, after a checkpoint revision or the human's
#                                   go-ahead. Their words are kept in the ledger as cleared.<key>.
# attempt.sh <clone> unblock        forget every count (the human says carry on)
#
# The caps are factory.toml max_attempts (per stage or ticket) and max_runs (per product). They are
# counted here, in code, so a long run cannot lose track of them. A counted attempt also starts its
# clock in metrics.sh.
set -uo pipefail
. "$(dirname "$0")/lib.sh"
clone=${1:?usage: attempt.sh <clone> <key> | clear <key> <words> | unblock}; key=${2:?usage}
case "$key" in
  clear) k=${3:?usage: attempt.sh <clone> clear <key> "<the human's words>"}
         [ -n "${4:-}" ] || die "clearing a count needs the human's go-ahead: attempt.sh <clone> clear $k \"<their words>\""
         ledger "$clone" set "cleared.$k" "$4"
         ledger "$clone" del "attempts.$k"; ledger "$clone" del "attempts.$k.failed"
         rm -f "$clone/.factory/out/gate-fail.${k/:/-}"; exit 0 ;;
  unblock) grep -v -E '^(attempts\.|runs=)' "$clone/.factory/ledger" > "$clone/.factory/ledger.tmp" || true
           mv "$clone/.factory/ledger.tmp" "$clone/.factory/ledger"; rm -f "$clone"/.factory/out/gate-fail.*; echo "counts cleared"; exit 0 ;;
esac
require_reviewed
max=$(cfg max_attempts 3); maxruns=$(cfg max_runs 60)
case "$(rigor "$clone")" in static|low) max=$(( max < $(cfg low_rigor_max_attempts 2) ? max : $(cfg low_rigor_max_attempts 2) )) ;; esac
n=$(( $(ledger "$clone" get "attempts.$key" || echo 0) + 0 )); r=$(( $(ledger "$clone" get runs || echo 0) + 0 ))
if [ "$n" -ge "$max" ]; then echo "EXHAUSTED $key: $max attempts used. Stop the line (a build ticket: give it up) and tell the human."; exit 3; fi
if [ "$r" -ge "$maxruns" ]; then echo "EXHAUSTED run budget: $maxruns runs used on this product. Stop the line and tell the human (attempt.sh <clone> unblock continues)."; exit 3; fi
# What the last attempt left behind (gate.sh writes it), without what differs on every run.
g=${key/:/-}; case "$key" in verify:*) g=verify ;; esac   # gate.sh writes one failure file per stage, ticket aside
f="$clone/.factory/out/gate-fail.$g"; now=""
[ -s "$f" ] && now=$(sed -E 's/[0-9a-f]{7,40}//g; s/[0-9]+(\.[0-9]+)? ?(ms|s|sec|seconds)([^a-z]|$)/\3/g; s/[0-9]+:[0-9]+(:[0-9.]+)?//g; s#(/private)?(/tmp|/var/folders)/[^ ]*##g' "$f" | cksum | tr ' ' -)
if [ -n "$now" ] && [ "$now" = "$(ledger "$clone" get "attempts.$key.failed")" ]; then
  echo "EXHAUSTED $key: the last two attempts failed the gate the same way. Stop the line (a build ticket: give it up) and tell the human."; exit 3
fi
ledger "$clone" set "attempts.$key.failed" "$now"; rm -f "$f"
ledger "$clone" set "attempts.$key" $((n + 1)); ledger "$clone" set runs $((r + 1))
bash "$(dirname "$0")/metrics.sh" "$clone" start "$key"   # the conductor records the end (metrics.sh end)
echo "ATTEMPT $((n + 1)) of $max (run $((r + 1)) of $maxruns)"
