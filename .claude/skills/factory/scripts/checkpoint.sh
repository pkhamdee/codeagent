#!/usr/bin/env bash
# checkpoint.sh <owner/repo> <pr> [--since <comment-id>] [--wait]
#
# Read what the human did with a checkpoint pull request. The human answers on GitHub:
#   merge the PR                     -> approved
#   comment "/revise <notes>"        -> run the stage again with the notes
#   comment "/accept-risk <reason>"  -> recorded; the merge that follows accepts the risk
#   comment "/reject <notes>"        -> (production) the notes become tickets; close the PR
#   close the PR (or "/stop")        -> stop the line
# Only comments newer than --since count, so an answered /revise is not read twice.
#
# Prints the outcome on the first line, then the human's words verbatim:
#   MERGED              (followed by any /accept-risk text)
#   REVISE <comment-id>
#   REJECTED <comment-id>
#   STOPPED
#   PENDING             (only without --wait)
# With --wait it polls every 60 seconds until the outcome is not PENDING.
set -uo pipefail
. "$(dirname "$0")/lib.sh"

repo=${1:?usage: checkpoint.sh <owner/repo> <pr> [--since <id>] [--wait]}; pr=${2:?usage}; shift 2
since=0; wait=""
while [ $# -gt 0 ]; do
  case "$1" in --since) since=$2; shift 2 ;; --wait) wait=1; shift ;; *) die "unknown argument $1" ;; esac
done

commands() { # every slash command newer than --since, as "<id>\t<command>\t<text>"
  gh api "repos/$repo/issues/$pr/comments" --paginate \
    --jq ".[] | select(.id > $since) | select(.body | test(\"^\\\\s*/(revise|reject|accept-risk|stop)\\\\b\")) | [(.id|tostring), (.body | capture(\"^\\\\s*/(?<c>[a-z-]+)\").c), (.body | sub(\"^\\\\s*/[a-z-]+\\\\s*\"; \"\"))] | @tsv" 2>/dev/null
}
words() { printf '%b\n' "$1"; } # @tsv escapes newlines and tabs; restore them

outcome() {
  local state cmds line id cmd text
  state=$(gh pr view "$pr" -R "$repo" --json state --jq .state) || { echo "PENDING"; return; }
  cmds=$(commands)
  case "$state" in
    MERGED)
      echo "MERGED"
      echo "$cmds" | awk -F'\t' '$2=="accept-risk"' | while IFS=$'\t' read -r id cmd text; do words "$text"; done
      return ;;
    CLOSED)
      line=$(echo "$cmds" | awk -F'\t' '$2=="reject"' | tail -1)
      if [ -n "$line" ]; then IFS=$'\t' read -r id cmd text <<< "$line"; echo "REJECTED $id"; words "$text"
      else echo "STOPPED"; fi
      return ;;
  esac
  line=$(echo "$cmds" | awk -F'\t' '$2=="stop"' | tail -1)
  [ -n "$line" ] && { echo "STOPPED"; return; }
  line=$(echo "$cmds" | awk -F'\t' '$2=="revise"' | tail -1)
  if [ -n "$line" ]; then IFS=$'\t' read -r id cmd text <<< "$line"; echo "REVISE $id"; words "$text"; return; fi
  echo "PENDING"
}

while :; do
  out=$(outcome)
  if [ "$(echo "$out" | head -1)" != PENDING ] || [ -z "$wait" ]; then echo "$out"; exit 0; fi
  sleep 60
done
