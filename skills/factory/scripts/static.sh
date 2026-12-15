#!/usr/bin/env bash
# static.sh <clone> fits | install | check [--page]
# The factory's static base (skills/factory/static): the image, nginx configuration, manifests, smoke
# test, runbook and standing security review of a product whose brief says Rigor Static. Such a
# product is files under public/ and no script, so its server is the same every time, and the
# factory keeps the one reviewed copy instead of having each product write and argue its own.
#   fits     the repository has no server or deployment of its own that the base would replace
#   install  write the base for this product and commit it on the current branch (again later:
#            bring an older base up to date)
#   check    the committed base is the factory's copy, byte for byte, with nothing added to deploy/
#   --page   also: public/ holds an index.html and only plain files the base's review covers
# Prints "STATIC ok" and exits 0, or each problem and exits 1. fits and check only read.
set -uo pipefail
. "$(dirname "$0")/lib.sh"

clone=${1:?usage: static.sh <clone> fits | install | check [--page]}; cmd=${2:?usage: static.sh <clone> fits | install | check [--page]}; page=${3:-}
base="$(cd "$(dirname "$0")/../static" && pwd)" || die "the static base is missing"
slug=$(slug_of "$clone"); [ -n "$slug" ] || die "cannot tell the product's slug"
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
files=$(cd "$base" && find . -type f | sed 's#^\./##' | sort)
for f in $files; do mkdir -p "$tmp/$(dirname "$f")"; sed "s/__SLUG__/$slug/g" "$base/$f" > "$tmp/$f"; done

at_head() { git -C "$clone" cat-file -e "HEAD:$1" 2>/dev/null; }
# Earlier installs are known by their review's title; anything else in these places is the product's own.
ours() { git -C "$clone" show HEAD:.factory/security-review.md 2>/dev/null | head -1 | grep -qF "(the factory's static base)"; }
fits() {
  ours && return 0
  local own
  own=$(git -C "$clone" ls-tree -r --name-only HEAD -- Dockerfile deploy | head -3 | tr '\n' ' ')
  [ -z "$own" ] || { echo "this repository has a server or deployment of its own ($own), which the static base would replace. Its Rigor is Low or higher, not Static"; return 1; }
}

case "$cmd" in
fits) fits || exit 1 ;;
install)
  [ "$(rigor "$clone")" = static ] || die "the brief's Rigor is not Static, so this product does not use the static base"
  fits || exit 1
  [ -z "$(dirty "$clone")" ] || die "uncommitted changes in $clone; the base is committed on its own"
  # An update to the smoke test is a check change, which the gate wants in its own explained commit.
  if at_head deploy/smoke.sh && ! git -C "$clone" show HEAD:deploy/smoke.sh | cmp -s - "$tmp/deploy/smoke.sh"; then
    cp "$tmp/deploy/smoke.sh" "$clone/deploy/smoke.sh"
    git -C "$clone" add deploy/smoke.sh && git -C "$clone" commit -q -m "deploy: the factory's current static smoke test" \
      -m "Check-change: the factory's static base changed, and its smoke test with it" || die "cannot commit the smoke test"
  fi
  for f in $files; do mkdir -p "$clone/$(dirname "$f")"; cp "$tmp/$f" "$clone/$f"; done
  # shellcheck disable=SC2086
  git -C "$clone" add -f -- $files || die "cannot stage the static base"
  git -C "$clone" diff --cached --quiet || git -C "$clone" commit -q -m "deploy: the factory's static base (image, server, manifests, smoke test, security review)" || die "cannot commit the static base" ;;
check)
  bad=0; say() { echo "$*"; bad=1; }
  for f in $files; do
    if ! at_head "$f"; then say "$f is missing"
    elif ! git -C "$clone" show "HEAD:$f" | cmp -s - "$tmp/$f"; then say "$f is not the factory's copy"; fi
  done
  while IFS= read -r f; do
    [ -f "$tmp/$f" ] || say "$f is not part of the static base"
  done < <(git -C "$clone" -c core.quotepath=off ls-tree -r --name-only HEAD -- deploy)
  [ $bad = 0 ] || echo "The static base is never edited in a product. The conductor restores it (static.sh <clone> install); a product that needs another server is Rigor Low or higher."
  if [ "$page" = --page ]; then
    at_head public/index.html || say "public/index.html does not exist: a static product's files live under public/"
    while IFS=$'\t' read -r meta f; do
      [ -n "$f" ] || continue
      case "$meta" in 100*) ;; *) say "$f is a link or a submodule, not a plain file"; continue ;; esac
      case "/$f" in */.*) say "$f is a dot file, which the server never serves"; continue ;; esac
      ext=$(echo "${f##*.}" | tr '[:upper:]' '[:lower:]')
      case "$ext" in
        html|htm|svg)
          git -C "$clone" show "HEAD:$f" | tr '\n' ' ' | grep -qiE '<script|<form|<iframe|<[^>]*[[:space:]"'"'"'/]on[a-z]+[[:space:]]*=|(href|src)[[:space:]]*=[[:space:]]*["'"'"']?[[:space:]]*javascript:' \
            && say "$f has a script, an event handler, a form or a frame. The static base blocks them and its security review does not cover them: the product is Rigor Low or higher, which is the human's call at the brief" ;;
        css|png|jpg|jpeg|gif|webp|avif|ico|woff|woff2|txt|xml|pdf|webmanifest) ;;
        *) say "$f is not a kind of file a static product serves (html, css, images, fonts, txt, xml, pdf, webmanifest)" ;;
      esac
    done < <(git -C "$clone" -c core.quotepath=off ls-tree -r HEAD -- public)
  fi
  [ $bad = 0 ] || exit 1 ;;
*) die "unknown command: $cmd" ;;
esac
echo "STATIC ok"
