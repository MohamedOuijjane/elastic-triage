package dev.elastictriage.domain;

import java.util.Objects;
import java.util.regex.Pattern;

/** A weighted keyword or phrase. Immutable; its pattern is compiled once. */
public final class ClassificationRule {

  private static final String WORD_CHARACTER = "[\\p{L}\\p{N}]";

  private final Category category;
  private final String keyword;
  private final int weight;
  private final Pattern pattern;

  public ClassificationRule(Category category, String keyword, int weight) {
    this.category = Objects.requireNonNull(category, "category");
    this.keyword = TextNormalizer.normalize(keyword);
    this.weight = weight;
    if (category == Category.OTHER) {
      throw new IllegalArgumentException("OTHER is the fallback category and takes no rule");
    }
    if (this.keyword.isEmpty()) {
      throw new IllegalArgumentException("keyword must not be blank");
    }
    if (weight <= 0) {
      throw new IllegalArgumentException("weight must be positive: " + keyword);
    }
    // The literal comes first so that word boundaries are only checked where it occurs.
    String literal = Pattern.quote(this.keyword);
    this.pattern =
        Pattern.compile(
            literal + "(?<!" + WORD_CHARACTER + literal + ")(?!" + WORD_CHARACTER + ")");
  }

  public Category category() {
    return category;
  }

  /** The keyword in normalized form. */
  public String keyword() {
    return keyword;
  }

  public int weight() {
    return weight;
  }

  /** Whether the keyword appears as a whole word or phrase in an already normalized text. */
  boolean matches(String normalizedText) {
    return pattern.matcher(normalizedText).find();
  }
}
