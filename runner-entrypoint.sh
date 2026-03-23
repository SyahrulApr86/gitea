#!/bin/sh
set -eu

escape_sed() {
  printf '%s' "$1" | sed 's/[|&\\]/\\&/g'
}

config_file="/data/config.yaml"
template_file="/runner-config.template.yaml"

runner_capacity="${GITEA_RUNNER_CAPACITY:-1}"
cache_port="${GITEA_RUNNER_CACHE_PORT:-37667}"
cache_host="${GITEA_RUNNER_CACHE_HOST:-}"
cache_route_target="${GITEA_RUNNER_CACHE_ROUTE_TARGET:-}"
job_network="${GITEA_RUNNER_JOB_NETWORK:-gitea-app_default}"
container_options="${GITEA_RUNNER_CONTAINER_OPTIONS:---add-host=host.docker.internal:host-gateway}"

if [ -z "$cache_host" ]; then
  if [ -n "$cache_route_target" ]; then
    attempts=0
    expected_prefix="$(printf '%s' "$cache_route_target" | cut -d. -f1-3)."
    while [ "$attempts" -lt 30 ] && [ -z "$cache_host" ]; do
      candidate_host="$(ip route get "$cache_route_target" 2>/dev/null | awk '{for (i = 1; i <= NF; i++) if ($i == "src") {print $(i + 1); exit}}')"
      case "$candidate_host" in
        "$expected_prefix"*)
          cache_host="$candidate_host"
          ;;
      esac
      [ -n "$cache_host" ] || sleep 1
      attempts=$((attempts + 1))
    done
  else
    cache_host="$(ip route | awk '/default/ {print $3; exit}')"
  fi
fi

if [ -z "$cache_host" ]; then
  echo "Unable to determine a routable runner cache host. Set GITEA_RUNNER_CACHE_HOST explicitly." >&2
  exit 1
fi

mkdir -p /data /data/cache

sed \
  -e "s|__RUNNER_CAPACITY__|$(escape_sed "$runner_capacity")|g" \
  -e "s|__CACHE_HOST__|$(escape_sed "$cache_host")|g" \
  -e "s|__CACHE_PORT__|$(escape_sed "$cache_port")|g" \
  -e "s|__JOB_NETWORK__|$(escape_sed "$job_network")|g" \
  -e "s|__CONTAINER_OPTIONS__|$(escape_sed "$container_options")|g" \
  "$template_file" > "$config_file"

export CONFIG_FILE="$config_file"

echo "Rendered act_runner config with cache ${cache_host}:${cache_port} on job network ${job_network}" >&2

exec /sbin/tini -- run.sh
