#!/usr/bin/env bash
# Creates the versioned bucket that holds the Terraform state, then writes backend.hcl.
# Usage: infra/bootstrap/create-state-bucket.sh <project-id> [region]
set -euo pipefail

project="${1:?project id required}"
region="${2:-europe-west1}"
bucket="${project}-tfstate"

if ! gcloud storage buckets describe "gs://${bucket}" --project "${project}" >/dev/null 2>&1; then
  gcloud storage buckets create "gs://${bucket}" \
    --project "${project}" \
    --location "${region}" \
    --uniform-bucket-level-access \
    --public-access-prevention
fi
gcloud storage buckets update "gs://${bucket}" --versioning

dir="$(cd "$(dirname "$0")/../envs/prod" && pwd)"
printf 'bucket = "%s"\n' "${bucket}" > "${dir}/backend.hcl"
echo "State bucket gs://${bucket} ready; wrote ${dir}/backend.hcl"
