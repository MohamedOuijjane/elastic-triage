# Shared helpers for the Azure Container Apps benchmarks. Sourced, not executed.
# Needs AZ_RG (resource group of the apps).

: "${AZ_RG:?AZ_RG required}"

app_url() {
  echo "https://$(az containerapp show -n "$1" -g "$AZ_RG" --query properties.configuration.ingress.fqdn -o tsv)"
}

app_id() {
  az containerapp show -n "$1" -g "$AZ_RG" --query id -o tsv
}

# Replicas of the active revision, read live from the control plane (no metrics lag).
replicas() {
  az containerapp replica list -n "$1" -g "$AZ_RG" --query 'length(@)' -o tsv 2>/dev/null || echo "?"
}

# k6 from the PATH, or from its container image when it is not installed.
k6_run() {
  if command -v k6 >/dev/null; then
    k6 run "$@"
  else
    docker run --rm -i --network host -u "$(id -u):$(id -g)" -v "$PWD:/work" -w /work grafana/k6:latest run "$@"
  fi
}
