#!/usr/bin/env bash
# forward-port.sh <clone> <major> [--closes <issue#>...]
#
# The one rule (pkhamdee/eshop-infra): every fix that lands on release/<major>.x must also land
# on main, or the next release from main regresses it. This finds each release-branch commit
# that is not on main by patch id (`git cherry`), cherry-picks them in order onto
# forward/release-<major>.x from main, and lands that branch on main by pull request (CI green).
# --closes puts "Closes #n" in the PR body, so the hotfix issue closes on main, where it counts.
#
# Prints "NOTHING" when main already has every fix, the merged PR number when it landed, or
# "CONFLICT" and the conflicted files (exit 2): the branch is left mid-cherry-pick for a stage
# runner to resolve, commit with `git cherry-pick --continue`, and hand back; then run this again.
set -uo pipefail
. "$(dirname "$0")/lib.sh"

clone=${1:?usage: forward-port.sh <clone> <major> [--closes <issue#>...]}; major=${2:?usage}; shift 2
closes=""
while [ $# -gt 0 ]; do
  case "$1" in --closes) shift; while [ $# -gt 0 ] && [ "${1#--}" = "$1" ]; do closes="$closes $1"; shift; done ;; *) die "unknown argument $1" ;; esac
done
rb="release/$major.x"; br="forward/release-$major.x"; main=$(default_branch "$clone")
git -C "$clone" fetch -q --prune origin
git -C "$clone" rev-parse -q --verify "refs/remotes/origin/$rb" >/dev/null || die "no origin/$rb"

if [ -d "$(git -C "$clone" rev-parse --git-dir)/sequencer" ] || [ -f "$(git -C "$clone" rev-parse --git-dir)/CHERRY_PICK_HEAD" ]; then
  die "a cherry-pick is still in progress on $(git -C "$clone" branch --show-current). Resolve it and run git cherry-pick --continue first."
fi

# On a continuing run, the branch may already carry some of the picks: compare with it, not main.
if git -C "$clone" rev-parse -q --verify "refs/heads/$br" >/dev/null; then
  git -C "$clone" checkout -q "$br"; against=$br
else
  git -C "$clone" checkout -q -B "$br" "origin/$main"; against="origin/$main"
fi
todo=$(git -C "$clone" cherry "$against" "origin/$rb" | sed -n 's/^+ //p' | while read -r c; do
  git -C "$clone" log "$against" --format=%b --grep "cherry picked from commit $c" -1 | grep -q . || echo "$c"; done)
for c in $todo; do
  # Merge commits on the release branch (main brought in for a candidate) carry nothing new.
  [ "$(git -C "$clone" rev-list --parents -n1 "$c" | wc -w)" -gt 2 ] && continue
  if ! git -C "$clone" cherry-pick -x "$c" >/dev/null 2>&1; then
    if [ -z "$(git -C "$clone" diff --name-only --diff-filter=U)" ] && git -C "$clone" diff --cached --quiet; then
      git -C "$clone" cherry-pick --skip >/dev/null 2>&1; continue   # already on main in another form
    fi
    echo "CONFLICT cherry-picking $(git -C "$clone" log -1 --format='%h %s' "$c") onto $br:"
    git -C "$clone" diff --name-only --diff-filter=U | sed 's/^/  /'
    exit 2
  fi
done

if [ "$(ahead "$clone" "$br")" = 0 ]; then
  git -C "$clone" checkout -q "$main"; git -C "$clone" branch -q -D "$br" 2>/dev/null
  echo "NOTHING"; exit 0
fi
body=$(mktemp)
{ for n in $closes; do echo "Closes #$n"; done
  echo; echo "Forward-port of the fixes on \`$rb\` that \`$main\` does not have yet, cherry-picked with \`-x\` so each names its source:"; echo
  git -C "$clone" log --format='- %h %s' "origin/$main..$br"
  echo; echo "Every fix on a release branch also lands on $main, or the next release from $main regresses it."; } > "$body"
# Rebase-merge, never squash: each pick keeps its own patch id, so `git cherry` sees it on main.
land "$clone" "$br" "Forward-port $rb fixes to $main" "$body" --method rebase || exit 1
