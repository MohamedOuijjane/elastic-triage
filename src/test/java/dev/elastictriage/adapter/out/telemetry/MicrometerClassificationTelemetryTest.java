package dev.elastictriage.adapter.out.telemetry;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatIllegalStateException;

import dev.elastictriage.domain.Category;
import dev.elastictriage.domain.Classification;
import io.micrometer.core.instrument.simple.SimpleMeterRegistry;
import io.micrometer.tracing.Tracer;
import java.util.List;
import org.junit.jupiter.api.Test;

class MicrometerClassificationTelemetryTest {

  private final SimpleMeterRegistry registry = new SimpleMeterRegistry();
  private final MicrometerClassificationTelemetry telemetry =
      new MicrometerClassificationTelemetry(registry, Tracer.NOOP);

  @Test
  void countsAndTimesByCategory() {
    var result = new Classification(Category.BILLING, 1.0, List.of("facture"), "v1");
    assertThat(telemetry.observe(() -> result)).isSameAs(result);
    assertThat(count("BILLING")).isEqualTo(1);
    assertThat(count("OTHER")).isZero();
    assertThat(registry.get("triage.classification_latency").timer().count()).isEqualTo(1);
  }

  @Test
  void doesNotCountAFailure() {
    assertThatIllegalStateException()
        .isThrownBy(() ->
            telemetry.observe(() -> {
              throw new IllegalStateException("boom");
            }));
    assertThat(registry.get("triage.classification_latency").timer().count()).isZero();
  }

  private double count(String category) {
    return registry.get("triage.classifications").tag("category", category).counter().count();
  }
}
