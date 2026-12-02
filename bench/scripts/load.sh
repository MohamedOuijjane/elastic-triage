#!/usr/bin/env bash
# Load profile against a Cloud Run service, then its metrics and the time it takes to reach zero.
# Usage: bench/scripts/load.sh <service> [output dir]
set -euo pipefail

service="${1:?service name required}"
project="${PROJECT_ID:?PROJECT_ID required}"
region="${REGION:-europe-west1}"
out="${2:-bench/results/$(date -u +%Y%m%dT%H%M%SZ)}/${service}"
mkdir -p "$out"

url="$(gcloud run services describe "$service" --project "$project" --region "$region" --format 'value(status.url)')"
start="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
k6 run -e BASE_URL="$url" -e SUMMARY_FILE="$out/k6-summary.json" bench/k6/load.js | tee "$out/k6.txt" || true
end="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
printf 'start=%s\nend=%s\nurl=%s\n' "$start" "$end" "$url" > "$out/window.txt"

bench/scripts/scale-to-zero.sh "$service" "$end" | tee "$out/scale-to-zero.txt"

# Monitoring data lags a few minutes behind; the scale-to-zero wait above covers it.
now="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
python3 bench/scripts/monitoring.py "$project" "$service" "$start" "$now" "$out"
