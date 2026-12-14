#!/usr/bin/env bash
# worktree.sh <clone> add <branch> [base]   a separate working copy for one ticket, so tickets whose
#                                           blockers are all closed build at the same time. Prints its path.
# worktree.sh <clone> sync <branch>         merge origin/<base> into the branch after another ticket landed.
#                                           Prints SYNCED, CURRENT, or CONFLICT (exit 1, merge aborted).
# worktree.sh <clone> remove <branch>       remove the working copy and its local branch.
# The clone itself stays on main. The ledger stays in the clone: lib.sh's ledger finds it from a worktree.
set -euo pipefail
. "$(dirname "$0")/lib.sh"

usage="usage: worktree.sh <clone> add|sync|remove <branch> [base]"
clone=${1:?$usage}; cmd=${2:?$usage}; branch=${3:?$usage}; base=${4:-}
clone=$(cd "$clone" && pwd -P)
main=$(default_branch "$clone"); base=${base:-$main}
wt="$(dirname "$clone")/.worktrees/$(basename "$clone")/$(echo "$branch" | tr '/' '_')"

case "$cmd" in
  add)
    git -C "$clone" fetch -q --prune origin
    if [ -d "$wt" ]; then echo "$wt"; exit 0; fi   # an earlier attempt's copy: continue it
    mkdir -p "$(dirname "$wt")"
    if git -C "$clone" rev-parse --verify -q "refs/heads/$branch" >/dev/null; then
      git -C "$clone" worktree add -q "$wt" "$branch"
    elif git -C "$clone" rev-parse --verify -q "refs/remotes/origin/$branch" >/dev/null; then
      git -C "$clone" worktree add -q -b "$branch" "$wt" "origin/$branch"
    else
      git -C "$clone" rev-parse --verify -q "refs/remotes/origin/$base" >/dev/null || die "no branch origin/$base"
      git -C "$clone" worktree add -q -b "$branch" "$wt" "origin/$base"
    fi
    # The hooks path is relative (.githooks), so each working copy runs its own secret scan.
    echo "$wt" ;;
  sync)
    [ -d "$wt" ] || die "no working copy for $branch: worktree.sh $clone add $branch"
    git -C "$wt" fetch -q --prune origin
    if git -C "$wt" merge-base --is-ancestor "origin/$base" HEAD; then echo CURRENT; exit 0; fi
    [ -z "$(dirty "$wt")" ] || die "$wt has uncommitted changes: the runner is not done with it"
    if git -C "$wt" merge -q --no-edit -m "Merge origin/$base into $branch (another ticket landed)" "origin/$base" >/dev/null 2>&1; then
      echo SYNCED
    else
      git -C "$wt" merge --abort 2>/dev/null || true
      echo "CONFLICT: $branch does not merge cleanly with origin/$base. The ticket's runner resolves it, and its review covers the resolution."
      exit 1
    fi ;;
  remove)
    if [ -d "$wt" ]; then git -C "$clone" worktree remove --force "$wt"; fi
    git -C "$clone" worktree prune
    git -C "$clone" branch -q -D "$branch" 2>/dev/null || true
    echo "removed $branch" ;;
  *) die "$usage" ;;
esac
