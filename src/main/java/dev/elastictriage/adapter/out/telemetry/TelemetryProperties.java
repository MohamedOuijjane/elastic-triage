package dev.elastictriage.adapter.out.telemetry;

import java.net.URI;
import java.time.Duration;
import org.springframework.boot.context.properties.ConfigurationProperties;
import org.springframework.boot.context.properties.bind.DefaultValue;

/**
 * Telemetry. Read at run time, so the same native binary runs on Azure Container Apps (metrics
 * written to standard output, collected by Log Analytics) and on Google Cloud (export to Cloud
 * Monitoring and Cloud Trace, profile {@code gcp}).
 *
 * @param enabled export to Google Cloud
 * @param logMetrics write the service's own metrics to the log, once per step
 * @param logMetricsStep interval between two metric log lines
 */
@ConfigurationProperties("triage.telemetry")
public record TelemetryProperties(
    @DefaultValue("false") boolean enabled,
    @DefaultValue("true") boolean logMetrics,
    @DefaultValue("60s") Duration logMetricsStep,
    @DefaultValue("local") String projectId,
    @DefaultValue("local") String region,
    @DefaultValue("elastic-triage") String service,
    @DefaultValue("https://telemetry.googleapis.com/v1/traces") String traceEndpoint,
    @DefaultValue(
            "http://metadata.google.internal/computeMetadata/v1/instance/service-accounts/default/token")
        URI tokenUri) {}
