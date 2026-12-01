package dev.elastictriage.adapter.in.web;

import dev.elastictriage.domain.Category;
import dev.elastictriage.domain.Classification;
import java.util.List;

public record TicketResponse(
    String id,
    Category category,
    double confidence,
    List<String> matchedRules,
    String rulesetVersion) {

  static TicketResponse of(String id, Classification classification) {
    return new TicketResponse(
        id,
        classification.category(),
        classification.confidence(),
        classification.matchedRules(),
        classification.rulesetVersion());
  }
}
