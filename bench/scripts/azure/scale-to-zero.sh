#!/usr/bin/env bash
# Polls the replica count of a Container App until it reaches zero, and prints how long it took.
# Usage: bench/scripts/azure/scale-to-zero.sh <app> <load end, ISO 8601 UTC>
set -euo pipefail
source "$(dirname "$0")/common.sh"

app="${1:?app name required}"
since="${2:?load end time required}"
timeout_s="${TIMEOUT_S:-1800}"
interval_s="${INTERVAL_S:-15}"

deadline=$(( $(date +%s) + timeout_s ))
while (( $(date +%s) < deadline )); do
  count="$(replicas "$app")"
  echo "$(date -u +%H:%M:%S) replicas=${count}"
  if [[ "$count" == "0" ]]; then
    elapsed=$(( $(date +%s) - $(date -d "$since" +%s) ))
    echo "scale_to_zero_seconds=${elapsed}"
    exit 0
  fi
  sleep "$interval_s"
done
echo "scale_to_zero_seconds=timeout"
exit 1
