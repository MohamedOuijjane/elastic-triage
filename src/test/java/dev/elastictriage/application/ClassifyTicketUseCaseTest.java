package dev.elastictriage.application;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatIllegalArgumentException;

import dev.elastictriage.domain.Category;
import dev.elastictriage.domain.Classification;
import dev.elastictriage.domain.ClassificationRule;
import dev.elastictriage.domain.Classifier;
import dev.elastictriage.domain.Ruleset;
import dev.elastictriage.domain.Ticket;
import java.util.ArrayList;
import java.util.List;
import org.junit.jupiter.api.Test;

class ClassifyTicketUseCaseTest {

  private static final Ticket TICKET = new Ticket("T-1", "Facture", "double");
  private static final Classifier CLASSIFIER =
      new Classifier(
          new Ruleset("v1", List.of(new ClassificationRule(Category.BILLING, "facture", 1))));

  private final List<Classification> observed = new ArrayList<>();

  private ClassifyTicketUseCase useCase(int iterations) {
    return new ClassifyTicketUseCase(
        CLASSIFIER,
        classification -> {
          Classification result = classification.get();
          observed.add(result);
          return result;
        },
        new CpuCost(iterations));
  }

  @Test
  void classifiesUnderObservation() {
    var result = useCase(0).classify(TICKET);
    assertThat(result.category()).isEqualTo(Category.BILLING);
    assertThat(observed).containsExactly(result);
  }

  @Test
  void cpuCostDoesNotChangeTheResult() {
    assertThat(useCase(10_000).classify(TICKET)).isEqualTo(useCase(0).classify(TICKET));
  }

  @Test
  void cpuCostIsDeterministicAndDoesWork() {
    assertThat(new CpuCost(1000).spend()).isEqualTo(new CpuCost(1000).spend());
    assertThat(new CpuCost(1000).spend()).isNotEqualTo(new CpuCost(0).spend()).isNotZero();
    assertThatIllegalArgumentException().isThrownBy(() -> new CpuCost(-1));
  }
}
