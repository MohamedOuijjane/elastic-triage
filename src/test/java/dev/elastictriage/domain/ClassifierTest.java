package dev.elastictriage.domain;

import static org.assertj.core.api.Assertions.assertThat;

import java.util.List;
import org.junit.jupiter.api.Test;

class ClassifierTest {

  private final Classifier classifier =
      new Classifier(
          new Ruleset(
              "v1",
              List.of(
                  new ClassificationRule(Category.TECHNICAL, "bug", 2),
                  new ClassificationRule(Category.TECHNICAL, "lent", 1),
                  new ClassificationRule(Category.BILLING, "facture", 3),
                  new ClassificationRule(Category.BILLING, "débité", 2),
                  new ClassificationRule(Category.SECURITY, "piratage", 3))));

  private Classification classify(String subject, String body) {
    return classifier.classify(new Ticket("T-1", subject, body));
  }

  @Test
  void sumsTheWeightsOfACategory() {
    assertThat(classify("Facture", "débité deux fois"))
        .isEqualTo(new Classification(Category.BILLING, 1.0, List.of("facture", "debite"), "v1"));
  }

  @Test
  void searchesBothSubjectAndBody() {
    assertThat(classify("bug", "x").category()).isEqualTo(Category.TECHNICAL);
    assertThat(classify("x", "bug").category()).isEqualTo(Category.TECHNICAL);
  }

  @Test
  void highestScoreWinsEvenAgainstAHigherPriorityCategory() {
    // BILLING 5, SECURITY 3
    assertThat(classify("Facture", "débité, piratage ?"))
        .isEqualTo(new Classification(Category.BILLING, 0.63, List.of("facture", "debite"), "v1"));
  }

  @Test
  void priorityBreaksTies() {
    // SECURITY 3, BILLING 3, TECHNICAL 3
    assertThat(classify("bug lent", "facture piratage"))
        .isEqualTo(new Classification(Category.SECURITY, 0.33, List.of("piratage"), "v1"));
  }

  @Test
  void confidenceIsTheWinnersShareRoundedToTwoDecimals() {
    // BILLING 3 of 4
    assertThat(classify("facture", "lent").confidence()).isEqualTo(0.75);
    // BILLING 2 of 3
    assertThat(classify("débité", "lent").confidence()).isEqualTo(0.67);
  }

  @Test
  void repeatedKeywordsCountOnce() {
    // TECHNICAL 2, BILLING 3
    assertThat(classify("bug bug bug", "facture").category()).isEqualTo(Category.BILLING);
  }

  @Test
  void fallsBackToOther() {
    assertThat(classify("Bonjour", "Quels sont vos horaires ?"))
        .isEqualTo(new Classification(Category.OTHER, 0.0, List.of(), "v1"));
    assertThat(classify("", " ").category()).isEqualTo(Category.OTHER);
  }
}
