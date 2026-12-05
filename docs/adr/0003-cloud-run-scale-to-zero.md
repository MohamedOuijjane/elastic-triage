# 3. Cloud Run with scale to zero instead of a managed Kubernetes cluster

Status: superseded by [ADR 8](0008-azure-container-apps-instead-of-cloud-run.md)

## Context

Traffic is bursty and often absent. A managed Kubernetes cluster has a fixed cost (control plane, at least one node) and needs autoscaling to be configured and operated (HPA, node autoscaling, metrics pipeline).

## Decision

Run on Cloud Run with `min_instance_count = 0`, `max_instance_count = 4`, concurrency 20 and CPU allocated only during requests.

## Consequences

- No cost when idle; capacity follows concurrent requests within seconds.
- Cold starts appear after idle periods; they are measured and reduced (see ADR 4).
- Less control over scheduling and networking than Kubernetes; acceptable for a stateless HTTP service.
- `max_instance_count` caps both cost and the load the service can absorb.
