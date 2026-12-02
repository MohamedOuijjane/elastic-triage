package dev.elastictriage.adapter.in.health;

import static org.assertj.core.api.Assertions.assertThat;

import dev.elastictriage.domain.Category;
import dev.elastictriage.domain.ClassificationRule;
import dev.elastictriage.domain.Ruleset;
import java.util.List;
import org.junit.jupiter.api.Test;
import org.springframework.boot.actuate.health.Status;

class RulesetHealthIndicatorTest {

  @Test
  void isUpOnceTheRulesetIsLoaded() {
    var ruleset =
        new Ruleset("v1", List.of(new ClassificationRule(Category.BILLING, "facture", 1)));
    assertThat(new RulesetHealthIndicator(() -> ruleset).health().getStatus()).isEqualTo(Status.UP);
  }

  @Test
  void isDownWhileTheRulesetIsMissing() {
    var indicator =
        new RulesetHealthIndicator(() -> {
          throw new IllegalStateException("not loaded");
        });
    assertThat(indicator.health().getStatus()).isEqualTo(Status.DOWN);
  }
}
