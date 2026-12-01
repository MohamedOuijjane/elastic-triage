package dev.elastictriage.domain;

import java.util.List;

/**
 * Outcome of a classification.
 *
 * @param confidence share of the total matched weight held by the category, rounded to 2 decimals
 * @param matchedRules normalized keywords of the winning category that matched
 */
public record Classification(
    Category category, double confidence, List<String> matchedRules, String rulesetVersion) {

  public Classification {
    matchedRules = List.copyOf(matchedRules);
  }
}
