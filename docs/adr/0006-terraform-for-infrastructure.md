# 6. Terraform for all infrastructure

Status: accepted

## Context

The service needs APIs, a registry, two or three Cloud Run services, service accounts and roles, federation, a dashboard, SLOs, alerts and a budget. Created by hand, they drift and cannot be reviewed.

## Decision

Everything is declared in Terraform, as modules composed by one environment, with remote state in a versioned bucket created by a bootstrap script. `fmt`, `validate` and `tflint` run in CI.

## Consequences

- Infrastructure changes go through pull requests and a reviewed plan.
- Releases are rolled out by the pipeline, not by Terraform: the service module ignores image and traffic changes after creation, so the two never fight. The initial image and traffic split are Terraform variables.
- The state bucket is created outside Terraform, once.
