package dev.elastictriage.adapter.out.telemetry;

import static org.assertj.core.api.Assertions.assertThat;

import io.micrometer.core.instrument.Clock;
import io.micrometer.core.instrument.logging.LoggingMeterRegistry;
import java.net.URI;
import java.time.Duration;
import org.junit.jupiter.api.Test;

class TelemetryConfigurationTest {

  private final TelemetryConfiguration configuration = new TelemetryConfiguration();

  @Test
  void logsOnlyTheServiceMeters() {
    LoggingMeterRegistry registry =
        configuration.loggingMeterRegistry(properties(true), Clock.SYSTEM);
    try {
      registry.counter("triage.classifications", "category", "BILLING").increment();
      registry.counter("http.server.requests").increment();

      assertThat(registry.find("triage.classifications").counter()).isNotNull();
      assertThat(registry.find("http.server.requests").counter()).isNull();
    } finally {
      registry.close();
    }
  }

  @Test
  void logMetricsFollowTheProperties() {
    assertThat(TelemetryConfiguration.loggingConfig(properties(true)).enabled()).isTrue();
    assertThat(TelemetryConfiguration.loggingConfig(properties(false)).enabled()).isFalse();
    assertThat(TelemetryConfiguration.loggingConfig(properties(true)).step())
        .isEqualTo(Duration.ofMinutes(1));
  }

  private static TelemetryProperties properties(boolean logMetrics) {
    return new TelemetryProperties(
        false,
        logMetrics,
        Duration.ofMinutes(1),
        "local",
        "local",
        "elastic-triage",
        "https://telemetry.googleapis.com/v1/traces",
        URI.create("http://localhost/token"));
  }
}
