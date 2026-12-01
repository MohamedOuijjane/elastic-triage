package dev.elastictriage.domain;

import java.util.HashSet;
import java.util.List;
import java.util.Set;

/** A versioned, immutable set of rules. */
public record Ruleset(String version, List<ClassificationRule> rules) {

  public Ruleset {
    if (version.isBlank()) {
      throw new IllegalArgumentException("ruleset version must not be blank");
    }
    if (rules.isEmpty()) {
      throw new IllegalArgumentException("ruleset must contain at least one rule");
    }
    rules = List.copyOf(rules);
    Set<String> seen = new HashSet<>();
    for (ClassificationRule rule : rules) {
      if (!seen.add(rule.category() + ":" + rule.keyword())) {
        throw new IllegalArgumentException(
            "duplicate keyword in " + rule.category() + ": " + rule.keyword());
      }
    }
  }
}
