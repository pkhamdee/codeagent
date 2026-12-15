#!/usr/bin/env bash
# The factory's static base. Written by static.sh: do not edit it here.
# The smoke test for a static product: every rule of deploy/nginx.conf that a request can show.
# Usage: bash deploy/smoke.sh <base-url>     (scheme and host, no trailing slash)
# It only reads: GET and HEAD, and a POST the server refuses. Prints "ok - <check>" or
# "not ok - <check>" for every check, runs them all, and ends "smoke ok: <base-url>" with exit 0
# only when all pass.
# It expects the header the platform's ingress adds, X-Content-Type-Options, exactly once, and
# Strict-Transport-Security when the base URL is https. SMOKE_DIRECT=1 skips those two, for a
# container asked directly with no ingress in front (the deploy stage's local proof).
set -euo pipefail

for tool in curl cmp grep sed tr mktemp; do
  command -v "$tool" >/dev/null 2>&1 || { echo "smoke: $tool is not installed" >&2; exit 2; }
done
[ $# -eq 1 ] || { echo "usage: smoke.sh <base-url>" >&2; exit 2; }
base=$1
[[ $base =~ ^https?://[A-Za-z0-9.-]+(:[0-9]+)?$ ]] ||
  { echo "smoke: '$base' is not a base URL like https://host or http://host:port, with no trailing slash" >&2; exit 2; }

here=${BASH_SOURCE[0]}
case $here in */*) here=${here%/*} ;; *) here=. ;; esac
page=$here/../public/index.html # the page from the same commit as this script
[ -r "$page" ] || { echo "smoke: cannot read $page" >&2; exit 2; }

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
csp="default-src 'self'; script-src 'none'; style-src 'self' 'unsafe-inline'; img-src 'self' data:; object-src 'none'; base-uri 'none'; form-action 'none'; frame-ancestors 'none'"
failed=0
status=

expect() { # expect <check> <command...>: the check passes when the command succeeds
  local name=$1
  shift
  if "$@"; then echo "ok - $name"; else echo "not ok - $name"; failed=1; fi
}
# fetch <method> <path> [curl option...]: sets $status, leaves the response in $work/headers and
# $work/body. The path is sent as written, and a redirect is never followed.
fetch() {
  local method=$1 path=$2
  shift 2
  : > "$work/headers"
  : > "$work/body"
  if [ "$method" = HEAD ]; then set -- --head "$@"; else set -- --request "$method" "$@"; fi
  status=$(curl --silent --max-time 10 --proto '=http,https' --path-as-is \
    --dump-header "$work/headers" --output "$work/body" --write-out '%{http_code}' \
    "$@" "$base$path") || status=000
}
header_values() {
  tr -d '\r' < "$work/headers" | { grep -i "^$1:" || true; } |
    sed -e 's/^[^:]*:[[:space:]]*//' -e 's/[[:space:]]*$//'
}
header_count() { header_values "$1" | grep -c '' || true; }
is_status() { [ "$status" = "$1" ]; }
one_csp() { [ "$(header_count content-security-policy)" = 1 ] && [ "$(header_values content-security-policy)" = "$csp" ]; }
no_version() { ! header_values server | grep -q '[0-9]' && ! grep -qi 'nginx/[0-9]' "$work/body"; }
is_html() { header_values content-type | grep -qi '^text/html'; }
nosniff_once() { [ "$(header_count x-content-type-options)" = 1 ] && [ "$(header_values x-content-type-options)" = nosniff ]; }
same_page() { cmp -s "$work/body" "$page"; }

fetch GET /
expect "GET / answers 200 (got $status)" is_status 200
expect "GET / is text/html" is_html
expect "GET / is public/index.html, byte for byte" same_page
expect "GET / carries the one Content-Security-Policy" one_csp
expect "GET / does not name the server's version" no_version
if [ "${SMOKE_DIRECT:-}" != 1 ]; then
  expect "GET / carries X-Content-Type-Options: nosniff once" nosniff_once
  case $base in https://*) expect "GET / carries Strict-Transport-Security once" [ "$(header_count strict-transport-security)" = 1 ] ;; esac
fi

fetch HEAD /
expect "HEAD / answers 200 (got $status)" is_status 200

fetch GET / --header 'Accept-Encoding: gzip'
expect "GET / with Accept-Encoding: gzip is still the page's own bytes" same_page

fetch GET / --header 'Range: bytes=999999-'
expect "GET / with a Range outside the page answers 200 (got $status)" is_status 200
expect "and carries the one Content-Security-Policy" one_csp

fetch GET /healthz
expect "GET /healthz answers 200 (got $status)" is_status 200

for path in /no-such-page-7f3a /.git/config /.env /Dockerfile /deploy/nginx.conf /50x.html; do
  fetch GET "$path"
  expect "GET $path answers 404 (got $status)" is_status 404
done
expect "a 404 carries the one Content-Security-Policy" one_csp
expect "a 404 does not name the server's version" no_version

fetch POST /
expect "POST / answers 405 (got $status)" is_status 405
expect "a 405 carries the one Content-Security-Policy" one_csp
fetch DELETE /healthz
expect "DELETE /healthz answers 405 (got $status)" is_status 405

[ "$failed" = 0 ] || { echo "smoke FAILED: $base"; exit 1; }
echo "smoke ok: $base"
