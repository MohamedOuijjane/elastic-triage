# 7. RFC 9457 Problem Details for errors

Status: accepted

## Context

Clients need to tell validation errors from malformed requests and server failures, and to find which field is wrong, without parsing free text. Default framework errors differ by status and can leak internals.

## Decision

Every error response is `application/problem+json` with `type`, `title`, `status`, `detail` and `instance`; validation errors add an `errors` array of `{field, message}`. Messages are fixed strings, independent of the caller's locale. Unexpected errors are logged with their stack trace and answered with a generic 500.

## Consequences

- One error format for 400, 404, 405, 413, 415 and 500.
- Stable `type` URNs that clients can switch on.
- Batch requests report per-ticket errors in the response body instead, so one bad ticket does not fail the batch.
