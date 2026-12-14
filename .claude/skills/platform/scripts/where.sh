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
echo "hsts=product (the platform sends no Strict-Transport-Security header; a product that needs it sets it)"
echo "manifests=confined (manifests.sh refuses cluster-scoped objects and other namespaces at the gate and at promotion)"
echo "ingress_controller=traefik (namespace kube-system); network_policy=k3s built-in controller (prove a product's policy in verify; this script does not check it)"
if [ $# -gt 0 ]; then
  for e in dev qa prod; do echo "url_$e=$(app_url "$1" "$e")"; done
fi
