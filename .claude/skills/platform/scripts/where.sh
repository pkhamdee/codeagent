#!/usr/bin/env bash
# where.sh [slug]   print this machine's platform facts, one `key=value` per line: the Docker
#                   socket, the registry, the fleet path, the app domain, and for a product
#                   its three URLs. Skills read these instead of assuming a laptop or a server.
# Read-only; factory agents may run it.
set -uo pipefail
. "$(dirname "$0")/../../factory/scripts/lib.sh"
. "$(dirname "$0")/fleet-lib.sh"
echo "docker_host=$(docker_host)"
echo "registry=$REG"
echo "fleet_path=$FLEET_PATH"
echo "app_domain=$APP_DOMAIN"
echo "tls=$([ -n "$TLS_RESOLVER" ] && echo yes || echo no)"
# What the platform already does for every product, and what each product must still do itself,
# so a security review neither asks a product to rebuild the platform nor assumes the platform covers more.
if [ -n "$TLS_RESOLVER" ]; then
  echo "http_to_https_redirect=platform (Traefik redirects port 80 to 443 for every host; a product adds no redirect)"
else
  echo "http_to_https_redirect=none (no TLS on this machine)"
fi
if [ "$(cfg platform_baseline on)" = on ]; then
  echo "security_headers=platform (X-Content-Type-Options: nosniff and Referrer-Policy on every response; a product sets its own Content-Security-Policy and frame rules)"
  if [ -n "$TLS_RESOLVER" ]; then echo "hsts=platform (Strict-Transport-Security max-age=31536000 on every response)"
  else echo "hsts=none (no TLS on this machine)"; fi
  echo "inflight_limit=platform (at most $(cfg platform_inflight_per_host 256) requests in flight per product host, at Traefik)"
else
  echo "security_headers=product (platform_baseline is off)"
  echo "hsts=product (platform_baseline is off)"
fi
policy=$(kubectl -n kube-system get svc traefik -o jsonpath='{.spec.externalTrafficPolicy}' 2>/dev/null || true)
if [ "$policy" = Local ]; then
  echo "client_ip=visible (Traefik's Service uses externalTrafficPolicy Local, so a per-client limit can key on the client address)"
else
echo "client_ip=not visible (Traefik's Service uses externalTrafficPolicy ${policy:-Cluster, or the cluster could not be read}: behind the node's load balancer every client arrives from one address, so a per-client rate limit, in Traefik or in the app, is one bucket shared by everyone. Do not require one; cap work per request and in flight instead)"
fi
echo "manifests=confined (manifests.sh refuses cluster-scoped objects and other namespaces at the gate and at promotion)"
echo "ingress_controller=traefik (namespace kube-system); network_policy=k3s built-in controller (prove a product's policy in verify; this script does not check it)"
if [ $# -gt 0 ]; then
  for e in dev qa prod; do echo "url_$e=$(app_url "$1" "$e")"; done
fi
