#!/usr/bin/env bash
# Time to first response from zero replicas, for each Container App, several runs.
# Each run waits for the app to scale to zero first (about 5 minutes of cool-down).
# Usage: bench/scripts/azure/coldstart.sh <output dir> <app>...
set -euo pipefail
source "$(dirname "$0")/common.sh"

out="${1:?output dir required}"; shift
runs="${RUNS:-5}"
mkdir -p "$out"
csv="$out/coldstart.csv"
[[ -f "$csv" ]] || echo "service,run,time_to_first_response_ms,status" > "$csv"

for run in $(seq 1 "$runs"); do
  for app in "$@"; do
    url="$(app_url "$app")"
    bench/scripts/azure/scale-to-zero.sh "$app" "$(date -u +%Y-%m-%dT%H:%M:%SZ)" >/dev/null
    read -r seconds status < <(curl -s -o /dev/null -w '%{time_total} %{http_code}\n' --max-time 120 \
      "${url}/api/v1/tickets/classify" -H 'Content-Type: application/json' \
      -d '{"id":"cold","subject":"Facture en double","body":"Débité deux fois"}')
    ms="$(awk -v s="$seconds" 'BEGIN { printf "%d", s * 1000 }')"
    echo "${app},${run},${ms},${status}" | tee -a "$csv"
  done
done
