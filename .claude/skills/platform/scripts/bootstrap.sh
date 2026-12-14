#!/usr/bin/env bash
# bootstrap.sh
# One-time platform setup for this machine's cluster (factory.toml / factory.local.toml):
#   - Flux, synced from <fleet_path> in the private fleet repository. A missing Flux is installed
#     the pull-request way: the manifests land on the fleet's protected main by PR, then are
#     applied here with a read-only deploy key. So every change to what runs is a pull request,
#     a second cluster can join the same fleet under its own path, and re-running never needs
#     the fleet's protection turned off.
#   - the image registry (registry_mode: nodeport on a laptop, where Docker reaches the cluster
#     through a port; hostnetwork on a server, bound to the node's loopback only);
#   - with tls_resolver set, HTTPS from Let's Encrypt through k3s's Traefik.
# Safe to run again: it checks and repairs.
set -euo pipefail
. "$(dirname "$0")/../../factory/scripts/lib.sh"
. "$(dirname "$0")/fleet-lib.sh"

as_owner   # installing Flux and protecting the fleet repo needs the owner
ctx=$(cfg kube_context ""); fleet="$(owner)/$(cfg fleet_repo factory-fleet)"
if [ -n "$ctx" ] && [ "$(kubectl config current-context 2>/dev/null)" != "$ctx" ]; then
  die "kubectl context is $(kubectl config current-context 2>/dev/null), expected $ctx (factory kube_context)"
fi
kubectl get nodes >/dev/null 2>&1 || die "kubectl cannot reach the cluster"
command -v flux >/dev/null || die "the flux CLI is missing (https://fluxcd.io/flux/installation/)"
flux check --pre >/dev/null || die "flux check --pre failed"

# The fleet repository and its local clone.
if ! gh repo view "$fleet" --json name >/dev/null 2>&1; then
  gh repo create "$fleet" --private --description "What runs where: the factory's Flux fleet" --add-readme >/dev/null
  info "created $fleet"
fi
protect_repo "$fleet"; invite_bot "$fleet"
gh repo edit "$fleet" --delete-branch-on-merge --enable-squash-merge --enable-rebase-merge >/dev/null 2>&1 || true
if [ ! -d "$FC/.git" ]; then mkdir -p "$(work_dir)"; git clone -q "git@github.com:$fleet.git" "$FC" 2>/dev/null || gh repo clone "$fleet" "$FC" -- -q; fi
fleet_lock
git -C "$FC" fetch -q origin && git -C "$FC" checkout -q main && git -C "$FC" reset -q --hard origin/main

# fleet_pr <branch> <title> <body>: land whatever changed in the fleet clone, by pull request.
fleet_pr() {
  [ -n "$(dirty "$FC")" ] || { git -C "$FC" checkout -q main; return 0; }
  commit_all "$FC" "$2"
  local b; b=$(mktemp); echo "$3" > "$b"
  land "$FC" "$1" "$2" "$b" >/dev/null || die "could not land '$2' in the fleet repo"
  git -C "$FC" checkout -q main 2>/dev/null || true
}

# ---------------------------------------------------------------- Flux
if kubectl get ns flux-system >/dev/null 2>&1 && flux check >/dev/null 2>&1; then
  src=$(kubectl -n flux-system get gitrepository flux-system -o jsonpath='{.spec.url}' 2>/dev/null || true)
  pth=$(kubectl -n flux-system get kustomization flux-system -o jsonpath='{.spec.path}' 2>/dev/null || true)
  case "$src" in *"$fleet"*) ;; *) die "Flux is installed but syncs from '$src', not $fleet. Uninstall it (flux uninstall) or change fleet_repo." ;; esac
  [ "${pth#./}" = "$FLEET_PATH" ] || die "Flux syncs $pth of the fleet, but fleet_path is $FLEET_PATH on this machine"
  info "Flux is installed and synced from $fleet:$FLEET_PATH"
else
  info "installing Flux, synced from $fleet:$FLEET_PATH"
  git -C "$FC" checkout -q -B "platform/flux-$(basename "$FLEET_PATH")" origin/main
  mkdir -p "$FC/$FLEET_PATH/flux-system"
  flux install --export > "$FC/$FLEET_PATH/flux-system/gotk-components.yaml"
  cat > "$FC/$FLEET_PATH/flux-system/gotk-sync.yaml" <<YAML
apiVersion: source.toolkit.fluxcd.io/v1
kind: GitRepository
metadata:
  name: flux-system
  namespace: flux-system
spec:
  interval: 1m0s
  ref:
    branch: main
  secretRef:
    name: flux-system
  url: ssh://git@github.com/$fleet
---
apiVersion: kustomize.toolkit.fluxcd.io/v1
kind: Kustomization
metadata:
  name: flux-system
  namespace: flux-system
