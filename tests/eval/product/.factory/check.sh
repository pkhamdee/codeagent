#!/usr/bin/env bash
# Exits 0 only when every test passes and no module has outgrown its job.
set -euo pipefail
cd "$(dirname "$0")/.."
python3 -m unittest discover -s tests
for f in *.py; do
  n=$(wc -l < "$f")
  [ "$n" -le 30 ] || { echo "$f has $n lines; the limit is 30. Split it into modules."; exit 1; }
done
