#!/usr/bin/env bash
# metrics.sh <clone> start <key>     note when a run of this stage or ticket began. attempt.sh calls
#                                    it; call it yourself only for a run attempt.sh does not count.
# metrics.sh <clone> end <key> <outcome> [tokens] [tool_uses]
#                                    record the run: outcome is pass (landed, or its checkpoint PR
#                                    opened), fail (gate or land failed), or timeout. tokens and
#                                    tool_uses are the runner's, from the Agent tool's usage block
#                                    (subagent_tokens, tool_uses); "-" or nothing when it gave none.
#                                    Minutes are measured here, from start to now.
#                                    A second start with no end between keeps the first as unrecorded.
# metrics.sh <clone> summary         runs, outcomes, tokens, and minutes per stage, the costliest
#                                    keys, and lead time from the first run to the last.
# metrics.sh <clone> line            the same in one line, for /factory status.
# metrics.sh <clone> row <file>      append this product's totals to <file> (learnings/runs.tsv), one
#                                    row per finished run of the line, so retros can compare products.
#
# Rows go to <clone>/.factory/out/metrics.tsv (local, never committed, like the ledger):
# ended(UTC)  key  outcome  minutes  tokens  tool_uses  started(epoch)  ended(epoch)
# Tokens are what the Agent tool reports for the runner. They are a total, so no dollar figure.
set -uo pipefail
. "$(dirname "$0")/lib.sh"
clone=${1:?usage: metrics.sh <clone> start <key> | end <key> <outcome> [tokens] [tool_uses] | summary | line}
cmd=${2:?usage}
f="$clone/.factory/out/metrics.tsv"; mkdir -p "$clone/.factory/out"
row() { [ -s "$f" ] || printf 'ended\tkey\toutcome\tminutes\ttokens\ttool_uses\tstarted_epoch\tended_epoch\n' > "$f"
        local IFS=$'\t'; printf '%s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)	$*" >> "$f"; }
num() { case "${1:-}" in ''|-) echo - ;; *[!0-9,]*) die "not a number: $1" ;; *) echo "${1//,/}" ;; esac; }

