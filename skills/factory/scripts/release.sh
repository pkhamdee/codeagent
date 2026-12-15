#!/usr/bin/env bash
# release.sh <clone> candidate <X.Y.Z>   cut the next release candidate vX.Y.Z-rc.N from main
# release.sh <clone> patch <X.Y.Z>       cut the next candidate of a patch (hotfix) from the head of
#                                        release/<major>.x as it is, bringing in nothing from main
# release.sh <clone> final <X.Y.Z> <vX.Y.Z-rc.N>
#                                        tag vX.Y.Z on that candidate (the one QA passed and the human
#                                        approved), publish the GitHub Release as a pre-release;
#                                        promote.sh marks it the latest release once prod's smoke passes
# release.sh <clone> unported <major>    list release/<major>.x commits not on main (by patch id)
#
# The tag-based release workflow of pkhamdee/eshop-infra: one release/<major>.x branch per
# major series, annotated tags, a candidate tested in QA before the release is made from the
# very same commit. Every step is skipped when already done, so a failed run is finished by
# running it again. Prints the tag it made or found.
set -euo pipefail
. "$(dirname "$0")/lib.sh"

clone=${1:?usage}; kind=${2:?usage}; version=${3:?usage}; approved=${4:-}
[ "$kind" = unported ] || echo "$version" | grep -qE '^[0-9]+\.[0-9]+\.[0-9]+$' || die "version must be X.Y.Z, got $version"
repo=$(repo_of "$clone"); main=$(default_branch "$clone"); rb="release/${version%%.*}.x"
git -C "$clone" fetch -q --prune --tags origin

latest_rc() { git -C "$clone" tag -l "v$version-rc.*" --sort=-v:refname | head -1; }
next_rc() { local last; last=$(latest_rc); [ -n "$last" ] && echo "v$version-rc.$(( ${last##*-rc.} + 1 ))" || echo "v$version-rc.1"; }

case "$kind" in
unported)
  unported "$clone" "release/$version.x" | while read -r c; do git -C "$clone" log -1 --format='%h %s' "$c"; done ;;
patch)
  [ -z "$(git -C "$clone" tag -l "v$version")" ] || die "v$version is already released. Cut the next version."
  [ "${version##*.}" != 0 ] || die "a patch release has a patch number above 0 (X.Y.Z with Z > 0)"
  git -C "$clone" rev-parse -q --verify "refs/remotes/origin/$rb" >/dev/null || die "no $rb: a patch needs an earlier release on that series"
  prev=$(git -C "$clone" tag -l "v${version%%.*}.*" --sort=-v:refname | grep -E '^v[0-9]+\.[0-9]+\.[0-9]+$' | head -1)
  [ -n "$prev" ] || die "no earlier release on ${version%%.*}.x to patch"
  [ "$(printf '%s\n%s\n' "${prev#v}" "$version" | sort -V | tail -1)" = "$version" ] || die "v$version is not newer than $prev"
  [ -n "$(unported "$clone" "$rb")" ] && die "$rb has commits that are not on $main. Forward-port them first (forward-port.sh):
$(unported "$clone" "$rb" | while read -r c; do git -C "$clone" log -1 --format='  %h %s' "$c"; done)"
  tag=$(next_rc)
  git -C "$clone" tag -a "$tag" "origin/$rb" -m "$tag: patch candidate from $rb"
  git_net -C "$clone" push -q origin "refs/tags/$tag"
  echo "$tag" ;;
candidate)
  [ -z "$(git -C "$clone" tag -l "v$version")" ] || die "v$version is already released. Cut the next version."
  # A candidate is what verify proved. Since the VERIFIED commit, only docs and records may change.
  report=$(git -C "$clone" show "origin/$main:.factory/verify-report.md" 2>/dev/null) \
    || die "main has no .factory/verify-report.md: verify the product before cutting a candidate"
  echo "$report" | grep -qE '^Verdict:[[:space:]]*VERIFIED[[:space:]]*$' || die "the verify report on main is not VERIFIED"
  vc=$(echo "$report" | sed -nE 's/^Commit:[[:space:]]*([0-9a-f]{7,40}).*/\1/p' | head -1)
  [ -n "$vc" ] && git -C "$clone" rev-parse -q --verify "$vc^{commit}" >/dev/null \
    || die "the verify report has no 'Commit: <sha>' line naming the commit it verified"
  drift=$(git -C "$clone" diff --name-only "$vc" "origin/$main" | grep -vE '^(README\.md|CHANGELOG\.md|LICENSE|docs/|\.factory/)' || true)
  [ -z "$drift" ] || die "main changed product files since verify proved ${vc:0:12}: $(echo "$drift" | head -5 | tr '\n' ' '). Promote dev and verify again first."
  tag=$(next_rc)
  if git -C "$clone" rev-parse -q --verify "refs/remotes/origin/$rb" >/dev/null; then
    [ -n "$(unported "$clone" "$rb")" ] && die "$rb has commits that are not on $main, so merging main would drop them. Forward-port them first (forward-port.sh):
$(unported "$clone" "$rb" | while read -r c; do git -C "$clone" log -1 --format='  %h %s' "$c"; done)"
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
  git_net -C "$clone" push -q origin "$head:refs/heads/$rb"
  git -C "$clone" tag -a "$tag" "$head" -m "$tag: release candidate"
  git_net -C "$clone" push -q origin "refs/tags/$tag"
  echo "$tag" ;;
final)
  tag="v$version"
  echo "$approved" | grep -qE "^v$version-rc\\.[0-9]+\$" || die "usage: release.sh <clone> final $version <v$version-rc.N>: name the candidate QA passed and the human approved"
  rcsha=$(git -C "$clone" rev-parse -q --verify "$approved^{commit}") || die "no tag $approved"
  qa_passed "$clone" "$rcsha" || die "$approved ($rcsha) has no successful QA Deployment. Only a candidate that passed QA is released."
  if [ -z "$(git -C "$clone" tag -l "$tag")" ]; then
    git -C "$clone" tag -a "$tag" "$rcsha" -m "$tag: released from $approved"
  elif [ "$(git -C "$clone" rev-parse "$tag^{commit}")" != "$rcsha" ]; then
    die "$tag already exists on another commit than $approved"
  fi
  git_net -C "$clone" push -q origin "refs/tags/$tag"
  if ! gh release view "$tag" -R "$repo" >/dev/null 2>&1; then
    # RELEASE.md was written for the human before QA ran. The published notes say what is now true
    # (which candidate, that QA passed it) and leave out the sections about environments and approval.
    src="$clone/.factory/RELEASE.md"; notes=$(mktemp)
    title=$(head -1 "$src" | sed 's/^#* *//')
    { echo "_Released from \`$approved\` (\`${rcsha:0:12}\`), the candidate that passed its QA smoke test and was approved for production. The Attention section below was written before QA ran._"
      echo
      sed 1d "$src" | awk 'tolower($0) ~ /^## *(environments|left for you)/ {skip=1; next} /^## / {skip=0} !skip'
    } > "$notes"
    gh release create "$tag" -R "$repo" --verify-tag --prerelease --title "$title" --notes-file "$notes" >/dev/null
    rm -f "$notes"
  fi
  assets=$(find "$clone/.factory/out/assets" -type f 2>/dev/null || true)
  [ -n "$assets" ] && echo "$assets" | tr '\n' '\0' | xargs -0 gh release upload "$tag" -R "$repo" --clobber >/dev/null
  echo "$tag" ;;
*) die "usage: release.sh <clone> candidate|patch <X.Y.Z> | final <X.Y.Z> <vX.Y.Z-rc.N> | unported <major>" ;;
esac
