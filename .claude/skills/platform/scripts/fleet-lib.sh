# shellcheck shell=bash
# Sourced by the platform scripts: where a product's environment is pinned in the fleet repo.
# One file per product and environment, so a prod pin (which needs the owner's review when a
# factory bot is set up) never shares a file, or a merge conflict, with dev or QA.
FC="$(work_dir)/_fleet"
REG=$(cfg registry localhost:30500)
# Where this cluster's files live in the fleet repo: one directory per cluster, so a
# laptop's cluster and a server's can share one fleet repo without touching each other.
FLEET_PATH=$(cfg fleet_path clusters/local)
ZERO_SHA=0000000000000000000000000000000000000000
ZERO_DIGEST=sha256:0000000000000000000000000000000000000000000000000000000000000000
pin_file() { echo "$FC/$FLEET_PATH/$1-$2.yaml"; }   # pin_file <slug> <env>

# write_pin_file <slug> <env> <owner/repo>: a suspended environment, waiting for its first promotion.
write_pin_file() {
  local slug=$1 env=$2 repo=$3 host tls=""
  host=$(app_host "$slug" "$env")
  if [ -n "$TLS_RESOLVER" ]; then
    # A merge patch: it adds to the Ingress's annotations and keeps the product's own.
    tls="
    - target:
        kind: Ingress
      patch: |
        apiVersion: networking.k8s.io/v1
        kind: Ingress
        metadata:
          name: any
          annotations:
            traefik.ingress.kubernetes.io/router.tls: \"true\"
            traefik.ingress.kubernetes.io/router.tls.certresolver: $TLS_RESOLVER"
  fi
  cat > "$(pin_file "$slug" "$env")" <<YAML
apiVersion: source.toolkit.fluxcd.io/v1
kind: GitRepository
metadata:
  name: $slug-$env
  namespace: flux-system
spec:
  suspend: true # pin: $env suspend
  interval: 1m
  url: ssh://git@github.com/$repo
  secretRef:
    name: $slug-deploy-key
  ref:
    commit: "$ZERO_SHA" # pin: $env ref
---
apiVersion: kustomize.toolkit.fluxcd.io/v1
kind: Kustomization
metadata:
  name: $slug-$env
  namespace: flux-system
spec:
  suspend: true # pin: $env suspend
  interval: 5m
  path: ./deploy/overlays/$env
  prune: true
  wait: true
  timeout: 5m
  sourceRef:
    kind: GitRepository
    name: $slug-$env
  images:
    - name: $slug
      newName: $REG/$slug
      digest: "$ZERO_DIGEST" # pin: $env image
  patches:
    # Images come from the cluster's registry by digest: pull when the node does not have them.
    - target:
        kind: Deployment
      patch: |
        - op: add
          path: /spec/template/spec/containers/0/imagePullPolicy
          value: IfNotPresent
    # The hostname is the cluster's, not the product's: the same overlay serves under any domain.
    - target:
        kind: Ingress
      patch: |
        - op: replace
          path: /spec/rules/0/host
          value: $host$tls
YAML
  confine_pin "$(pin_file "$slug" "$env")" "$slug" "$env"
}

# confine_pin <file> <slug> <env>: Flux applies this environment as a service account that may act
# only inside <slug>-<env>, not as the controller's cluster-admin. The fleet owns the namespace (a
# product's own Namespace object is dropped), and prune is disabled on it, so no change to a pin
# file or a product can delete a namespace and everything in it. Safe to run again.
confine_pin() {
  local f=$1 slug=$2 env=$3 ns="$2-$3" tmp
  grep -q 'serviceAccountName:' "$f" && return 0
  tmp=$(mktemp)
  cat > "$tmp" <<YAML
# The namespace is the fleet's: Flux applies $slug's $env manifests as $ns-deployer, which may act only here.
apiVersion: v1
kind: Namespace
metadata:
  name: $ns
  annotations:
    kustomize.toolkit.fluxcd.io/prune: disabled
---
apiVersion: v1
kind: ServiceAccount
metadata:
  name: $ns-deployer
  namespace: flux-system
---
apiVersion: rbac.authorization.k8s.io/v1
kind: RoleBinding
metadata:
  name: $ns-deployer
  namespace: $ns
roleRef:
  apiGroup: rbac.authorization.k8s.io
  kind: ClusterRole
  name: admin
subjects:
  - kind: ServiceAccount
    name: $ns-deployer
    namespace: flux-system
---
apiVersion: rbac.authorization.k8s.io/v1
kind: Role
metadata:
  name: $ns-deployer-traefik
  namespace: $ns
rules:
  - apiGroups: ["traefik.io"]
    resources: ["middlewares"]
    verbs: ["*"]
---
apiVersion: rbac.authorization.k8s.io/v1
kind: RoleBinding
metadata:
  name: $ns-deployer-traefik
  namespace: $ns
roleRef:
  apiGroup: rbac.authorization.k8s.io
  kind: Role
  name: $ns-deployer-traefik
subjects:
  - kind: ServiceAccount
    name: $ns-deployer
    namespace: flux-system
---
YAML
  awk -v ns="$ns" '
    { print }
    /^kind: Kustomization$/ { k = 1 }
    k && /^  prune: true$/ { print "  serviceAccountName: " ns "-deployer"; print "  targetNamespace: " ns; k = 0 }
  ' "$f" >> "$tmp"
  cat >> "$tmp" <<'YAML'
    # The namespace is the fleet's (above): drop the product's own Namespace object.
    - target:
        kind: Namespace
      patch: |
        $patch: delete
        apiVersion: v1
        kind: Namespace
        metadata:
          name: any
YAML
  mv "$tmp" "$f"
}