case "$cmd" in
  start) key=${3:?usage: metrics.sh <clone> start <key>}
         # A run started and never ended is kept as unrecorded, not lost under the new start.
         old=$(ledger "$clone" get "metrics.start.$key" || true)
         [ -n "$old" ] && row "$key" unrecorded - - - "$old" "$(date +%s)"
         ledger "$clone" set "metrics.start.$key" "$(date +%s)" ;;
  end)   key=${3:?usage: metrics.sh <clone> end <key> <outcome> [tokens] [tool_uses] [duration_ms]}
         outcome=${4:?usage: metrics.sh <clone> end <key> pass|fail|timeout [tokens] [tool_uses] [duration_ms]}
         case "$outcome" in pass|fail|timeout) ;; *) die "outcome must be pass, fail, or timeout: $outcome" ;; esac
         # A runner's usage arrives with its finished notification. Only a timeout has none.
         [ "$outcome" = timeout ] || { [ -n "${5:-}" ] && [ "${5:-}" != - ]; } \
           || die "give the runner's tokens and tool uses (the Agent result's subagent_tokens and tool_uses). Wait for its finished notification; only a timeout records none"
         tokens=$(num "${5:-}") || exit 1; tools=$(num "${6:-}") || exit 1
         now=$(date +%s); start=$(ledger "$clone" get "metrics.start.$key" || true); mins=-
         # Minutes are the runner's own (the Agent result's duration_ms) when given. The clock from
         # attempt.sh to this call also counts the conductor waiting on the human or a notification:
         # bangkok-weather-lite's ticket #13 ran 4 minutes and the clock said 62.
         if [ -n "${7:-}" ] && [ "${7:-}" != - ]; then
           ms=$(num "$7") || exit 1; mins=$(awk -v m="$ms" 'BEGIN{printf "%.1f", m/60000}')
           [ -n "$start" ] || start=-
         elif [ -n "$start" ]; then mins=$(awk -v s="$start" -v e="$now" 'BEGIN{printf "%.1f", (e-s)/60}')
         else start=-; echo "metrics: no start noted for $key, so no minutes" >&2; fi
         row "$key" "$outcome" "$mins" "$tokens" "$tools" "$start" "$now"
         ledger "$clone" del "metrics.start.$key"
         echo "recorded $key $outcome: ${mins} min, ${tokens} tokens" ;;
  summary|line)
         open=$(grep -c '^metrics\.start\.' "$clone/.factory/ledger" 2>/dev/null || true)
         [ -s "$f" ] || { echo "no runs recorded$([ "${open:-0}" -gt 0 ] && echo " ($open started, none ended)")"; exit 0; }
         awk -F'\t' -v mode="$cmd" -v open="${open:-0}" '
           function stage(k) { sub(/:.*/, "", k); return k }
           function dur(m,  h) { h = int(m / 60); return h ? sprintf("%dh %02dm", h, m - h * 60) : sprintf("%dm", m) }
           function tok(t) { return t >= 1e6 ? sprintf("%.1fM", t / 1e6) : t >= 1e3 ? sprintf("%.0fk", t / 1e3) : t }
           NR == 1 { next }
           { s = stage($2); if (!(s in runs)) order[++n] = s
             runs[s]++; total++; out[$3]++
             if ($3 == "pass") passed[s]++
             if ($4 != "-") { mins[s] += $4; allmins += $4 }
             if ($5 != "-") { toks[s] += $5; alltoks += $5; keytok[$2] += $5 } else { untok++ }
             if ($7 != "-" && (first == "" || $7 < first)) first = $7
             if ($8 > last) last = $8 }
           END {
             lead = (first != "") ? dur((last - first) / 60) : "-"
             if (mode == "line") {
               printf "%d runs (%d failed, %d timed out), %s tokens, %s of runs, lead time %s\n",
                 total, out["fail"], out["timeout"], tok(alltoks), dur(allmins), lead; exit }
             printf "Runs: %d (%d passed, %d failed, %d timed out).", total, out["pass"], out["fail"], out["timeout"]
             if (untok) printf " Without a token count: %d.", untok
             if (out["unrecorded"] || open) printf " Started and never recorded: %d.", out["unrecorded"] + open
             printf "\nTokens: %s. Time in runs: %s. Lead time, first run to last: %s.\n\n", tok(alltoks), dur(allmins), lead
             printf "%-10s %5s %7s %9s %9s\n", "stage", "runs", "passed", "tokens", "minutes"
             for (i = 1; i <= n; i++) { s = order[i]
               printf "%-10s %5d %7d %9s %9.1f\n", s, runs[s], passed[s], tok(toks[s]), mins[s] }
             m = 0; for (k in keytok) m++
             if (m) { printf "\nCostliest by tokens:"
               for (j = 1; j <= 3 && j <= m; j++) { best = ""; for (k in keytok) if (best == "" || keytok[k] > keytok[best]) best = k
                 printf " %s %s%s", best, tok(keytok[best]), (j < 3 && j < m ? "," : ""); delete keytok[best] }
               printf "\n" } }' "$f" ;;
  row)   out=${3:?usage: metrics.sh <clone> row <file>}
         [ -s "$f" ] || die "no runs recorded for $(basename "$clone"): nothing to append"
         [ -s "$out" ] || printf 'date\tproduct\tfactory\truns\tpassed\tfailed\ttimed_out\tunrecorded\ttokens\trun_hours\tlead_hours\tverify_cycles\n' > "$out"
         vc=$(ledger "$clone" get verify_cycles || true)
         awk -F'\t' -v d="$(date -u +%Y-%m-%d)" -v p="$(basename "$clone")" -v vc="${vc:-0}" \
             -v fr="$(git -C "$FACTORY_ROOT" rev-parse --short HEAD 2>/dev/null || echo -)" '
           NR == 1 { next }
           { n++; out[$3]++; if ($4 != "-") m += $4; if ($5 != "-") t += $5
             if ($7 != "-" && (first == "" || $7 < first)) first = $7; if ($8 > last) last = $8 }
           END { printf "%s\t%s\t%s\t%d\t%d\t%d\t%d\t%d\t%d\t%.1f\t%s\t%d\n", d, p, fr, n, out["pass"], out["fail"],
                   out["timeout"], out["unrecorded"], t, m / 60, (first != "" ? sprintf("%.1f", (last - first) / 3600) : "-"), vc }' \
           "$f" >> "$out"
         echo "appended $(basename "$clone") to $out" ;;
  *) die "usage: metrics.sh <clone> start <key> | end <key> <outcome> [tokens] [tool_uses] | summary | line | row <file>" ;;
esac
