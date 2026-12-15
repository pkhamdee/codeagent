#!/usr/bin/env bash
# manifests.sh <clone> <env> [commit] [--baseline]
# What a product would apply to the cluster stays inside its own namespace. Renders
# deploy/overlays/<env> at <commit> (default HEAD) and refuses:
#   - any kind outside the list below (a ClusterRole, a ClusterRoleBinding, a CRD, a webhook...);
#   - a Namespace other than <slug>-<env>, and any object placed in another namespace;
#   - a pod that reaches the node: host network, PID or IPC, a privileged container, a hostPath volume.
# Flux applies product manifests with the cluster's own rights, so this check is what keeps a
# product, or a later ticket that edits deploy/, from granting itself the cluster.
# --baseline (the deploy gate) also requires the pod hardening every product carries: no service
# account token, runAsNonRoot, no privilege escalation, resource limits, and a NetworkPolicy.
# Prints "MANIFESTS ok <env>" and exits 0, or prints each problem and exits 1.
set -uo pipefail
. "$(dirname "$0")/lib.sh"

clone=${1:?usage: manifests.sh <clone> <env> [commit] [--baseline]}; env=${2:?usage}; shift 2
rev=HEAD; baseline=0
for a in "$@"; do case "$a" in --baseline) baseline=1 ;; *) rev=$a ;; esac; done
slug=$(basename "$clone"); ns="$slug-$env"
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
git -C "$clone" archive "$rev" deploy 2>/dev/null | tar -x -C "$tmp" 2>/dev/null \
  || { echo "manifests: $rev has no deploy/ directory"; exit 1; }
kubectl kustomize "$tmp/deploy/overlays/$env" > "$tmp/out.yaml" 2> "$tmp/err" \
  || { echo "manifests: kubectl kustomize deploy/overlays/$env failed: $(tail -3 "$tmp/err")"; exit 1; }

# YAML to JSON with whatever parser this machine has: PyYAML (most Linux), or Ruby's built-in YAML
# (macOS has no PyYAML). Neither: refuse, since an unchecked manifest must not pass.
if python3 -c 'import yaml' 2>/dev/null; then
  python3 -c 'import sys, json, yaml; json.dump([d for d in yaml.safe_load_all(open(sys.argv[1])) if d], open(sys.argv[2], "w"))' "$tmp/out.yaml" "$tmp/out.json"
elif command -v ruby >/dev/null 2>&1; then
  ruby -ryaml -rjson -e 'docs = YAML.load_stream(File.read(ARGV[0])).compact; File.write(ARGV[1], JSON.generate(docs))' "$tmp/out.yaml" "$tmp/out.json"
else
  echo "manifests: no YAML parser here (install PyYAML: pip install pyyaml, or Ruby) so the manifests cannot be checked"; exit 1
fi || { echo "manifests: the rendered manifests are not valid YAML"; exit 1; }

python3 - "$tmp/out.json" "$ns" "$baseline" <<'PY'
import sys, json
path, ns, baseline = sys.argv[1], sys.argv[2], sys.argv[3] == "1"
# Namespaced kinds a product may own. Anything else needs the human: add it here, in a reviewed change.
KINDS = {"Deployment", "StatefulSet", "Job", "CronJob", "Service", "Ingress", "ConfigMap", "Secret",
         "ServiceAccount", "Role", "RoleBinding", "NetworkPolicy", "PersistentVolumeClaim",
         "HorizontalPodAutoscaler", "PodDisruptionBudget", "Middleware", "Namespace"}
bad, pods, netpol = [], [], False
docs = [d for d in json.load(open(path)) if isinstance(d, dict)]
for d in docs:
    kind, meta = d.get("kind", "?"), d.get("metadata") or {}
    name = f"{kind}/{meta.get('name', '?')}"
    if kind not in KINDS:
        bad.append(f"{name}: a product may not create a {kind} (only namespaced kinds of its own; see manifests.sh)")
        continue
    if kind == "Namespace":
        if meta.get("name") != ns:
            bad.append(f"{name}: the only namespace a product may create is {ns}")
        continue
    if meta.get("namespace") != ns:
        bad.append(f"{name}: is in namespace {meta.get('namespace') or '(none)'}, not {ns}")
    netpol |= kind == "NetworkPolicy"
    spec = d.get("spec") or {}
    if kind == "CronJob":
        spec = ((spec.get("jobTemplate") or {}).get("spec") or {})
    pod = ((spec.get("template") or {}).get("spec")) if kind in ("Deployment", "StatefulSet", "Job", "CronJob") else None
    if pod is None:
        continue
    pods.append((name, pod))
    for k in ("hostNetwork", "hostPID", "hostIPC"):
        if pod.get(k):
            bad.append(f"{name}: {k} reaches the node")
    for v in pod.get("volumes") or []:
        if "hostPath" in v:
            bad.append(f"{name}: hostPath volume {v.get('name')} reaches the node")
    for c in (pod.get("containers") or []) + (pod.get("initContainers") or []):
        sc = c.get("securityContext") or {}
        if sc.get("privileged"):
            bad.append(f"{name}: container {c.get('name')} is privileged")
        caps = ((sc.get("capabilities") or {}).get("add")) or []
        if any(x in ("ALL", "SYS_ADMIN", "NET_ADMIN", "SYS_PTRACE") for x in caps):
            bad.append(f"{name}: container {c.get('name')} adds capability {caps}")
if baseline:
    for name, pod in pods:
        if pod.get("automountServiceAccountToken") is not False:
            bad.append(f"{name}: set automountServiceAccountToken: false (the app does not call the Kubernetes API)")
        psc = pod.get("securityContext") or {}
        for c in pod.get("containers") or []:
            sc = c.get("securityContext") or {}
            if not (sc.get("runAsNonRoot") or psc.get("runAsNonRoot")):
                bad.append(f"{name}: container {c.get('name')} needs runAsNonRoot: true")
            if sc.get("allowPrivilegeEscalation") is not False:
                bad.append(f"{name}: container {c.get('name')} needs allowPrivilegeEscalation: false")
            lim = (c.get("resources") or {}).get("limits") or {}
            if not ("memory" in lim and "cpu" in lim):
                bad.append(f"{name}: container {c.get('name')} needs resources.limits for cpu and memory")
    if pods and not netpol:
        bad.append(f"no NetworkPolicy in {ns}: limit who can reach the pods and where they can connect")
for b in bad:
    print(f"manifests: {b}")
sys.exit(1 if bad else 0)
PY
rc=$?
[ $rc = 0 ] && echo "MANIFESTS ok $env"
exit $rc