spec:
  interval: 10m0s
  path: ./$FLEET_PATH
  prune: true
  sourceRef:
    kind: GitRepository
    name: flux-system
YAML
  printf 'apiVersion: kustomize.config.k8s.io/v1beta1\nkind: Kustomization\nresources:\n  - gotk-components.yaml\n  - gotk-sync.yaml\n' \
    > "$FC/$FLEET_PATH/flux-system/kustomization.yaml"
  fleet_pr "platform/flux-$(basename "$FLEET_PATH")" "platform: Flux for $FLEET_PATH" \
    "Installs Flux for the cluster that syncs \`$FLEET_PATH\`. Applied by bootstrap.sh with a read-only deploy key."
  kubectl apply -f "$FC/$FLEET_PATH/flux-system/gotk-components.yaml" >/dev/null
  kubectl -n flux-system wait --for=condition=Available deployment --all --timeout=300s >/dev/null
  if ! kubectl -n flux-system get secret flux-system >/dev/null 2>&1; then
    flux create secret git flux-system --namespace flux-system --url="ssh://git@github.com/$fleet" \
      --ssh-key-algorithm=ed25519 >/dev/null
    pub=$(kubectl -n flux-system get secret flux-system -o jsonpath='{.data.identity\.pub}' | base64 -d)
    t=$(mktemp); echo "$pub" > "$t"
    gh repo deploy-key add "$t" -R "$fleet" --title "flux $(hostname -s) $FLEET_PATH" >/dev/null; rm -f "$t"
  fi
  kubectl apply -f "$FC/$FLEET_PATH/flux-system/gotk-sync.yaml" >/dev/null
  flux reconcile kustomization flux-system --with-source >/dev/null 2>&1 || true
fi

