# 8. Azure Container Apps instead of Cloud Run

Status: accepted. Supersedes [ADR 3](0003-cloud-run-scale-to-zero.md).

## Context

ADR 3 chose a serverless container platform that scales to zero, on Google Cloud Run. Google Cloud is not available to us; Azure is. The reasons behind ADR 3 still hold: bursty, often absent traffic; no fixed cost wanted; no cluster to operate.

Azure Container Apps offers the same model: containers from a registry, an HTTPS ingress, per-second billing on the Consumption profile, and replicas between a minimum of zero and a maximum. Scaling is driven by KEDA; its HTTP rule adds replicas from the number of concurrent requests, like Cloud Run's per-instance concurrency.

## Decision

Run the native image on Azure Container Apps, Consumption profile, region `francecentral`:

- `min_replicas = 0`, `max_replicas = 4`, HTTP scale rule with `concurrentRequests = 20`;
- external ingress on port 8080; startup and readiness probes on `/readyz`, liveness on `/healthz`;
- image in Azure Container Registry (Basic), pulled with a user-assigned managed identity holding `AcrPull`;
- logs and metrics on standard output, collected by Log Analytics; platform metrics from Azure Monitor;
- infrastructure in Terraform ([infra/azure/](../../infra/azure/)), releases from GitHub Actions through OIDC federated credentials.

The Cloud Run configuration stays in the repository as a documented alternative ([docs/alternatives/cloud-run.md](../alternatives/cloud-run.md)), with its telemetry behind the Spring profile `gcp`.

## Consequences

- No cost when idle; capacity follows concurrent requests.
- Cold starts include scheduling a replica and pulling the image, not only starting the process; they are measured (`make bench-coldstart`) and the native image keeps the process part small.
- Scale to zero waits for a cool-down period (300 s by default), so a replica outlives the last request by several minutes.
- In Consumption, memory is tied to CPU (2 GiB per vCPU): 1 vCPU / 2 GiB instead of 1 vCPU / 512 MiB on Cloud Run.
- Azure Monitor exposes the average response time per minute, not percentiles; the p95 comes from k6, on the client side.
- The registry has a small fixed cost (ACR Basic), unlike Artifact Registry's pay-per-use storage.
