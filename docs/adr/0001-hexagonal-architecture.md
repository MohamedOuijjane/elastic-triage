# 1. Hexagonal architecture

Status: accepted

## Context

The service is small, but it targets two runtimes (JVM and native), sends telemetry to a vendor, and its rules may later come from somewhere other than configuration. The classification logic must stay testable without a container or a cloud account.

## Decision

Ports and adapters: `domain` and `application` are plain Java; web, configuration and telemetry are adapters; `config` wires them. ArchUnit tests enforce the dependency rules.

## Consequences

- The engine is tested in milliseconds and mutation-tested in isolation.
- Changing the rule source or the telemetry vendor touches one adapter.
- A few more types (ports, DTOs) than a single-layer service.
