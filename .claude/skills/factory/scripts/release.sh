#!/usr/bin/env bash
# release.sh <clone> candidate <X.Y.Z>   cut the next release candidate vX.Y.Z-rc.N from main
# release.sh <clone> patch <X.Y.Z>       cut the next candidate of a patch (hotfix) from the head of
#                                        release/<major>.x as it is, bringing in nothing from main
# release.sh <clone> final <X.Y.Z>       tag vX.Y.Z on the newest candidate, publish the GitHub Release
# release.sh <clone> unported <major>    list release/<major>.x commits not on main (by patch id)
#
# The tag-based release workflow of pkhamdee/eshop-infra: one release/<major>.x branch per
# major series, annotated tags, a candidate tested in QA before the release is made from the
# very same commit. Every step is skipped when already done, so a failed run is finished by
# running it again. Prints the tag it made or found.
set -euo pipefail
. "$(dirname "$0")/lib.sh"

clone=${1:?usage}; kind=${2:?usage}; version=${3:?usage}
[ "$kind" = unported ] || echo "$version" | grep -qE '^[0-9]+\.[0-9]+\.[0-9]+$' || die "version must be X.Y.Z, got $version"
repo=$(repo_of "$clone"); main=$(default_branch "$clone"); rb="release/${version%%.*}.x"
git -C "$clone" fetch -q --prune --tags origin

latest_rc() { git -C "$clone" tag -l "v$version-rc.*" --sort=-v:refname | head -1; }
next_rc() { local last; last=$(latest_rc); [ -n "$last" ] && echo "v$version-rc.$(( ${last##*-rc.} + 1 ))" || echo "v$version-rc.1"; }
# The one rule (eshop-infra): every fix that lands on a release branch must also land on main.
unported() { git -C "$clone" cherry "origin/$main" "origin/$rb" 2>/dev/null | sed -n 's/^+ //p'; }

case "$kind" in
unported)
  rb="release/$version.x"; unported | while read -r c; do git -C "$clone" log -1 --format='%h %s' "$c"; done ;;
patch)
  [ -z "$(git -C "$clone" tag -l "v$version")" ] || die "v$version is already released. Cut the next version."
  [ "${version##*.}" != 0 ] || die "a patch release has a patch number above 0 (X.Y.Z with Z > 0)"
  git -C "$clone" rev-parse -q --verify "refs/remotes/origin/$rb" >/dev/null || die "no $rb: a patch needs an earlier release on that series"
  prev=$(git -C "$clone" tag -l "v${version%%.*}.*" --sort=-v:refname | grep -E '^v[0-9]+\.[0-9]+\.[0-9]+$' | head -1)
  [ -n "$prev" ] || die "no earlier release on ${version%%.*}.x to patch"
  [ "$(printf '%s\n%s\n' "${prev#v}" "$version" | sort -V | tail -1)" = "$version" ] || die "v$version is not newer than $prev"
  [ -n "$(unported)" ] && die "$rb has commits that are not on $main. Forward-port them first (forward-port.sh):
$(unported | while read -r c; do git -C "$clone" log -1 --format='  %h %s' "$c"; done)"
  tag=$(next_rc)
  git -C "$clone" tag -a "$tag" "origin/$rb" -m "$tag: patch candidate from $rb"
  git -C "$clone" push -q origin "refs/tags/$tag"
  echo "$tag" ;;
candidate)
  [ -z "$(git -C "$clone" tag -l "v$version")" ] || die "v$version is already released. Cut the next version."
  tag=$(next_rc)
  if git -C "$clone" rev-parse -q --verify "refs/remotes/origin/$rb" >/dev/null; then
    [ -n "$(unported)" ] && die "$rb has commits that are not on $main, so merging main would drop them. Forward-port them first (forward-port.sh):
$(unported | while read -r c; do git -C "$clone" log -1 --format='  %h %s' "$c"; done)"
    # Bring main into the release branch as one merge whose tree is exactly main's.
    tree=$(git -C "$clone" rev-parse "origin/$main^{tree}")
    if [ "$tree" = "$(git -C "$clone" rev-parse "origin/$rb^{tree}")" ]; then
      head=$(git -C "$clone" rev-parse "origin/$rb")
    else
      head=$(git -C "$clone" commit-tree "$tree" -p "origin/$rb" -p "origin/$main" -m "Merge $main into $rb for $tag")
    fi
  else
    head=$(git -C "$clone" rev-parse "origin/$main")
  fi
  git -C "$clone" push -q origin "$head:refs/heads/$rb"
  git -C "$clone" tag -a "$tag" "$head" -m "$tag: release candidate"
  git -C "$clone" push -q origin "refs/tags/$tag"
  echo "$tag" ;;
final)
  tag="v$version"
  if [ -z "$(git -C "$clone" tag -l "$tag")" ]; then
    rc=$(latest_rc); [ -n "$rc" ] || die "no release candidate v$version-rc.N to release"
    git -C "$clone" tag -a "$tag" "$rc^{commit}" -m "$tag: released from $rc"
  fi
  git -C "$clone" push -q origin "refs/tags/$tag"
  if ! gh release view "$tag" -R "$repo" >/dev/null 2>&1; then
    notes="$clone/.factory/RELEASE.md"
    title=$(head -1 "$notes" | sed 's/^#* *//')
    gh release create "$tag" -R "$repo" --verify-tag --title "$title" --notes-file "$notes" >/dev/null
  fi
  assets=$(find "$clone/.factory/out/assets" -type f 2>/dev/null || true)
  [ -n "$assets" ] && echo "$assets" | tr '\n' '\0' | xargs -0 gh release upload "$tag" -R "$repo" --clobber >/dev/null
  echo "$tag" ;;
*) die "usage: release.sh <clone> candidate|patch|final <X.Y.Z> | unported <major>" ;;
esac
