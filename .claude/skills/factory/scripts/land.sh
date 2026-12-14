#!/usr/bin/env bash
# land.sh <clone> <branch> <title> <body-file> [--checkpoint] [--base <branch>]
# Push the branch, open or update its pull request, wait for every CI check, merge it, and
# return the clone to an up-to-date main. Prints the merged PR number. Exit 1 with the reason
# (a red check's log included) when it cannot merge; the branch and PR are left for a retry.
# --checkpoint: label the PR factory:checkpoint and leave it open for the human (see checkpoint.sh).
# --base: merge into that branch instead of main (a hotfix into release/<major>.x).
set -uo pipefail
. "$(dirname "$0")/lib.sh"
[ $# -ge 4 ] || die "usage: land.sh <clone> <branch> <title> <body-file> [--checkpoint] [--base <branch>]"
land "$@" --gated   # the conductor lands only the commit a gate passed (gate.sh records it)
