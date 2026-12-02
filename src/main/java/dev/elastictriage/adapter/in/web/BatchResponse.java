package dev.elastictriage.adapter.in.web;

import com.fasterxml.jackson.annotation.JsonInclude;
import java.util.List;

/** One item per submitted ticket, in the same order. */
public record BatchResponse(List<Item> results) {

  /** Holds either a result or errors. */
  @JsonInclude(JsonInclude.Include.NON_NULL)
  public record Item(TicketResponse result, List<FieldProblem> errors) {

    static Item of(TicketResponse result) {
      return new Item(result, null);
    }

    static Item of(List<FieldProblem> errors) {
      return new Item(null, errors);
    }
  }
}
