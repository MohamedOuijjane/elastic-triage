#!/usr/bin/env bash
# Load profile against a Container App, then its Azure Monitor metrics and the time it takes to
# reach zero replicas.
# Usage: bench/scripts/azure/load.sh <app> [output dir]
set -euo pipefail
source "$(dirname "$0")/common.sh"

app="${1:?app name required}"
out="${2:-bench/results/azure-$(date -u +%Y%m%dT%H%M%SZ)}/${app}"
mkdir -p "$out"

url="$(app_url "$app")"
start="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
k6_run -e BASE_URL="$url" -e SUMMARY_FILE="$out/k6-summary.json" bench/k6/load.js | tee "$out/k6.txt" || true
end="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
printf 'start=%s\nend=%s\nurl=%s\n' "$start" "$end" "$url" > "$out/window.txt"

# A pinned app never reaches zero: skip the wait, keep the metrics.
if [[ "${SKIP_ZERO:-false}" == "true" ]]; then
  echo "scale_to_zero_seconds=n/a (min replicas > 0)" | tee "$out/scale-to-zero.txt"
  sleep 180 # Azure Monitor lags a few minutes behind.
else
  bench/scripts/azure/scale-to-zero.sh "$app" "$end" | tee "$out/scale-to-zero.txt"
fi

now="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
python3 bench/scripts/azure/metrics.py "$(app_id "$app")" "$start" "$now" "$out"
