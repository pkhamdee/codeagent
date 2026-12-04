#!/usr/bin/env bash
# branch.sh <clone> <branch|main> [base]
# Check out the branch a stage works on: continue it if an earlier attempt left one, else
# fork it from origin/<base> (default main; a hotfix forks from release/<major>.x). With "main", return to an up-to-date main. Uncommitted work from a dead
# run on another branch is stashed, never lost.
set -euo pipefail
. "$(dirname "$0")/lib.sh"

clone=${1:?usage: branch.sh <clone> <branch|main> [base]}; target=${2:?usage: branch.sh <clone> <branch|main> [base]}; base=${3:-}
git -C "$clone" fetch -q --prune origin
main=$(default_branch "$clone")
current=$(git -C "$clone" branch --show-current)
[ "$target" = main ] && target=$main
if [ "$current" = "$target" ]; then
  [ "$target" = "$main" ] && [ -z "$(dirty "$clone")" ] && git -C "$clone" merge -q --ff-only "origin/$main"
  echo "$target"; exit 0
fi
[ -n "$(dirty "$clone")" ] && git -C "$clone" stash push -u -q -m "factory: left by a dead run on $current"
if [ "$target" = "$main" ]; then
  git -C "$clone" checkout -q "$main" && git -C "$clone" merge -q --ff-only "origin/$main"
elif git -C "$clone" rev-parse --verify -q "refs/heads/$target" >/dev/null; then
  git -C "$clone" checkout -q "$target"
elif git -C "$clone" rev-parse --verify -q "refs/remotes/origin/$target" >/dev/null; then
  git -C "$clone" checkout -q -B "$target" "origin/$target"
else
  base=${base:-$main}
  git -C "$clone" rev-parse --verify -q "refs/remotes/origin/$base" >/dev/null || die "no branch origin/$base"
  git -C "$clone" checkout -q -B "$target" "origin/$base"
  rm -f "$clone/.factory/out/pr-body.md"   # an earlier ticket's description
fi
echo "$target"