# set_pin <file> <env> <commit> <digest>: point the environment at a commit and image, unsuspended.
set_pin() {
  sed_i -E \
    -e "s|^( *commit: )\"[0-9a-f]+\"( # pin: $2 ref)$|\1\"$3\"\2|" \
    -e "s|^( *digest: )\"[^\"]*\"( # pin: $2 image)$|\1\"$4\"\2|" \
    -e "s|^( *suspend: )(true\|false)( # pin: $2 suspend)$|\1false\3|" "$1"
}
pin_commit() { sed -nE "s|^ *commit: \"([0-9a-f]+)\" # pin: $2 ref$|\1|p" "$1" | head -1; }   # <file-or-stdin> <env>
pin_digest() { sed -nE "s|^ *digest: \"([^\"]*)\" # pin: $2 image$|\1|p" "$1" | head -1; }

# fleet_lock / fleet_unlock: the fleet clone has one working tree; one script in it at a time.
fleet_lock() {
  local n=0
  until mkdir "$FC/.git/factory.lock" 2>/dev/null; do
    n=$((n + 1)); [ $n -gt 120 ] && die "the fleet clone has been locked for 10 minutes ($FC/.git/factory.lock). Remove it if no promotion is running."
    sleep 5
  done
  trap 'rmdir "$FC/.git/factory.lock" 2>/dev/null' EXIT
}

# smoke_at <clone> <sha> <url>: that commit's own smoke test, run without the factory's credentials.
smoke_at() {
  local wt out rc mins; mins=$(cfg smoke_timeout_min 5)
  wt=$(mktemp -d)/src; git -C "$1" worktree add -q --detach "$wt" "$2" || return 1
  out=$(scrubbed "$wt" perl -e 'alarm shift; exec @ARGV' "$((mins * 60))" bash deploy/smoke.sh "$3" 2>&1); rc=$?
  git -C "$1" worktree remove --force "$wt"
  echo "$out" | tail -20
  [ $rc -eq 142 ] && echo "the smoke test did not finish in $mins minutes"
  return $rc
}

# ensure_image <clone> <slug> <sha>: the image for exactly this commit is in the registry, built
# once. Prints its digest (sha256:...). An image that exists is never rebuilt, so what QA tested
# is byte for byte what prod runs.
ensure_image() {
  local clone=$1 slug=$2 sha=$3 ref wt
  ref="$REG/$slug:${sha:0:12}"
  if ! docker pull -q "$ref" >/dev/null 2>&1; then
    if docker image inspect "$slug:${sha:0:12}" >/dev/null 2>&1; then
      docker tag "$slug:${sha:0:12}" "$ref"            # built before the registry existed
    else
      wt=$(mktemp -d)/src
      git -C "$clone" worktree add -q --detach "$wt" "$sha" || { echo "cannot check out $sha" >&2; return 1; }
      info "building $ref"
      docker build -q -t "$ref" --label "org.opencontainers.image.revision=$sha" \
        --label "org.opencontainers.image.source=https://github.com/$(repo_of "$clone")" "$wt" >&2 \
        || { git -C "$clone" worktree remove --force "$wt"; echo "docker build of $sha failed" >&2; return 1; }
      git -C "$clone" worktree remove --force "$wt"
    fi
    docker push -q "$ref" >&2 || { echo "could not push $ref (is the registry up? platform/scripts/bootstrap.sh)" >&2; return 1; }
  fi
  docker image inspect --format '{{range .RepoDigests}}{{println .}}{{end}}' "$ref" | sed -n "s|^$REG/$slug@||p" | head -1
}
