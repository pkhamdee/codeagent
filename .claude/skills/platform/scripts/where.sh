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
if [ $# -gt 0 ]; then
  for e in dev qa prod; do echo "url_$e=$(app_url "$1" "$e")"; done
fi
