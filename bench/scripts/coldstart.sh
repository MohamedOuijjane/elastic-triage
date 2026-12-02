#!/usr/bin/env bash
# Time to first response from zero instances, for each service, several runs.
# Each run waits for the service to scale to zero first, so a full run takes a while.
# Usage: bench/scripts/coldstart.sh <output dir> <service>...
set -euo pipefail

out="${1:?output dir required}"; shift
project="${PROJECT_ID:?PROJECT_ID required}"
region="${REGION:-europe-west1}"
runs="${RUNS:-5}"
mkdir -p "$out"
csv="$out/coldstart.csv"
[[ -f "$csv" ]] || echo "service,run,time_to_first_response_ms,status" > "$csv"

for run in $(seq 1 "$runs"); do
  for service in "$@"; do
    url="$(gcloud run services describe "$service" --project "$project" --region "$region" --format 'value(status.url)')"
    bench/scripts/scale-to-zero.sh "$service" "$(date -u +%Y-%m-%dT%H:%M:%SZ)" >/dev/null
    read -r seconds status < <(curl -s -o /dev/null -w '%{time_total} %{http_code}\n' --max-time 60 \
      "${url}/api/v1/tickets/classify" -H 'Content-Type: application/json' \
      -d '{"id":"cold","subject":"Facture en double","body":"Débité deux fois"}')
    ms="$(awk -v s="$seconds" 'BEGIN { printf "%d", s * 1000 }')"
    echo "${service},${run},${ms},${status}" | tee -a "$csv"
  done
done
