#!/usr/bin/env bash
# lock.sh <clone> acquire <id>   take the product for one conductor session (or refresh your own lock).
#                                Exit 3 with "LOCKED by <id> since <time>" when another session holds a
#                                fresh one. A lock older than lock_stale_min (factory.toml) is taken over.
# lock.sh <clone> release <id>   give it back (only your own)
# lock.sh <clone> status         who holds it
# lock.sh <clone> steal <id>     take it regardless: only when the human says the other session is dead
#
# One clone has one working tree, so two conductors on one product corrupt each other's branches.
# <id> is any string the session keeps for its lifetime (the conductor makes one up at the start).
set -uo pipefail
. "$(dirname "$0")/lib.sh"
clone=${1:?usage: lock.sh <clone> acquire|release|status|steal [id]}; cmd=${2:?usage}; id=${3:-}
f="$clone/.factory/out/lock"; mkdir -p "$clone/.factory/out"
holder=""; since=0
[ -f "$f" ] && { holder=$(sed -n 1p "$f"); since=$(sed -n 2p "$f"); }
case "$cmd" in acquire|steal) require_reviewed ;; esac
now=$(date +%s); stale=$(( $(cfg lock_stale_min 120) * 60 ))
fresh() { [ -n "$holder" ] && [ $((now - since)) -lt "$stale" ]; }
case "$cmd" in
  acquire) [ -n "$id" ] || die "acquire needs an id"
    if fresh && [ "$holder" != "$id" ]; then echo "LOCKED by $holder since $(fmt_time "$since") ($(( (now - since) / 60 )) min ago)"; exit 3; fi
    printf '%s\n%s\n' "$id" "$now" > "$f"; echo "locked by $id" ;;
  steal) [ -n "$id" ] || die "steal needs an id"; printf '%s\n%s\n' "$id" "$now" > "$f"; echo "locked by $id (taken from ${holder:-nobody})" ;;
  release) [ "$holder" = "$id" ] && rm -f "$f"; echo "released" ;;
  status) if fresh; then echo "locked by $holder, $(( (now - since) / 60 )) min ago"; else echo "free"; fi ;;
  *) die "usage: lock.sh <clone> acquire|release|status|steal [id]" ;;
esac
