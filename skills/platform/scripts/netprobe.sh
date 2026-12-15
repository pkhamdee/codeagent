#!/usr/bin/env bash
# netprobe.sh <clone> <env>
# Prove that an environment's NetworkPolicy keeps other namespaces out, by asking from one.
# The security review requires the policy and its proof (where.sh says so), but the proof needs a
# pod, and no factory agent may create one: two products' verify runs stopped at that wall and
# waited for the human. The conductor runs this after a promotion; the verify run cites its output.
#
# It starts one throwaway pod, netprobe-<slug>-<env>, in the `default` namespace, from the product's
# own image (already on the node), and from inside it asks, with a 5 second limit each:
#   control: Traefik's Service in kube-system  -> must answer, or the probe proves nothing
#   server:  the product pod's own port        -> must not answer
# kubectl removes the pod when the command ends. Nothing else is created or changed.
# Limits, printed with the result: it proves ingress from another namespace only. Egress, and a
# pod inside the product's own namespace, are not tried.
#
# Prints what it saw, then one line, and writes both to <clone>/.factory/out/netpol-probe-<env>.txt:
#   NETPOL <env> HOLDS      exit 0
#   NETPOL <env> FAILS      exit 1: the server answered a pod it should not
#   NETPOL <env> UNPROVEN <why>   exit 3: no policy, no running pod, no wget or curl in the image,
#                                 or the control did not answer
set -uo pipefail
. "$(dirname "$0")/../../factory/scripts/lib.sh"
clone=${1:?usage: netprobe.sh <clone> <env>}; env=${2:?usage: netprobe.sh <clone> dev|qa|prod}
case "$env" in dev|qa|prod) ;; *) die "env is dev, qa or prod" ;; esac
require_reviewed
clone=$(main_clone "$clone"); slug=$(basename "$clone"); ns="$slug-$env"
ctx=$(cfg kube_context "")
k() { kubectl ${ctx:+--context "$ctx"} "$@"; }
mkdir -p "$clone/.factory/out"; rec="$clone/.factory/out/netpol-probe-$env.txt"
done_() { # done_ <code> <verdict line>
  { echo "$log"; echo "limits: ingress from another namespace only; egress and a pod inside $ns are not tried"; echo "$2"; } | tee "$rec"
  exit "$1"
}
log="netprobe $ns at $(date -u +%FT%TZ)"
[ -n "$(k get networkpolicy -n "$ns" -o name 2>/dev/null)" ] || done_ 3 "NETPOL $env UNPROVEN no NetworkPolicy in $ns"
pod=$(k get pods -n "$ns" --field-selector=status.phase=Running -o jsonpath='{.items[0].metadata.name}' 2>/dev/null)
[ -n "$pod" ] || done_ 3 "NETPOL $env UNPROVEN no running pod in $ns"
ip=$(k get pod "$pod" -n "$ns" -o jsonpath='{.status.podIP}')
port=$(k get pod "$pod" -n "$ns" -o jsonpath='{.spec.containers[0].ports[0].containerPort}'); port=${port:-8080}
image=$(k get pod "$pod" -n "$ns" -o jsonpath='{.spec.containers[0].image}')
control=$(k get svc traefik -n kube-system -o jsonpath='{.spec.clusterIP}' 2>/dev/null)
[ -n "$ip" ] && [ -n "$image" ] && [ -n "$control" ] || done_ 3 "NETPOL $env UNPROVEN could not read the pod's address, its image, or Traefik's Service"
log="$log
server pod $pod at $ip:$port; control: Traefik's Service at $control:80; probe pod in namespace default"
probe="netprobe-$slug-$env"
k delete pod "$probe" -n default --ignore-not-found --wait=true >/dev/null 2>&1
out=$(k run "$probe" -n default --rm -i --restart=Never --quiet --image="$image" --image-pull-policy=IfNotPresent \
  --labels=app.kubernetes.io/name=netprobe --command -- sh -c '
    if command -v curl >/dev/null 2>&1; then ask() { [ "$(curl -s -o /dev/null -m 5 -w "%{http_code}" "$1")" != 000 ]; }
    elif command -v wget >/dev/null 2>&1; then ask() { wget -T 5 -S -O /dev/null "$1" 2>&1 | grep -q "HTTP/"; }
    else echo "tool: none"; exit 0; fi
    ask "http://'"$control"':80/" && echo "control: answered" || echo "control: no answer"
    ask "http://'"$ip"':'"$port"'/" && echo "server: ANSWERED" || echo "server: no answer"
  ' 2>&1)
k delete pod "$probe" -n default --ignore-not-found --wait=false >/dev/null 2>&1
log="$log
$out"
case "$out" in
  *"tool: none"*) done_ 3 "NETPOL $env UNPROVEN the product's image has neither curl nor wget to ask with" ;;
  *"control: answered"*"server: no answer"*) done_ 0 "NETPOL $env HOLDS" ;;
  *"control: answered"*"server: ANSWERED"*) done_ 1 "NETPOL $env FAILS" ;;
  *) done_ 3 "NETPOL $env UNPROVEN the control did not answer, so silence from the server proves nothing" ;;
esac