# ---------------------------------------------------------------- the image registry
reg=$(cfg registry localhost:30500); port=${reg##*:}; mode=$(cfg registry_mode nodeport)
if [ ! -f "$FC/$FLEET_PATH/registry.yaml" ]; then
  git -C "$FC" checkout -q -B "platform/registry-$(basename "$FLEET_PATH")" origin/main
  if [ "$mode" = hostnetwork ]; then
    net='      hostNetwork: true
      dnsPolicy: ClusterFirstWithHostNet'
    addr="127.0.0.1:$port"; svc=""
  else
    net=""; addr="0.0.0.0:5000"
    svc="---
apiVersion: v1
kind: Service
metadata:
  name: registry
  namespace: factory-registry
spec:
  type: NodePort
  selector:
    app: registry
  ports:
    - port: 5000
      targetPort: 5000
      nodePort: $port"
  fi
  cat > "$FC/$FLEET_PATH/registry.yaml" <<YAML
apiVersion: v1
kind: Namespace
metadata:
  name: factory-registry
---
apiVersion: v1
kind: PersistentVolumeClaim
metadata:
  name: data
  namespace: factory-registry
spec:
  accessModes: [ReadWriteOnce]
  resources:
    requests:
      storage: 10Gi
---
apiVersion: apps/v1
kind: Deployment
metadata:
  name: registry
  namespace: factory-registry
spec:
  replicas: 1
  strategy:
    type: Recreate
  selector:
    matchLabels:
      app: registry
  template:
    metadata:
      labels:
        app: registry
    spec:
$net
      containers:
        - name: registry
          image: registry:2.8.3
          env:
            - name: REGISTRY_STORAGE_DELETE_ENABLED
              value: "true"
            - name: REGISTRY_HTTP_ADDR
              value: "$addr"
          resources:
            requests:
              cpu: 10m
              memory: 32Mi
            limits:
              memory: 256Mi
          volumeMounts:
            - name: data
              mountPath: /var/lib/registry
      volumes:
        - name: data
          persistentVolumeClaim:
            claimName: data
$svc
YAML
  fleet_pr "platform/registry-$(basename "$FLEET_PATH")" "platform: image registry for $FLEET_PATH ($reg, $mode)" \
    "Images are pushed here once per commit and every environment pins a digest."
fi

# ---------------------------------------------------------------- the platform's security baseline
# Every product gets these from Traefik's entry point, so no product rebuilds them (where.sh tells the
# security review what is covered). Not here: a per-client rate limit. Traefik's Service has
# externalTrafficPolicy Cluster, so behind the node's load balancer every client arrives from one
# source address, and a per-IP limit would be one bucket shared by everyone.
ep=web; [ -n "$TLS_RESOLVER" ] && ep=websecure
if [ "$(cfg platform_baseline on)" = on ]; then
  git -C "$FC" checkout -q -B "platform/baseline-$(basename "$FLEET_PATH")" origin/main
  sts=""; [ -n "$TLS_RESOLVER" ] && sts="
    stsSeconds: 31536000"
  cat > "$FC/$FLEET_PATH/platform-baseline.yaml" <<YAML
# Applied to every request on Traefik's $ep entry point (traefik-config.yaml), for every product.
apiVersion: traefik.io/v1alpha1
kind: Middleware
metadata:
  name: platform-headers
  namespace: kube-system
spec:
  headers:
    contentTypeNosniff: true
    referrerPolicy: strict-origin-when-cross-origin$sts
---
# A flood of slow requests to one product cannot pin all of Traefik's connections to it.
apiVersion: traefik.io/v1alpha1
kind: Middleware
metadata:
  name: platform-inflight
  namespace: kube-system
spec:
  inFlightReq:
    amount: $(cfg platform_inflight_per_host 256)
    sourceCriterion:
      requestHost: true
---
apiVersion: traefik.io/v1alpha1
kind: Middleware
metadata:
  name: platform-baseline
  namespace: kube-system
spec:
  chain:
    middlewares:
      - name: platform-headers
      - name: platform-inflight
YAML
  fleet_pr "platform/baseline-$(basename "$FLEET_PATH")" "platform: security headers and an in-flight cap for every product" \
    "Every product gets nosniff, a referrer policy, HSTS when TLS is on, and at most $(cfg platform_inflight_per_host 256) requests in flight per host, from Traefik's $ep entry point."
fi
baseline_mw=""
# Indented to sit under ports.<entry point>.http inside valuesContent (10 spaces). At 6 it parsed as
# ports.middlewares, which Traefik ignores: the baseline was never applied (bangkok-weather-lite verify).
[ "$(cfg platform_baseline on)" = on ] && baseline_mw="
          middlewares:
            - kube-system-platform-baseline@kubernetescrd"

# ---------------------------------------------------------------- HTTPS
# Written every time, so a change here reaches a cluster that is already set up. No change, no pull request.
if [ -z "$TLS_RESOLVER" ] && [ -n "$baseline_mw" ]; then
  git -C "$FC" checkout -q -B "platform/traefik-$(basename "$FLEET_PATH")" origin/main
  cat > "$FC/$FLEET_PATH/traefik-config.yaml" <<YAML
# k3s's bundled Traefik: the platform baseline (platform-baseline.yaml) on the web entry point.
apiVersion: helm.cattle.io/v1
kind: HelmChartConfig
metadata:
  name: traefik
  namespace: kube-system
spec:
  valuesContent: |-
    ports:
      web:
        http:$baseline_mw
YAML
  fleet_pr "platform/traefik-$(basename "$FLEET_PATH")" "platform: the security baseline on Traefik's web entry point" \
    "Every product's requests pass the platform baseline middleware."
fi
if [ -n "$TLS_RESOLVER" ]; then
  git -C "$FC" checkout -q -B "platform/tls-$(basename "$FLEET_PATH")" origin/main
  cat > "$FC/$FLEET_PATH/traefik-config.yaml" <<YAML
# k3s's bundled Traefik: Let's Encrypt certificates (TLS-ALPN-01, which needs only port 443), kept on a volume.
apiVersion: helm.cattle.io/v1
kind: HelmChartConfig
metadata:
  name: traefik
  namespace: kube-system
spec:
  valuesContent: |-
    persistence:
      enabled: true
      size: 128Mi
      path: /data
    podSecurityContext:
      fsGroup: 65532
      fsGroupChangePolicy: OnRootMismatch
    deployment:
      initContainers:
        - name: acme-permissions
          image: busybox:1.37
          command: ["sh", "-c", "touch /data/acme.json; chmod 600 /data/acme.json"]
          volumeMounts:
            - name: data
              mountPath: /data
    ports:
      web:
        http:
          redirections:
            entryPoint:
              to: websecure
              scheme: https
              permanent: true
      websecure:
        http:$baseline_mw
    certificatesResolvers:
      $TLS_RESOLVER:
        acme:
          storage: /data/acme.json
          tlsChallenge: true
YAML
  fleet_pr "platform/tls-$(basename "$FLEET_PATH")" "platform: HTTPS from Let's Encrypt ($TLS_RESOLVER)" \
    "Traefik gets certificates for each app host on first request. Apps opt in through their fleet pin files."
fi

flux reconcile source git flux-system -n flux-system >/dev/null 2>&1 || true
flux reconcile kustomization flux-system -n flux-system >/dev/null 2>&1 || true
end=$(( $(date +%s) + 300 ))
until kubectl -n factory-registry rollout status deployment/registry --timeout=20s >/dev/null 2>&1; do
  [ "$(date +%s)" -gt "$end" ] && die "the registry did not start (kubectl -n factory-registry get pods)"
  sleep 5
done
flux get kustomizations -A >&2
echo "$FC"
