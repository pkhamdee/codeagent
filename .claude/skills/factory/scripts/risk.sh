#!/usr/bin/env bash
# risk.sh <clone> [ticket#] [base]   how risky this branch's change is to merge on agent review alone.
# Prints "RISK low|medium|high", then one line per reason ("high: ..." or "medium: ...").
# Reads only; changes nothing. gate.sh build enforces what each level needs:
#   low     the reviewer's record, as always
#   medium  a second record, .factory/reviews/issue-<n>-risk.md, from a second fresh reviewer
#           briefed with these reasons
#   high    the same record, from an adversary that tried to break the change (product code only:
#           what runs for users, holds data or guards access); gate.sh ship then
#           wants the ticket named in the release note's Attention section, for the human
# The rules are here, in code, so a retro that finds the grade wrong proposes a change to this file.
set -uo pipefail
. "$(dirname "$0")/lib.sh"
clone=${1:?usage: risk.sh <clone> [ticket#] [base]}; ticket=${2:-}; base=${3:-}
from=$(git -C "$clone" merge-base "origin/${base:-$(default_branch "$clone")}" HEAD) || die "cannot compare the branch with its base"

# Tests and the factory's own records are not product code; check.sh is, so it is named below.
TESTS='(^|/)(tests?|__tests__|specs?|e2e)/|(^|/)test_[^/]*$|[._-](test|spec)\.[A-Za-z]+$'
SKIP="$TESTS|^\.factory/(reviews|evidence|out|verify)/|^\.factory/decisions\.tsv$|\.md$"
# high: code that guards who may do what or holds data, and what judges every later change.
SENSITIVE='(^|/)[^/]*(auth($|[^o])|session|login|passw|crypt|secret|credential|token|permission|(^|[^a-z])acl|rbac|oauth|jwt|csrf|cookie)[^/]*(/|$)'
MIGRATIONS='(^|/)(migrations?|migrate)(/|$)|(^|/)[^/]*migrat[^/]*\.(sql|py|js|ts|rb|go)$|(^|/)schema\.(sql|prisma)$'
JUDGES='^\.factory/check\.sh$|^\.github/workflows/|^\.githooks/'
SINKS='(^|[^A-Za-z_.])eval\(|new Function\(|\.innerHTML[[:space:]]*\+?=|dangerouslySetInnerHTML|v-html|child_process|subprocess|os\.system\(|shell=True|exec\.Command\(|\bexecSync\(|pickle\.loads?\(|yaml\.load\(|\$\{[^}]*\}[^`]*(SELECT|INSERT|UPDATE|DELETE) |(SELECT|INSERT|UPDATE|DELETE) [^"'\'']*["'\''][[:space:]]*\+'
# medium: what the product depends on, how it is packaged, what a security control rests on, and
# changes too big to review well in one sitting. The deploy and verify stages run the packaging
# again. A (security) criterion is medium, not high: the security review spreads its controls
# across tickets (every myweather ticket had one), and the first reviewer already treats a missing
# required control as Critical.
PACKAGING='(^|/)Dockerfile[^/]*$|^deploy/'
MANIFESTS='(^|/)(package(-lock)?\.json|pnpm-lock\.yaml|yarn\.lock|bun\.lockb?|requirements[^/]*\.txt|pyproject\.toml|poetry\.lock|uv\.lock|Pipfile(\.lock)?|go\.(mod|sum)|Cargo\.(toml|lock)|Gemfile(\.lock)?|pom\.xml|build\.gradle(\.kts)?|composer\.(json|lock))$'
LARGE=$(cfg risk_large_diff 400)

high=(); medium=()
files=$(git -C "$clone" -c core.quotepath=off diff --name-only "$from" HEAD)
list() { echo "$files" | grep -E "$1" | grep -vE "$2" | head -5 | tr '\n' ' ' | sed 's/ $//'; }

if [ -n "$ticket" ]; then
  body=$(gh issue view "$ticket" -R "$(repo_of "$clone")" --json body --jq .body 2>/dev/null) \
    || die "cannot read issue #$ticket"
  crit=$(echo "$body" | grep -iE '^[[:space:]]*- \[[ xX]\].*\(security\)' | head -1 | sed -E 's/^[[:space:]]*- \[[ xX]\][[:space:]]*//')
  [ -n "$crit" ] && medium+=("ticket #$ticket has a security criterion: $crit")
fi
x=$(list "$SENSITIVE" "$SKIP");               [ -n "$x" ] && high+=("auth, session or secrets code: $x")
x=$(list "$MIGRATIONS" "$TESTS");             [ -n "$x" ] && high+=("a data migration or schema: $x")
# What checks the product is medium: a second reviewer reads it, and gate.sh's checks_intact refuses
# any weakening that has no commit of its own. As high it sent adversaries after test tooling, which
# the builder then hardened, which made the next change to it high again (bangkok-weather: ~550k tokens).
x=$(list "$JUDGES" '^$');                     [ -n "$x" ] && medium+=("what checks the product (every later change is judged by it): $x")
sinks=$(git -C "$clone" -c core.quotepath=off diff -U0 "$from" HEAD \
  | awk '/^\+\+\+ / {f=substr($0, 7); next} /^\+/ {print f "\t" substr($0, 2)}' \
  | while IFS=$'\t' read -r p c; do
      echo "$p" | grep -qE "$SKIP" && continue
      printf '%s\n' "$c" | grep -qE "$SINKS" && echo "$p"
    done | sort -u | head -5 | tr '\n' ' ' | sed 's/ $//')
[ -n "$sinks" ] && high+=("adds code that runs or renders input (eval, innerHTML, a shell, raw SQL): $sinks")
x=$(list "$MANIFESTS" '^$');                  [ -n "$x" ] && medium+=("dependencies changed: $x")
x=$(list "$PACKAGING" '^$');                  [ -n "$x" ] && medium+=("how the product is built or deployed: $x")
lines=$(git -C "$clone" -c core.quotepath=off diff --numstat "$from" HEAD \
  | SKIP="$SKIP" awk -F'\t' '$3 !~ ENVIRON["SKIP"] && $1 != "-" {n += $1 + $2} END {print n + 0}')
[ "$lines" -gt "$LARGE" ] && medium+=("$lines lines changed outside tests and records (over $LARGE)")

if [ ${#high[@]} -gt 0 ]; then echo "RISK high"; elif [ ${#medium[@]} -gt 0 ]; then echo "RISK medium"; else echo "RISK low"; fi
for r in ${high[@]+"${high[@]}"}; do echo "high: $r"; done
for r in ${medium[@]+"${medium[@]}"}; do echo "medium: $r"; done
exit 0
