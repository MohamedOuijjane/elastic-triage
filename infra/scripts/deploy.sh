#!/usr/bin/env bash
# Same rollout as the pipeline, from a workstation: tagged revision without traffic,
# smoke test against it, then all traffic to it.
# Usage: infra/scripts/deploy.sh <service> <image@digest> <revision tag>
set -euo pipefail

service="${1:?service required}"
image="${2:?image digest required}"
tag="${3:?revision tag required}"
project="${PROJECT_ID:?PROJECT_ID required}"
region="${REGION:-europe-west1}"

gcloud run deploy "$service" --project "$project" --region "$region" --image "$image" \
  --no-traffic --tag "$tag" --quiet
url="$(gcloud run services describe "$service" --project "$project" --region "$region" --format=json |
  jq -r --arg tag "$tag" '.status.traffic[] | select(.tag == $tag) | .url')"

if ! "$(dirname "$0")/../../bench/scripts/smoke.sh" "$url"; then
  echo "Smoke test failed: traffic stays on the previous revision (${url})" >&2
  exit 1
fi
gcloud run services update-traffic "$service" --project "$project" --region "$region" --to-latest --quiet
