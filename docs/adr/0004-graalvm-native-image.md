# 4. GraalVM native image for cold starts

Status: accepted

## Context

With scale to zero, the first request after an idle period waits for an instance to start. A Spring Boot JVM process spends seconds loading classes and building its context, which shows up directly as user-facing latency.

## Decision

Build a native executable with Spring AOT and GraalVM, alongside the JVM image (with a CDS archive). Deploy both as separate services and compare their cold starts with the same benchmark.

## Consequences

- Much faster startup and a smaller memory footprint for the native service.
- Native compilation takes several minutes and several GB of memory; it runs in CI and in a dedicated Dockerfile.
- Reflection-based libraries need hints; behaviour that must vary at run time cannot rely on `@Conditional` beans.
- Peak throughput can be lower than a warmed-up JIT; the load benchmark shows whether it matters here.
