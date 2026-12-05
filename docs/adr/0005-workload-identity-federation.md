# 5. Workload Identity Federation instead of service account keys

Status: accepted. Applies to the Cloud Run alternative; on Azure, the same idea uses a managed identity with a federated credential (ADR 8).

## Context

The release pipeline must push images and deploy to Cloud Run. A JSON service account key stored as a GitHub secret never expires on its own and works from anywhere if leaked.

## Decision

GitHub Actions exchanges its OIDC token for short-lived Google credentials through a workload identity pool. The provider only accepts tokens from this repository and from `v*` tags; the deploy service account holds only the roles the rollout needs.

## Consequences

- No long-lived secret exists.
- Credentials cannot be obtained from a branch or a fork.
- The pool, provider and bindings are part of the Terraform configuration.
