#!/usr/bin/env bash
# sast.sh <clone> diff [base]   the security findings this branch adds over its merge-base with origin/<base>
# sast.sh <clone> all           the security findings in the whole tree at HEAD
#
# The factory's static security scan: Semgrep CE in Docker (factory.toml sast_image, sast_rules).
# AI review reasons about intent; a scanner is deterministic and never tires. GitHub's advice for
# code AI writes is to run both, on every change and over the code nobody touched, because no single
# green check certifies a codebase.
#
# It scans a fresh copy of what is committed, with the factory's own settings: the product's
# .semgrepignore and its `nosemgrep` comments do not count, so no run can quiet the scan. Test code
# and .factory/ (the pipeline's records and evidence) are not scanned. ERROR and WARNING findings
# count; INFO does not. Reads only.
#
# Prints one line per finding, "FINDING <severity> <rule> <path>:<line>: <message>", then "SAST <n>".
# Exit 0: no finding. 1: findings. 2: the scan could not run, and why (a gate treats that as a failure).
set -uo pipefail
. "$(dirname "$0")/lib.sh"

clone=${1:?usage: sast.sh <clone> diff [base] | all}; mode=${2:?usage: sast.sh <clone> diff [base] | all}; base=${3:-}
cant() { echo "SAST could not run: $*"; exit 2; }
case "$mode" in diff|all) ;; *) cant "mode must be diff or all, not '$mode'" ;; esac
head=$(git -C "$clone" rev-parse HEAD 2>/dev/null) || cant "$clone is not a git repository"

tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/out"
git clone -q --no-hardlinks "$clone" "$tmp/src" 2>/dev/null && git -C "$tmp/src" checkout -q "$head" 2>/dev/null \
  || cant "cannot copy $clone"
rm -f "$tmp/src/.semgrepignore"
args=()
if [ "$mode" = diff ]; then
  from=$(git -C "$clone" merge-base "origin/${base:-$(default_branch "$clone")}" HEAD 2>/dev/null) \
    || cant "cannot find where the branch left origin/${base:-$(default_branch "$clone")}"
  args+=(--baseline-commit "$from")
fi
# .factory/ holds records, and also scripts an agent wrote that run on this machine (check.sh, the
# verify harness): those are scanned. Only the records and outputs are left out.
for x in .factory/evidence .factory/reviews .factory/out tests test __tests__ spec specs e2e '*.test.*' '*.spec.*' 'test_*' '*_test.*'; do args+=(--exclude "$x"); done

rules=(); for r in $(cfg sast_rules "p/default p/secrets"); do rules+=(--config "$r"); done
# The factory's own token shapes ride along (secrets.yml beside this script), whatever the rule sets are.
cp "$(dirname "$0")/secrets.yml" "$tmp/out/factory-secrets.yml" && rules+=(--config /out/factory-secrets.yml)
mins=$(cfg sast_timeout_min 10)
out=$(DOCKER_HOST=$(docker_host) perl -e 'alarm shift; exec @ARGV' "$((mins * 60))" \
  docker run --rm --user "$(id -u):$(id -g)" -e HOME=/tmp -e SEMGREP_SEND_METRICS=off \
    -v "$tmp/src:/src" -v "$tmp/out:/out" -w /src "$(cfg sast_image semgrep/semgrep)" \
    semgrep scan "${rules[@]}" --metrics=off --disable-nosem \
      --severity ERROR --severity WARNING "${args[@]}" --json --quiet -o /out/sast.json 2>&1)
rc=$?
[ $rc -eq 142 ] && cant "the scan did not finish in $mins minutes (factory.toml sast_timeout_min)"
[ $rc -le 1 ] && [ -s "$tmp/out/sast.json" ] \
  || cant "the scanner exited $rc. Is Docker running at $(docker_host)? Last lines: $(echo "$out" | tail -5)"

python3 -I - "$tmp/out/sast.json" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
fatal = [e for e in d.get("errors", []) if e.get("level") == "error"]
if fatal:
    print("SAST could not run: " + "; ".join(str(e.get("message", e))[:200] for e in fatal[:3]))
    sys.exit(2)
rs = sorted(d.get("results", []), key=lambda r: (r["path"], r["start"]["line"]))
for r in rs:
    msg = " ".join(r["extra"].get("message", "").split())
    print(f"FINDING {r['extra'].get('severity', '?')} {r['check_id'].split('.')[-1]} {r['path']}:{r['start']['line']}: {msg[:200]}")
print(f"SAST {len(rs)}")
sys.exit(1 if rs else 0)
PY
