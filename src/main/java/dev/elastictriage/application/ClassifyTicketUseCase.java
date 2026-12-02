package dev.elastictriage.application;

import dev.elastictriage.application.port.ClassificationTelemetry;
import dev.elastictriage.domain.Classification;
import dev.elastictriage.domain.Classifier;
import dev.elastictriage.domain.Ticket;

/** Classifies a ticket under observation. */
public class ClassifyTicketUseCase {

  private final Classifier classifier;
  private final ClassificationTelemetry telemetry;
  private final CpuCost cpuCost;

  public ClassifyTicketUseCase(
      Classifier classifier, ClassificationTelemetry telemetry, CpuCost cpuCost) {
    this.classifier = classifier;
    this.telemetry = telemetry;
    this.cpuCost = cpuCost;
  }

  public Classification classify(Ticket ticket) {
    return telemetry.observe(() -> {
      // A xorshift state never reaches zero; the check makes the result observable to the JIT.
      if (cpuCost.spend() == 0) {
        throw new IllegalStateException("unreachable CPU cost state");
      }
      return classifier.classify(ticket);
    });
  }
}
