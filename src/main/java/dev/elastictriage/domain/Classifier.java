package dev.elastictriage.domain;

import java.util.ArrayList;
import java.util.List;
import java.util.Objects;

/** Scores a ticket against a ruleset. Stateless between calls, hence thread-safe. */
public final class Classifier {

  private static final Category[] CATEGORIES = Category.values();

  private final Ruleset ruleset;

  public Classifier(Ruleset ruleset) {
    this.ruleset = Objects.requireNonNull(ruleset, "ruleset");
  }

  public Classification classify(Ticket ticket) {
    String text = TextNormalizer.normalize(ticket.subject() + " " + ticket.body());
    int[] scores = new int[CATEGORIES.length];
    int total = 0;
    List<ClassificationRule> matched = new ArrayList<>();
    for (ClassificationRule rule : ruleset.rules()) {
      if (rule.matches(text)) {
        scores[rule.category().ordinal()] += rule.weight();
        total += rule.weight();
        matched.add(rule);
      }
    }
    if (matched.isEmpty()) {
      return new Classification(Category.OTHER, 0.0, List.of(), ruleset.version());
    }
    Category winner = highest(scores);
    double confidence = Math.round(100.0 * scores[winner.ordinal()] / total) / 100.0;
    List<String> keywords =
        matched.stream()
            .filter(rule -> rule.category() == winner)
            .map(ClassificationRule::keyword)
            .toList();
    return new Classification(winner, confidence, keywords, ruleset.version());
  }

  /** On a tie, the category declared first wins. */
  private static Category highest(int[] scores) {
    Category best = CATEGORIES[0];
    for (Category category : CATEGORIES) {
      if (scores[category.ordinal()] > scores[best.ordinal()]) {
        best = category;
      }
    }
    return best;
  }
}
