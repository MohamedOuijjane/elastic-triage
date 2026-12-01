package dev.elastictriage.adapter.out.telemetry;

import dev.elastictriage.application.port.ClassificationTelemetry;
import io.micrometer.core.instrument.Clock;
import io.micrometer.core.instrument.MeterRegistry;
import io.micrometer.core.instrument.config.MeterFilter;
import io.micrometer.stackdriver.StackdriverConfig;
import io.micrometer.stackdriver.StackdriverMeterRegistry;
import io.micrometer.tracing.Tracer;
import io.opentelemetry.exporter.otlp.http.trace.OtlpHttpSpanExporter;
import io.opentelemetry.sdk.trace.export.SpanExporter;
import java.util.Map;
import java.util.UUID;
import org.springframework.beans.factory.ObjectProvider;
import org.springframework.boot.context.properties.EnableConfigurationProperties;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;
import org.springframework.context.annotation.ImportRuntimeHints;

/** Exports metrics to Cloud Monitoring and traces to Cloud Trace when telemetry is enabled. */
@Configuration(proxyBeanMethods = false)
@EnableConfigurationProperties(TelemetryProperties.class)
@ImportRuntimeHints(CloudLoggingFormatter.Hints.class)
class TelemetryConfiguration {

  @Bean
  ClassificationTelemetry classificationTelemetry(
      MeterRegistry registry, ObjectProvider<Tracer> tracer) {
    return new MicrometerClassificationTelemetry(
        registry, tracer.getIfAvailable(() -> Tracer.NOOP));
  }

  @Bean
  StackdriverMeterRegistry stackdriverMeterRegistry(TelemetryProperties properties, Clock clock) {
    // One task per process: instances must not write to the same time series.
    Map<String, String> resource =
        Map.of(
            "project_id", properties.projectId(),
            "location", properties.region(),
            "namespace", "elastic-triage",
            "job", properties.service(),
            "task_id", UUID.randomUUID().toString());
    StackdriverConfig config =
        new StackdriverConfig() {
          @Override
          public String get(String key) {
            return null;
          }

          @Override
          public boolean enabled() {
            return properties.enabled();
          }

          @Override
          public String projectId() {
            return properties.projectId();
          }

          @Override
          public boolean useSemanticMetricTypes() {
            return true;
          }

          @Override
          public String resourceType() {
            return "generic_task";
          }

          @Override
          public Map<String, String> resourceLabels() {
            return resource;
          }
        };
    StackdriverMeterRegistry registry =
        StackdriverMeterRegistry.builder(config).clock(clock).build();
    // Only the service's own metrics: Cloud Run already measures requests, CPU and memory.
    registry.config().meterFilter(MeterFilter.denyUnless(id -> id.getName().startsWith("triage.")));
    return registry;
  }

  @Bean
  SpanExporter spanExporter(TelemetryProperties properties) {
    if (!properties.enabled()) {
      return SpanExporter.composite();
    }
    MetadataTokenSource tokens = new MetadataTokenSource(properties.tokenUri());
    return OtlpHttpSpanExporter.builder()
        .setEndpoint(properties.traceEndpoint())
        .setHeaders(tokens::authorizationHeader)
        .build();
  }
}
