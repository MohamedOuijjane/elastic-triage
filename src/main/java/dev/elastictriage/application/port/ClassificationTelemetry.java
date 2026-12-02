package dev.elastictriage.application.port;

import dev.elastictriage.domain.Classification;
import java.util.function.Supplier;

/** Observes a classification while it runs. */
public interface ClassificationTelemetry {

  /** Runs the classification and returns its result unchanged. */
  Classification observe(Supplier<Classification> classification);
}
