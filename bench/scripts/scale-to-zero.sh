#!/usr/bin/env bash
# Polls the instance count of a service until it reaches zero, and prints how long it took.
# Usage: bench/scripts/scale-to-zero.sh <service> <load end, ISO 8601 UTC>
set -euo pipefail

service="${1:?service name required}"
since="${2:?load end time required}"
project="${PROJECT_ID:?PROJECT_ID required}"
timeout_s="${TIMEOUT_S:-2700}"

instances() {
  local now
  now="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
  curl -fsS -G "https://monitoring.googleapis.com/v3/projects/${project}/timeSeries" \
    -H "Authorization: Bearer $(gcloud auth print-access-token)" \
    --data-urlencode "filter=metric.type=\"run.googleapis.com/container/instance_count\" AND resource.labels.service_name=\"${service}\"" \
    --data-urlencode "interval.startTime=$(date -u -d '-3 min' +%Y-%m-%dT%H:%M:%SZ)" \
    --data-urlencode "interval.endTime=${now}" \
    --data-urlencode "aggregation.alignmentPeriod=60s" \
    --data-urlencode "aggregation.perSeriesAligner=ALIGN_MAX" \
    --data-urlencode "aggregation.crossSeriesReducer=REDUCE_SUM" |
    jq '[.timeSeries[]?.points[0].value.int64Value // 0 | tonumber] | add // 0'
}

deadline=$(( $(date +%s) + timeout_s ))
while (( $(date +%s) < deadline )); do
  count="$(instances)"
  echo "$(date -u +%H:%M:%S) instances=${count}"
  if [[ "$count" == "0" ]]; then
    elapsed=$(( $(date +%s) - $(date -d "$since" +%s) ))
    echo "scale_to_zero_seconds=${elapsed}"
    exit 0
  fi
  sleep 30
done
echo "scale_to_zero_seconds=timeout"
exit 1
