#!/usr/bin/env bash
# land.sh <clone> <branch> <title> <body-file> [--checkpoint]
# Push the branch, open or update its pull request, wait for every CI check, merge it, and
# return the clone to an up-to-date main. Prints the merged PR number. Exit 1 with the reason
# (a red check's log included) when it cannot merge; the branch and PR are left for a retry.
# --checkpoint: label the PR factory:checkpoint and leave it open for the human (see checkpoint.sh).
set -uo pipefail
. "$(dirname "$0")/lib.sh"
[ $# -eq 4 ] || [ $# -eq 5 ] || die "usage: land.sh <clone> <branch> <title> <body-file> [--checkpoint]"
land "$@"
