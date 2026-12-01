#!/usr/bin/env bash
# migrate-fleet.sh
# One-time: move the fleet repo from one file per product (clusters/local/<slug>.yaml, images
# pinned by a local tag) to one file per product and environment (clusters/local/<slug>-<env>.yaml,
# images pinned by digest in the cluster's registry). Each environment keeps the commit it runs;
# its image is pushed to the registry so it survives a prune of the Docker engine. One fleet
# pull request. Flux's objects keep their names, so nothing is deleted and recreated.
set -euo pipefail
. "$(dirname "$0")/../../factory/scripts/lib.sh"
. "$(dirname "$0")/fleet-lib.sh"
as_owner
DOCKER_HOST=$(docker_host); export DOCKER_HOST
fleet_lock
git -C "$FC" fetch -q origin; git -C "$FC" checkout -q -B platform/per-env-files origin/main
moved=""
for old in "$FC"/clusters/local/*.yaml; do
  slug=$(basename "$old" .yaml)
  grep -q "# pin: dev ref" "$old" 2>/dev/null && grep -q "# pin: prod ref" "$old" || continue   # not an old product file
  clone="$(work_dir)/$slug"; [ -d "$clone/.git" ] || die "no clone for $slug at $clone: cannot rebuild its images"
  repo=$(sed -nE 's|^ *url: ssh://git@github.com/(.*)$|\1|p' "$old" | head -1)
  git -C "$clone" fetch -q --tags origin
  for env in dev qa prod; do
    commit=$(sed -nE "s|^ *commit: \"([0-9a-f]+)\" # pin: $env ref$|\1|p" "$old" | head -1)
    suspended=$(sed -nE "s|^ *suspend: (true\|false) # pin: $env suspend$|\1|p" "$old" | head -1)
    write_pin_file "$slug" "$env" "$repo"
    if [ "$suspended" = false ] && [ "$commit" != "$ZERO_SHA" ]; then
      digest=$(ensure_image "$clone" "$slug" "$commit") || die "no image for $slug $env ($commit)"
      set_pin "$(pin_file "$slug" "$env")" "$env" "$commit" "$digest"
      info "$slug-$env: $commit $digest"
    fi
  done
  git -C "$FC" rm -q "clusters/local/$slug.yaml"; moved="$moved $slug"
done
[ -n "$moved" ] || { git -C "$FC" checkout -q main; echo "nothing to migrate"; exit 0; }
commit_all "$FC" "fleet: one file per product and environment, images by registry digest"
body=$(mktemp); printf 'Migrated:%s.\n\nEach environment keeps the commit it runs. Images are now pinned by digest from the cluster registry (%s).\n' "$moved" "$REG" > "$body"
land "$FC" platform/per-env-files "fleet: one file per environment, images by digest" "$body" >/dev/null || die "could not land the migration"
flux reconcile source git flux-system -n flux-system >/dev/null 2>&1; flux reconcile kustomization flux-system -n flux-system >/dev/null 2>&1
echo "migrated:$moved"
