package dev.elastictriage.domain;

import java.util.Objects;

/** A support ticket to classify. */
public record Ticket(String id, String subject, String body) {

  public Ticket {
    Objects.requireNonNull(id, "id");
    Objects.requireNonNull(subject, "subject");
    Objects.requireNonNull(body, "body");
  }
}
