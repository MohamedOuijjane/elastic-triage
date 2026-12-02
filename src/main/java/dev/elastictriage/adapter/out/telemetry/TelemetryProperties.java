package dev.elastictriage.adapter.out.telemetry;

import java.net.URI;
import org.springframework.boot.context.properties.ConfigurationProperties;
import org.springframework.boot.context.properties.bind.DefaultValue;

/**
 * Google Cloud telemetry. Read at run time, so the same native binary works with or without export.
 */
@ConfigurationProperties("triage.telemetry")
public record TelemetryProperties(
    @DefaultValue("false") boolean enabled,
    @DefaultValue("local") String projectId,
    @DefaultValue("local") String region,
    @DefaultValue("elastic-triage") String service,
    @DefaultValue("https://telemetry.googleapis.com/v1/traces") String traceEndpoint,
    @DefaultValue(
            "http://metadata.google.internal/computeMetadata/v1/instance/service-accounts/default/token")
        URI tokenUri) {}
