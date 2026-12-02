package dev.elastictriage.domain;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatIllegalArgumentException;

import java.util.ArrayList;
import java.util.List;
import org.junit.jupiter.api.Test;

class RulesetTest {

  private static final ClassificationRule RULE =
      new ClassificationRule(Category.BILLING, "facture", 1);

  @Test
  void isImmutable() {
    var source = new ArrayList<>(List.of(RULE));
    var ruleset = new Ruleset("v1", source);
    source.clear();
    assertThat(ruleset.rules()).containsExactly(RULE);
    assertThat(ruleset.version()).isEqualTo("v1");
  }

  @Test
  void rejectsABlankVersionOrNoRules() {
    assertThatIllegalArgumentException().isThrownBy(() -> new Ruleset(" ", List.of(RULE)));
    assertThatIllegalArgumentException().isThrownBy(() -> new Ruleset("v1", List.of()));
  }

  @Test
  void rejectsKeywordsThatNormalizeToTheSameTextInACategory() {
    var duplicate = new ClassificationRule(Category.BILLING, "FACTURÉ", 1);
    var first = new ClassificationRule(Category.BILLING, "facture", 1);
    assertThatIllegalArgumentException()
        .isThrownBy(() -> new Ruleset("v1", List.of(first, duplicate)));
  }
}
