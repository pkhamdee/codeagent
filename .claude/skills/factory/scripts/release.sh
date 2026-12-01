#!/usr/bin/env bash
# release.sh <clone> candidate <X.Y.Z>   cut the next release candidate vX.Y.Z-rc.N
# release.sh <clone> final <X.Y.Z>       tag vX.Y.Z on the newest candidate, publish the GitHub Release
#
# The tag-based release workflow of pkhamdee/eshop-infra: one release/<major>.x branch per
# major series, annotated tags, a candidate tested in QA before the release is made from the
# very same commit. Every step is skipped when already done, so a failed run is finished by
# running it again. Prints the tag it made or found.
set -euo pipefail
. "$(dirname "$0")/lib.sh"

clone=${1:?usage}; kind=${2:?usage}; version=${3:?usage}
echo "$version" | grep -qE '^[0-9]+\.[0-9]+\.[0-9]+$' || die "version must be X.Y.Z, got $version"
repo=$(repo_of "$clone"); main=$(default_branch "$clone"); rb="release/${version%%.*}.x"
git -C "$clone" fetch -q --prune --tags origin

latest_rc() { git -C "$clone" tag -l "v$version-rc.*" --sort=-v:refname | head -1; }

case "$kind" in
candidate)
  [ -z "$(git -C "$clone" tag -l "v$version")" ] || die "v$version is already released. Cut the next version."
  last=$(latest_rc); n=1; [ -n "$last" ] && n=$(( ${last##*-rc.} + 1 ))
  tag="v$version-rc.$n"
  if git -C "$clone" rev-parse -q --verify "refs/remotes/origin/$rb" >/dev/null; then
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
*) die "usage: release.sh <clone> candidate|final <X.Y.Z>" ;;
esac
