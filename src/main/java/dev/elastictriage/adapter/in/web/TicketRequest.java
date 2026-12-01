package dev.elastictriage.adapter.in.web;

import dev.elastictriage.domain.Ticket;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.Size;

/** Messages are explicit so that they do not depend on the caller's locale. */
public record TicketRequest(
    @NotBlank(message = "must not be blank")
        @Size(max = 64, message = "must be at most {max} characters")
        String id,
    @NotBlank(message = "must not be blank")
        @Size(max = 200, message = "must be at most {max} characters")
        String subject,
    @NotBlank(message = "must not be blank")
        @Size(max = 5000, message = "must be at most {max} characters")
        String body) {

  Ticket toTicket() {
    return new Ticket(id, subject, body);
  }
}
