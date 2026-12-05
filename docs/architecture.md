# Architecture

## Request path

1. The Container Apps ingress terminates TLS, picks a replica (or has KEDA start one from zero) and forwards the request. On Cloud Run (alternative platform), a W3C `traceparent` header comes with it.
2. `RequestIdFilter` assigns the request id; `PayloadLimitFilter` bounds the body to 4 MiB, declared or streamed.
3. `TicketController` validates the DTO (Bean Validation, locale-independent messages) and calls `ClassifyTicketUseCase`.
4. The use case runs the optional CPU cost, then `Classifier`, inside `ClassificationTelemetry` (span, counter, latency distribution).
5. `ApiExceptionHandler` turns every failure into Problem Details; unexpected errors are logged with their stack trace and answered without it.

## Layers

| Package | Depends on | Content |
|---|---|---|
| `domain` | JDK | `Ticket`, `Category`, `ClassificationRule`, `Ruleset`, `Classifier`, `TextNormalizer` |
| `application` | `domain`, JDK | `ClassifyTicketUseCase`, `CpuCost`, ports `RulesetSource` and `ClassificationTelemetry` |
| `adapter.in.web` | `application`, Spring MVC | controller, DTOs, filters, error handler |
| `adapter.in.health` | `application`, Actuator | readiness contribution of the ruleset |
| `adapter.out.rules` | `application`, Spring Boot | `TriageProperties`, `ConfiguredRulesetSource` |
| `adapter.out.telemetry` | `application`, Micrometer, OpenTelemetry | metrics, traces, log format |
| `config` | everything | wiring of the framework-free core |

ArchUnit enforces the first two rows, the separation between inbound and outbound adapters, and the absence of package cycles.

## Classification engine

- Rules are compiled once into `java.util.regex.Pattern`s of the form `literal(?<!\w literal)(?!\w)`, where `\w` is any Unicode letter or digit. Putting the literal first lets the regex engine skip to occurrences of the keyword and check word boundaries only there; on a realistic ticket this is about five times faster than leading with a lookbehind.
- Scores are kept in an `int[]` indexed by category ordinal; the only allocations per request are the normalized string and the result.
- `Ruleset` rejects duplicates after normalization (`facture` and `FACTURÉ` would otherwise double-count).

## Startup and readiness

The ruleset is bound and validated by `@ConfigurationProperties` + `@Validated`, then compiled in the constructor of `ConfiguredRulesetSource`. Any error stops the application before the server accepts traffic. `/readyz` aggregates Spring's readiness state and the `ruleset` indicator; Cloud Run uses it as startup probe. During shutdown the readiness state switches to refusing traffic before the graceful shutdown phase (6 s) starts.

## Telemetry on Azure Container Apps

Everything goes through standard output, which Container Apps sends to Log Analytics (`ContainerAppConsoleLogs_CL`):

- **Logs** use Spring Boot's Elastic Common Schema JSON format: one object per line, with the trace id, span id and request id as fields.
- **Metrics** of the service (`triage.*`) go through Micrometer's logging registry: one line per meter, per minute and per replica. The platform metrics (replicas, requests, response time, CPU, memory) come from Azure Monitor without any code.
- **Traces** keep their ids in every log line; nothing is exported on Azure.

## Telemetry on Cloud Run (profile `gcp`)

The profile switches the log format to `CloudLoggingFormatter`, turns the log metrics off and enables export. Cloud Run allocates CPU only while requests are in flight, so background exporters run in short bursts. Choices that follow from that:

- **Traces** go through the OpenTelemetry SDK (Micrometer Tracing bridge) and the OTLP/HTTP exporter to `telemetry.googleapis.com`, authenticated with a token from the metadata server. The JDK HTTP sender avoids OkHttp and keeps the native image smaller. Sampling follows the parent context set by Cloud Run.
- **Metrics** use the Micrometer Stackdriver registry, restricted to the `triage.*` meters (Cloud Run already measures requests, CPU and memory). Each process writes under its own `generic_task` id, so concurrent instances never write the same time series.
- **Logs** are written to stdout; Cloud Run forwards them. `CloudLoggingFormatter` writes the special fields that link a log line to its trace.
- Export and log metrics are switched at run time (profile `gcp`, `triage.telemetry.*` properties), so one native binary serves local runs, Container Apps and Cloud Run.

## Native image

Spring AOT generates the bean definitions at build time; the native executable starts without classpath scanning or reflection-driven configuration. Points that needed attention:

- the custom log formatter is instantiated by name, so it registers a reflection hint;
- configuration that must change at run time is read through properties, never through `@Conditional` annotations, which AOT evaluates at build time;
- the executable links everything but glibc statically and runs on distroless `base`.

The same test suite runs as a native image in CI, except ArchUnit (incompatible with build-time initialization) and two tests that start application contexts outside Spring's test AOT support.
