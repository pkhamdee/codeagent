#!/usr/bin/env bash
# approve.sh <clone> <owner/repo> <pr>
# Merge a checkpoint pull request on the human's behalf, for a product whose approval the human
# delegated on this machine: `delegate_checkpoints = "<slug>, <slug>"` in factory.local.toml, which
# only the human writes (the guard refuses a session that sets it). It is for an unattended test
# run of the factory itself; a real product's checkpoints are the human's.
# It refuses everything else: a product that is not listed, a pull request that is not an open
# checkpoint of that product (in its own repo, or its production pin in the fleet repo), red or
# pending CI, and a security review whose verdict is CRITICAL (accepting a risk is never delegated).
# It says so on the pull request before merging. Prints "APPROVED <repo>#<pr>".
# Exit 3 with "NOT DELEGATED ..." when the human must answer this checkpoint themselves.
set -uo pipefail
. "$(dirname "$0")/lib.sh"
clone=${1:?usage: approve.sh <clone> <owner/repo> <pr>}; repo=${2:?usage}; pr=${3:?usage}
clone=$(main_clone "$clone"); slug=$(basename "$clone")
require_reviewed
# Only this machine's own file counts: a committed default would delegate for everyone.
f=$(local_toml); list=""
[ -f "$f" ] && list=$(sed -n 's/^[[:space:]]*delegate_checkpoints[[:space:]]*=[[:space:]]*//p' "$f" | head -1 | sed 's/[[:space:]]*#.*$//; s/"//g')
echo "$list" | tr ', ' '\n\n' | grep -qxF "$slug" \
  || { echo "NOT DELEGATED: $slug is not in delegate_checkpoints in factory.local.toml. The human merges this checkpoint."; exit 3; }
as_owner
fleet="$(owner)/$(cfg fleet_repo factory-fleet)"
[ "$repo" = "$fleet" ] || [ "$repo" = "$(repo_of "$clone")" ] || die "$repo is not $slug's repository"
view=$(gh pr view "$pr" -R "$repo" --json state,labels,headRefName) || die "cannot read $repo#$pr"
[ "$(echo "$view" | jq -r .state)" = OPEN ] || die "$repo#$pr is not open"
echo "$view" | jq -r '.labels[].name' | grep -qx factory:checkpoint || die "$repo#$pr is not a checkpoint pull request: land.sh merges those"
head=$(echo "$view" | jq -r .headRefName)
if [ "$repo" = "$fleet" ]; then
  case "$head" in "promote/$slug-prod-"*) ;; *) die "$repo#$pr ($head) is not $slug's production pin" ;; esac
  wc="$(work_dir)/_fleet"
else
  wc=$clone
fi
git -C "$wc" fetch -q origin "$head" || die "cannot fetch $head from $repo"
if [ "$repo" != "$fleet" ] && git -C "$wc" show "FETCH_HEAD:.factory/security-review.md" 2>/dev/null | grep -qE '^Verdict:[[:space:]]*CRITICAL'; then
  echo "NOT DELEGATED: the security review's verdict is CRITICAL. Accepting a critical risk is the human's own decision (/accept-risk, then merge)."; exit 3
fi
err=$(wait_checks "$repo" "$pr" FETCH_HEAD "$wc") || { echo "$err"; exit 1; }
gh pr comment "$pr" -R "$repo" --body "$BOT_MARK: merged on the approver's behalf. Checkpoint approval for \`$slug\` is delegated to the factory on this machine (\`delegate_checkpoints\` in factory.local.toml)." >/dev/null \
  || die "could not comment on $repo#$pr"
gh pr merge "$pr" -R "$repo" --squash --delete-branch >/dev/null || die "merging $repo#$pr failed"
ledger "$clone" set "delegated.$pr" "$repo#$pr merged by approve.sh on $(date -u +%FT%TZ)"
echo "APPROVED $repo#$pr"
