package dev.elastictriage.adapter.out.telemetry;

import dev.elastictriage.application.port.ClassificationTelemetry;
import dev.elastictriage.domain.Category;
import dev.elastictriage.domain.Classification;
import io.micrometer.core.instrument.Counter;
import io.micrometer.core.instrument.MeterRegistry;
import io.micrometer.core.instrument.Timer;
import io.micrometer.tracing.Span;
import io.micrometer.tracing.Tracer;
import java.time.Duration;
import java.util.EnumMap;
import java.util.Map;
import java.util.concurrent.TimeUnit;
import java.util.function.Supplier;

/** Wraps each classification in a span, and publishes its category and duration. */
class MicrometerClassificationTelemetry implements ClassificationTelemetry {

  private final Map<Category, Counter> counters = new EnumMap<>(Category.class);
  private final Timer timer;
  private final Tracer tracer;

  MicrometerClassificationTelemetry(MeterRegistry registry, Tracer tracer) {
    this.tracer = tracer;
    for (Category category : Category.values()) {
      counters.put(
          category,
          Counter.builder("triage.classifications")
              .description("Classified tickets")
              .tag("category", category.name())
              .register(registry));
    }
    this.timer =
        Timer.builder("triage.classification_latency")
            .description("Time spent classifying a ticket")
            .publishPercentileHistogram()
            .minimumExpectedValue(Duration.ofNanos(1_000))
            .maximumExpectedValue(Duration.ofSeconds(1))
            .register(registry);
  }

  @Override
  public Classification observe(Supplier<Classification> classification) {
    Span span = tracer.nextSpan().name("classify ticket").start();
    long start = System.nanoTime();
    try (Tracer.SpanInScope scope = tracer.withSpan(span)) {
      Classification result = classification.get();
      timer.record(System.nanoTime() - start, TimeUnit.NANOSECONDS);
      counters.get(result.category()).increment();
      span.tag("triage.category", result.category().name());
      return result;
    } catch (RuntimeException e) {
      span.error(e);
      throw e;
    } finally {
      span.end();
    }
  }
}
