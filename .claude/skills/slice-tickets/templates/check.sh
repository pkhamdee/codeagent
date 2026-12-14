#!/usr/bin/env bash
# The product's one check command: the factory's gates, CI, and every reviewer run it, and nothing
# merges unless it exits 0. It runs the steps below in order and stops at the first that fails.
# Keep it to this: name each step's command, and say what to install when a tool is missing.
# A test that fakes a pass is a finding against that test, not a reason to grow this file.
set -euo pipefail
# shellcheck disable=SC2317,SC2329  # step and need are used once the product names its commands
cd "$(dirname "$0")/.."

step() { # step <name> <command...>
  local name=$1; shift
  echo "== $name: $*"
  local start=$SECONDS
  "$@" || { echo "check.sh: $name failed" >&2; exit 1; }
  echo "== $name passed in $((SECONDS - start))s"
}
need() { command -v "$1" >/dev/null || { echo "check.sh: $1 is not installed. $2" >&2; exit 1; }; }

# Replace these with the product's own commands, for example:
#   need python3 "Install Python 3.12 or newer."
#   step lint  python3 -m ruff check .
#   step tests python3 -m unittest discover -s tests -t . -q
#   need node "Install Node 22."
#   step build npm run build
#   step tests npm test --silent
echo "check.sh: no steps yet: name the product's build, lint and test commands above" >&2
exit 1

echo "check.sh: all checks passed"
